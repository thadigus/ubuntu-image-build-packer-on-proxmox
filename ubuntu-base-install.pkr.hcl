packer {
  # renovate: datasource=github-releases depName=hashicorp/packer
  required_version = "= 1.16.3"
  required_plugins {
    proxmox = {
      # renovate: datasource=github-releases depName=hashicorp/packer-plugin-proxmox
      version = "= 1.2.4"
      source  = "github.com/hashicorp/proxmox"
    }
  }
}

variable "proxmox_url" {
  type = string
}

variable "proxmox_node" {
  type = string
}

variable "proxmox_user" {
  type = string
}

variable "proxmox_apikey" {
  type      = string
  sensitive = true
}

variable "insecure_skip_tls_verify" {
  type    = bool
  default = true
}

variable "vm_id" {
  type    = number
  default = 998
}

variable "vm_name" {
  type    = string
  default = "ubuntu-base-image"
}

variable "pool" {
  type    = string
  default = ""
}

variable "bridge" {
  type    = string
  default = "vmbr0"
}

variable "vlan_tag" {
  type    = string
  default = ""
}

variable "storage_pool" {
  type    = string
  default = "local-lvm"
}

variable "iso_storage_pool" {
  type    = string
  default = "local"
}

variable "cores" {
  type    = number
  default = 2
}

variable "memory" {
  type    = number
  default = 4096
}

variable "disk_size" {
  type    = string
  default = "20G"
}

variable "ssh_user" {
  type    = string
  default = "packer"
}

variable "ssh_private_key_file" {
  type = string
}

variable "build_key" {
  type = string
}

variable "build_passwd_local" {
  type      = string
  sensitive = true
}

variable "http_ip" {
  type    = string
  default = ""
}

variable "http_port" {
  type    = number
  default = 0
}

locals {
  # renovate: datasource=custom.ubuntu-releases depName=ubuntu-live-server
  ubuntu_version      = "26.04.1"
  ubuntu_iso_checksum = "sha256:cc8a95cde20f6ced61a322420de00f10cc3c90ced545daa46cb9c1a117f1d927"

  # Packer behind NAT (in a container) must hand the installer an address it can reach.
  http_ip = var.http_ip != "" ? var.http_ip : "{{ .HTTPIP }}"
  user_data = {
    "/meta-data" = file("${abspath(path.root)}/cloud-init/meta-data")
    "/user-data" = templatefile("${abspath(path.root)}/cloud-init/user-data", {
      ssh_user     = var.ssh_user
      build_key    = var.build_key
      build_passwd = var.build_passwd_local
    })
  }
}

source "proxmox-iso" "ubuntu" {
  proxmox_url              = var.proxmox_url
  username                 = var.proxmox_user
  token                    = var.proxmox_apikey
  insecure_skip_tls_verify = var.insecure_skip_tls_verify
  node                     = var.proxmox_node
  # Proxmox downloads the ISO in one API task, which can outlast the plugin's 1-minute default.
  task_timeout = "30m"

  vm_id   = var.vm_id
  vm_name = var.vm_name
  pool    = var.pool
  os      = "l26"
  bios    = "ovmf"
  machine = "q35"
  efi_config {
    efi_storage_pool  = var.storage_pool
    pre_enrolled_keys = true
    efi_format        = "raw"
    efi_type          = "4m"
  }
  tpm_config {
    tpm_version      = "v2.0"
    tpm_storage_pool = var.storage_pool
  }
  qemu_agent      = true
  cpu_type        = "host"
  cores           = var.cores
  memory          = var.memory
  scsi_controller = "virtio-scsi-pci"
  disks {
    type         = "scsi"
    disk_size    = var.disk_size
    storage_pool = var.storage_pool
    format       = "raw"
  }
  network_adapters {
    bridge   = var.bridge
    vlan_tag = var.vlan_tag
    model    = "virtio"
  }
  cloud_init              = true
  cloud_init_storage_pool = var.storage_pool

  boot_iso {
    type             = "scsi"
    iso_url          = "https://releases.ubuntu.com/${local.ubuntu_version}/ubuntu-${local.ubuntu_version}-live-server-amd64.iso"
    iso_checksum     = local.ubuntu_iso_checksum
    iso_storage_pool = var.iso_storage_pool
    iso_download_pve = true
    unmount          = true
  }
  http_content  = local.user_data
  http_port_min = var.http_port != 0 ? var.http_port : 8000
  http_port_max = var.http_port != 0 ? var.http_port : 9000
  boot_command = [
    "c",
    "linux /casper/vmlinuz autoinstall ds=\"nocloud;s=http://${local.http_ip}:{{ .HTTPPort }}/\" ---<enter><wait>",
    "initrd /casper/initrd<enter><wait>",
    "boot<enter>",
  ]

  communicator           = "ssh"
  ssh_username           = var.ssh_user
  ssh_private_key_file   = var.ssh_private_key_file
  ssh_timeout            = "30m"
  ssh_handshake_attempts = 100
}

build {
  sources = ["source.proxmox-iso.ubuntu"]

  provisioner "shell" {
    execute_command = "sudo sh -eux '{{ .Path }}'"
    inline = [
      # The dracut initrd brings the NIC up with DHCP, so cloud-init could not rename or configure it on first boot.
      "ln -sf /usr/lib/dracut/dracut.conf.d/no-network/10-no-network.conf /etc/dracut.conf.d/10-no-network.conf",
      "update-initramfs -u -k all",
      # The installer disables cloud-init and leaves its own config behind, so clones would ignore the Proxmox drive.
      "rm -f /etc/cloud/cloud-init.disabled /etc/cloud/cloud.cfg.d/*installer*.cfg /etc/cloud/cloud.cfg.d/curtin-*.cfg",
      "cloud-init clean --logs --machine-id --configs all",
      "rm -f /var/lib/dbus/machine-id",
      "rm -f /etc/sudoers.d/packer-build ~${var.ssh_user}/.ssh/authorized_keys",
    ]
  }
}
