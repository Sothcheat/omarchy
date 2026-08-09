#!/bin/bash

# Report the packages from omarchy-base.packages that have no Fedora path.
#
# These are recorded rather than silently dropped. Four are pacman-ecosystem
# tools that cannot function without libalpm; the fifth is a GTK2 theme Fedora
# no longer ships. See manifest-fedora.md for the query evidence.
#
# This step exits non-zero on purpose: the install is incomplete relative to
# upstream, and that should be visible rather than green.

set -uo pipefail

BLOCKED_FILE="$OMARCHY_INSTALL/fedora/blocked.packages"

[[ -f $BLOCKED_FILE ]] || {
  echo "Error: blocked list not found: $BLOCKED_FILE" >&2
  exit 1
}

mapfile -t blocked < <(sed -e 's/[[:space:]]*#.*$//' -e '/^[[:space:]]*$/d' "$BLOCKED_FILE")

((${#blocked[@]})) || exit 0

echo
echo -e "\033[33m${#blocked[@]} package(s) from omarchy-base.packages have no Fedora path:\033[0m"
for pkg in "${blocked[@]}"; do
  case "$pkg" in
    expac)               reason="libalpm query tool; meaningless without pacman" ;;
    pacman-contrib)      reason="paccache/checkupdates/pactree; pacman utilities" ;;
    yay)                 reason="AUR helper; the AUR does not exist on Fedora" ;;
    kernel-modules-hook) reason="pacman hook preserving the running kernel's modules" ;;
    gnome-themes-extra)  reason="Adwaita GTK2 theme; Fedora dropped GTK2 Adwaita" ;;
    *)                   reason="no Fedora path recorded" ;;
  esac
  printf '  %-22s %s\n' "$pkg" "$reason"
done
echo
echo "Everything else installed. See manifest-fedora.md for evidence."

exit 1
