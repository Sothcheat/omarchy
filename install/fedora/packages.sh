#!/bin/bash

# Install the Fedora translation of omarchy-base.packages.
#
# This is the step the Arch ISO performs with pacstrap; upstream has no script
# for it, because install/ assumes packages already exist. See install-map.md.

set -euo pipefail

PACKAGES_FILE="$OMARCHY_INSTALL/fedora/omarchy-base.fedora.packages"

[[ -f $PACKAGES_FILE ]] || {
  echo "Error: package list not found: $PACKAGES_FILE" >&2
  exit 1
}

mapfile -t packages < <(sed -e 's/[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d' "$PACKAGES_FILE")

((${#packages[@]})) || {
  echo "Error: package list is empty: $PACKAGES_FILE" >&2
  exit 1
}

echo "Installing ${#packages[@]} packages..."

# --setopt=strict=1 makes dnf fail the whole transaction if any named package is
# unavailable, rather than quietly skipping it.
dnf -y install --setopt=strict=1 "${packages[@]}"

# Secondary check: dnf can report success in states where a package did not land.
missing=()
for pkg in "${packages[@]}"; do
  rpm -q "$pkg" &>/dev/null || missing+=("$pkg")
done

if ((${#missing[@]})); then
  echo -e "\033[31mError: ${#missing[@]} package(s) did not install:\033[0m" >&2
  printf '  %s\n' "${missing[@]}" >&2
  exit 1
fi

echo "All ${#packages[@]} packages present."
