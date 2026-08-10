#!/bin/bash

# Seed /etc/skel with Omarchy's shipped user configuration.
#
# On Arch the omarchy package installs config/ into /etc/skel, and useradd -m
# copies it into a new user's $HOME. That is packaging, not an install script,
# so there is no upstream counterpart -- the same structural gap as the package
# set itself (see install-map.md). omarchy-reinstall-configs:19 confirms the
# contract: it replays `cp -af /etc/skel/. ~/` to resync a user.
#
# Without this, ~/.config/hypr never exists, Hyprland falls back to its own
# defaults, and no Omarchy keybinds or autostart (including the shell) load.

set -euo pipefail

SKEL_DIR="/etc/skel"
CONFIG_SRC="$OMARCHY_PATH/config"

[[ -d $CONFIG_SRC ]] || {
  echo "Error: config source not found: $CONFIG_SRC" >&2
  exit 1
}

install -d "$SKEL_DIR/.config"
cp -af "$CONFIG_SRC/." "$SKEL_DIR/.config/"

# Sanity: the Hyprland entrypoint is what makes a session an Omarchy session.
[[ -f $SKEL_DIR/.config/hypr/hyprland.lua ]] || {
  echo "Error: /etc/skel/.config/hypr/hyprland.lua missing after seeding" >&2
  exit 1
}

echo "Seeded /etc/skel/.config from $CONFIG_SRC"

# Existing users predate /etc/skel, so seed any real user that has no Omarchy
# config yet. Matches what useradd -m would have done at creation time.
while IFS=: read -r username _ uid _ _ home _; do
  ((uid >= 1000 && uid < 65534)) || continue
  [[ -d $home ]] || continue
  [[ -e $home/.config/hypr/hyprland.lua ]] && continue

  # Copy the whole skel tree, not just .config. It also carries
  # .local/share/applications and the migration markers that
  # system-files.sh writes -- upstream ships those through /etc/skel so a
  # freshly created user starts with shipped migrations already marked done.
  # A Fedora kickstart creates the user before Omarchy is installed, so
  # without this the user looks "existing" to Omarchy and is told there are
  # dozens of pending migrations on first login.
  #
  # Copy entry by entry rather than `cp -a $SKEL_DIR/. $home/`: that form
  # applies /etc/skel's own ownership and mode to $home itself, leaving the
  # user's home directory owned by root.
  for entry in "$SKEL_DIR"/.[!.]* "$SKEL_DIR"/*; do
    [[ -e $entry ]] || continue
    cp -a "$entry" "$home/"
    chown -R "$username":"$username" "$home/${entry##*/}"
  done
  echo "Seeded existing user '$username' from /etc/skel"
done < /etc/passwd
