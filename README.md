# Ubuntu Base Image Build with Hashicorp Packer

This is a fully automated installation of Ubuntu Linux using Hashicorp Packer for Proxmox hypervisor. This will install, configure, and save to template a VM with Ubuntu installed, ready to be cloned and used. Most of the configuration can be done using the sensitive vars example file that is provided in the repo. The installation process is fairly straight forward with a few necessary steps. I have elected to use Ansible for any post-provision configuration of the distro as well. Be sure to generate your own RSA keys and do not use the pair that I've provided in this repo. Packer will create a custom user-data file and host is with a simple HTTP server and then reach out to Proxmox to start a VM with the remotely stored ISO. Packer will input a boot command to load the user-data Cloud Init file via the network and then allow the installation to take place. Once the OS has been installed and rebooted, SSH will become available and Ansible will finsih any additional installation steps. Follow the guide below to get your custom Ubuntu distro up and running.

One of the hurdles I had to jump with this project is the fact that Ubuntu will not generally let you install your first user without a password. I have used the `build_passwd_local` variable in Packer to fulfill this requirement. My script `ubuntu-packer-build.sh` will generate a completely random password upon each build to fill in this requirement in the user-data file. This means that the first user to be installed will have a long and random password upon each build. It is intended that you will use your RSA key to access the machine once it has been provisioned via SSH. You can use the provided Ansible playbook to make any additional changes as well.

Be sure that you have the latest Ubuntu ISO located at `local:iso/ubuntu-24.04.1-live-server-amd64.iso`. Additionally, you can override the path to this ISO location in the sensitive variables file.

### Sample Cloud-Init User-Data File

The following cloud-init file is for the user-data parameters for auto-installation. Please note the use of the `${variablename}` for portions of the user-data file that will be filled in with Packer upon running the build command. I highly encourage you to simplly use this file as a template, and create your own user-data file for your own installation.

```user-data
#cloud-config

# THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE
# WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR
# COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR
# OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.

# Ubuntu Server 22.04 LTS

# For logging...
output: {all: '| tee -a /var/log/cloud-init-output.log'}
# Auto-installation
autoinstall:
  version: 1
  ### Set language, keyboard, and timezone with variables
  locale: 'en_US.UTF-8'
  keyboard:
    layout: 'us'
  user-data:
  ### Lock root user
    disable_root: true
  ### Timezone settings
    timezone: 'America/Indiana/Indianapolis'
  ### Create Ansible user for post provisioning processes
  identity:
    hostname: localhost
    username: ${ssh_user}
    password: ${build_passwd}
  ### Apt configuration
  apt:
    geoip: true
    preserve_sources_list: false
    primary:
      - arches: [amd64, i386]
        uri: http://archive.ubuntu.com/ubuntu
      - arches: [default]
        uri: http://ports.ubuntu.com/ubuntu-ports
  ### Kill ssh for install
  early-commands:
    - sudo systemctl stop ssh
  ### Install basic needed packages
  packages:
    - build-essential 
    - ssh 
    - curl 
    - rsync 
    - git 
    - unzip 
    - wget 
    - openssh-server 
    - qemu-guest-agent
  ### Configure storage
  ### Modify partition sizes for the virtual machine hardware.
  storage:
    config:
      ### Create primary system partitions.
      - ptable: gpt
        path: /dev/sda
        wipe: superblock
        type: disk
        id: disk-sda
      ### part /boot --fstype="ext4" --ondisk=sda --size=1024
      - device: disk-sda
        size: 1024M
        wipe: superblock
        number: 2
        type: partition
        id: partition-1
      - fstype: ext4
        volume: partition-1
        label: BOOTFS
        type: format
        id: format-boot
      - path: /boot
        device: format-boot
        type: mount
        id: mount-boot
      ### part /boot/efi --fstype="efi" --ondisk=sda --size=512 --fsoptions="umask=0077,shortname=winnt"
      - device: disk-sda
        size: 512M
        wipe: superblock
        flag: boot
        number: 1
        grub_device: true
        type: partition
        id: partition-0
      - fstype: fat32
        volume: partition-0
        label: EFIFS
        type: format
        id: format-efi
      - path: /boot/efi
        device: format-efi
        type: mount
        id: mount-efi
      ### part pv.0 --fstype="lvmpv" --ondisk=sda --size=18432
      - device: disk-sda
        size: -1
        wipe: superblock
        number: 3
        type: partition
        id: partition-2
      ### Create a logical volume management (LVM) group.
      ### volgroup vgroot --pesize=4096 pv.0
      - name: vgroot
        devices:
          - partition-2
        type: lvm_volgroup
        id: lvm_volgroup-0
      ### Modify logical volume sizes for the virtual machine hardware.
      ### Create logical volumes.
      ### logvol / --fstype="ext4" --size=4096 --name=lvroot --vgname=vgroot --label=ROOTFS
      - name: lvroot
        volgroup: lvm_volgroup-0
        size: 4096M
        wipe: superblock
        type: lvm_partition
        id: lvroot
      - fstype: ext4
        volume: lvroot
        type: format
        label: ROOTFS
        id: format-root
      - path: /
        device: format-root
        type: mount
        id: mount-root
      ### logvol swap --fstype="swap" --size=1024 --name=lvswap --vgname=vgroot --label=SWAPFS
      - name: lvswap
        volgroup: lvm_volgroup-0
        size: 1024M
        wipe: superblock
        type: lvm_partition
        id: lvswap
      - fstype: swap
        volume: lvswap
        type: format
        label: SWAPFS
        id: format-swap
      - path: swap
        device: format-swap
        type: mount
        id: mount-swap
      ### logvol /home --fstype="ext4" --size=2048 --name=lvhome --vgname=vgroot --label=HOMEFS --fsoptions="nodev,nosuid"
      - name: lvhome
        volgroup: lvm_volgroup-0
        size: 2048M
        wipe: superblock
        type: lvm_partition
        id: lvhome
      - fstype: ext4
        volume: lvhome
        type: format
        label: HOMEFS
        id: format-home
      - path: /home
        device: format-home
        type: mount
        id: mount-home
      ### logvol /tmp --fstype="ext4" --size=2048 --name=lvtmp --vgname=vgroot --label=TMPFS --fsoptions="nodev,noexec,nosuid"
      - name: lvtmp
        volgroup: lvm_volgroup-0
        size: 2048M
        wipe: superblock
        type: lvm_partition
        id: lvtmp
      - fstype: ext4
        volume: lvtmp
        type: format
        label: TMPFS
        id: format-tmp
      - path: /tmp
        device: format-tmp
        type: mount
        id: mount-tmp
      ### logvol /opt --fstype="ext4" --size=1024 --name=lvopt --vgname=vgroot --label=OPTFS --fsoptions="nodev"
      - name: lvopt
        volgroup: lvm_volgroup-0
        size: 1024M
        wipe: superblock
        type: lvm_partition
        id: lvopt
      - fstype: ext4
        volume: lvopt
        type: format
        label: OPTFS
        id: format-opt
      - path: /opt
        device: format-opt
        type: mount
        id: mount-opt
      ### logvol /var --fstype="ext4" --size=2048 --name=lvvar --vgname=vgroot --label=VARFS --fsoptions="nodev"
      - name: lvvar
        volgroup: lvm_volgroup-0
        size: 2048M
        wipe: superblock
        type: lvm_partition
        id: lvvar
      - fstype: ext4
        volume: lvvar
        type: format
        label: VARFS
        id: format-var
      - path: /var
        device: format-var
        type: mount
        id: mount-var
      ### logvol /var/log --fstype="ext4" --size=2048 --name=lvvarlog --vgname=vgroot --label=LOGFS --fsoptions="nodev,noexec,nosuid"
      - name: lvvarlog
        volgroup: lvm_volgroup-0
        size: 2048M
        wipe: superblock
        type: lvm_partition
        id: lvvarlog
      - fstype: ext4
        volume: lvvarlog
        type: format
        label: LOGFS
        id: format-log
      - path: /var/log
        device: format-log
        type: mount
        id: mount-log
      ### logvol /var/log/audit --fstype="ext4" --size=1024 --name=lvvarlogaudit --vgname=vgroot --label=AUDITFS --fsoptions="nodev,noexec,nosuid"
      - name: lvvaraudit
        volgroup: lvm_volgroup-0
        size: 1024M
        wipe: superblock
        type: lvm_partition
        id: lvvaraudit
      - fstype: ext4
        volume: lvvaraudit
        type: format
        label: AUDITFS
        id: format-audit
      - path: /var/audit
        device: format-audit
        type: mount
        id: mount-audit
  ### Setup SSH
  ssh:
    install-server: true
    allow-pw: false
    authorized-keys:
      - '${build_key}'
  ### Post install script to configure sudo access for build user. 
  late-commands:
    ### Setup Firewall
    - ufw default deny incoming
    - ufw default allow outgoing
    - ufw allow ssh
    - ufw enable
    ### Setup SSH Server
    - systemctl enable ssh    
    - sed -i -e 's/^#\?PasswordAuthentication.*/PasswordAuthentication yes/g' /target/etc/ssh/sshd_config
    ### Setup Sudoer's Config for Ansible
    - echo '${ssh_user} ALL=(ALL) NOPASSWD:ALL' > /target/etc/sudoers.d/${ssh_user}
    - curtin in-target --target=/target -- chmod 440 /etc/sudoers.d/${ssh_user}
  shutdown: reboot
```

## Packer Configuration

A basic installation of Hashicorp Packer is requried. You can also use the Docker container but I'v ehad limited success with the Ansible provisioner in cases where you want to do anything slightly advanced. In order to get this provision to work you need to make sure that the Ubuntu server ISO of choice is downloaded to the Proxmox LVM ISO location. You can use the `init` and `verify` commands to make sure that everything checks out locally before building.

### Sample Secure Vars

Ensure that your secure vars are configured with at least the following lines at `./ubuntu-packer-install-sensitive.auto.pkrvars.hcl`. These are the variables that have been set aside to make sure that this works for your given Proxmox environment. The Ansible user is used for post-install steps and for any other customizatoin you'd like to do. Be sure to add your own tasks/roles to `ubuntu-packer-config.yml` for your own custom template.

```hcl
/*
    DESCRIPTION:
    Build account variables used for all builds.
    - Variables are passed to and used by guest operating system configuration files (e.g., ks.cfg, autounattend.xml).
    - Variables are passed to and used by configuration scripts.
*/

// Default Account Credentials
ssh_user                 = "ANSIBLE_SERVICE_ACCOUNT_USER" //SSH Username for Preseed/Kickstart to configure so Ansible can get into provision afterwards
build_key                = "ssh-rsa AAAAB3NzaC1yc....x/vq1OaLAz6pYk8=" // Actual public key you'd like installed for the Ansible user to be allowed in.

/*
    DESCRIPTION:
    Proxmox WebUI variables used for Linux builds. 
    - Variables are use by the source blocks.
*/

//Proxmox Credentials
proxmox_host             = "10.x.x.x"
proxmox_node             = "PROXMOXNODE"
proxmox_user             = "root@pam!APIKEY"
proxmox_apikey           = "XXXXXX-XXXX-XXXX-XXXX-XXXXXXXXXXX"

// VM Config
vlan_tag                 = ""
storage_pool             = ""

// Optional Override for path to Ansible playbook (assumes you're starting at top level directory on your Git repo)
// ansible_provisioner_playbook_path = ""
// Optional override on a different ISO location
// ubuntu_boot_iso_path = "local:iso/ubuntu-live-server.iso"
```

### Script for Packer Build processes

I've created a script to perform the basic build process in order to make this as plug and play as possible.

```shell
ubuntu-packer-build.sh
```