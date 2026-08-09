#!/bin/bash

# Enable the third-party repositories the Fedora package set needs.
#
# Each COPR is restricted with includepkgs= to exactly the packages taken from
# it, so unrelated content in those repos can never enter the dependency solve.
# See manifest-fedora.md for which package comes from where.

set -euo pipefail

dnf -y install dnf5-plugins >/dev/null

# Enable a COPR without its default (unrestricted) repo file, then pin it.
# copr enable is idempotent; re-running rewrites the same file.
enable_copr() {
  local owner_project="$1" repo_id="$2" includes="$3"
  local repo_file="/etc/yum.repos.d/_copr:copr.fedorainfracloud.org:${repo_id}.repo"

  dnf -y copr enable "$owner_project" >/dev/null

  [[ -f $repo_file ]] || {
    echo "Error: expected COPR repo file not found: $repo_file" >&2
    exit 1
  }

  # Drop any previous includepkgs so re-runs do not stack duplicates.
  sed -i '/^includepkgs=/d' "$repo_file"
  sed -i "0,/^enabled=1/s//enabled=1\nincludepkgs=${includes}/" "$repo_file"

  grep -q '^includepkgs=' "$repo_file" || {
    echo "Error: failed to pin $owner_project with includepkgs=" >&2
    exit 1
  }
}

enable_copr lionheartp/Hyprland lionheartp:Hyprland \
  "hyprland aquamarine hyprcursor hyprgraphics hyprlang hyprutils hyprwire hyprtoolkit hyprpicker hyprsunset hyprland-guiutils xdg-desktop-portal-hyprland quickshell uwsm gpu-screen-recorder"

enable_copr agaspar/omedora-4 agaspar:omedora-4 \
  "mise starship usage tensaku omacut omawrite hyprland-preview-share-picker lazygit lazydocker python3-terminaltexteffects omedora-nerd-fonts"

enable_copr lecris/moonlight lecris:moonlight \
  "moonlight-qt"

dnf -y makecache >/dev/null

echo "Repositories enabled and pinned."
