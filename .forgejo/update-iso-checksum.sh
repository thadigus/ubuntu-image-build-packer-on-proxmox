#!/usr/bin/env sh
# Renovate runs this after bumping ubuntu_version, to pin the new ISO's checksum from Ubuntu's SHA256SUMS.
set -eu
template=${1:-ubuntu-base-install.pkr.hcl}
version=$(sed -n 's/^ *ubuntu_version *= *"\([^"]*\)".*/\1/p' "$template")
[ -n "$version" ] || { echo "no ubuntu_version in $template" >&2; exit 1; }
iso="ubuntu-$version-live-server-amd64.iso"
sum=$(curl -fsSL "https://releases.ubuntu.com/$version/SHA256SUMS" | awk -v iso="*$iso" '$2 == iso { print $1 }')
[ -n "$sum" ] || { echo "no checksum for $iso" >&2; exit 1; }
sed -i.bak "s|^\( *ubuntu_iso_checksum *= *\"\)sha256:[0-9a-f]*\"|\1sha256:$sum\"|" "$template"
rm -f "$template.bak"
echo "$iso -> sha256:$sum"
