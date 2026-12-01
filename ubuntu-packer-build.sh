#!/usr/bin/env sh
set -eu
dir=$(dirname "$0")
key_dir=$(mktemp -d)
trap 'rm -rf "$key_dir"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
ssh-keygen -q -t ed25519 -N "" -C packer-build -f "$key_dir/build_key"
build_key=$(cat "$key_dir/build_key.pub")
PKR_VAR_build_passwd_local=$(openssl rand -base64 48 | openssl passwd -6 -stdin)
export PKR_VAR_build_passwd_local
packer init "$dir"
packer build -force -warn-on-undeclared-var \
  -var "ssh_private_key_file=$key_dir/build_key" \
  -var "build_key=$build_key" \
  "$@" "$dir"
