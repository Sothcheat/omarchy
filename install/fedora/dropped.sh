#!/bin/bash

# Report the packages from omarchy-base.packages that are deliberately not
# installed on Fedora, with the reason for each.
#
# Every one was investigated for a COPR, a vendored binary, and a source build
# before being dropped (see requirements.md). Four are pacman-ecosystem tools
# that cannot exist without libalpm; one solves a problem Fedora does not have;
# one has no call site at all.
#
# This exits 0. The install is complete for Fedora -- these are not failures,
# and the consequences of each drop are printed so they are not silently lost.

set -uo pipefail

DROPPED_FILE="$OMARCHY_INSTALL/fedora/dropped.packages"

[[ -f $DROPPED_FILE ]] || {
  echo "Error: dropped list not found: $DROPPED_FILE" >&2
  exit 1
}

mapfile -t dropped < <(sed -e 's/[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d' "$DROPPED_FILE")

((${#dropped[@]})) || exit 0

echo
echo "${#dropped[@]} package(s) intentionally not installed on Fedora:"
for pkg in "${dropped[@]}"; do
  case "$pkg" in
    expac)
      reason="libalpm query tool. No pacman database exists to query."
      effect="omarchy-debug omits its installed-package listing." ;;
    pacman-contrib)
      reason="paccache/checkupdates/pactree. Pacman utilities."
      effect="omarchy-update-available always reports no updates; the bar's update widget stays quiet." ;;
    yay)
      reason="AUR helper. The AUR does not exist on Fedora."
      effect="omarchy-pkg-aur-* and omarchy-pkg-remove's AUR path are inert." ;;
    kernel-modules-hook)
      reason="Keeps the running kernel's modules alive across upgrades. Fedora does not have this problem: dnf's installonly_limit keeps previous kernels installed, so /lib/modules/\$(uname -r) is never removed underneath a running system."
      effect="None. linux-modules-cleanup.service is not enabled; see install/config/enable-services.sh." ;;
    gnome-themes-extra)
      reason="Adwaita GTK2 theme. Fedora dropped GTK2 Adwaita entirely."
      effect="No call site anywhere in bin/ or install/. GTK2-only applications render unthemed." ;;
    *)
      reason="no reason recorded"
      effect="unknown" ;;
  esac
  printf '  %s\n      why:    %s\n      effect: %s\n' "$pkg" "$reason" "$effect"
done
echo
echo "See requirements.md for the evidence behind each."

exit 0
