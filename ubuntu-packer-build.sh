#!/usr/bin/env sh
set -eu
cd "$(dirname "$0")"
key_dir=$(mktemp -d)
trap 'rm -rf "$key_dir"' EXIT
ssh-keygen -q -t ed25519 -N "" -C packer-build -f "$key_dir/build_key"
PKR_VAR_ssh_private_key_file=$key_dir/build_key
PKR_VAR_build_key=$(cat "$key_dir/build_key.pub")
PKR_VAR_build_passwd_local=$(openssl rand -base64 48 | openssl passwd -6 -stdin)
export PKR_VAR_ssh_private_key_file PKR_VAR_build_key PKR_VAR_build_passwd_local
packer init .
packer build -force "$@" .
