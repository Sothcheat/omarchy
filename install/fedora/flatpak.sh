#!/bin/bash

# Add Flathub and install the GUI leaf applications that no Omarchy script
# invokes by name.
#
# Fedora ships flatpak but not the Flathub remote. Flatpak binaries are not on
# PATH, so `command -v` and omarchy-cmd-present cannot see them -- a package
# only qualifies here if call-site analysis shows nothing runs it by name.
# See requirements.md for the evidence behind each entry.
#
# Omarchy theming is not applied to Flatpak applications, by decision.

set -euo pipefail

FLATHUB_URL="https://dl.flathub.org/repo/flathub.flatpakrepo"

# app-id per application. Both were verified as uninvoked by any script.
FLATPAK_APPS=(
  org.localsend.localsend_app
  com.moonlight_stream.Moonlight
)

command -v flatpak >/dev/null || dnf -y install --setopt=strict=1 flatpak >/dev/null

# --if-not-exists makes this idempotent.
flatpak remote-add --if-not-exists flathub "$FLATHUB_URL"

flatpak remotes --columns=name | grep -qx flathub || {
  echo "Error: flathub remote was not added" >&2
  exit 1
}

# A fresh remote has no appstream metadata until it is synced; installs by
# app-id work without it, but `flatpak search` returns nothing. Sync once so a
# first-boot search is not empty.
flatpak update --appstream --noninteractive >/dev/null 2>&1 || true

echo "Installing ${#FLATPAK_APPS[@]} Flatpak application(s)..."

for app in "${FLATPAK_APPS[@]}"; do
  if flatpak info "$app" >/dev/null 2>&1; then
    echo "  $app already installed"
    continue
  fi
  flatpak install --system --noninteractive --assumeyes flathub "$app" >/dev/null || {
    echo "Error: failed to install flatpak $app" >&2
    exit 1
  }
  echo "  $app installed"
done

missing=()
for app in "${FLATPAK_APPS[@]}"; do
  flatpak info "$app" >/dev/null 2>&1 || missing+=("$app")
done

if ((${#missing[@]})); then
  echo -e "\033[31mError: ${#missing[@]} flatpak(s) did not install:\033[0m" >&2
  printf '  %s\n' "${missing[@]}" >&2
  exit 1
fi

echo "All Flatpak applications present."
