#!/bin/bash

# Graphical login via SDDM.
#
# Upstream installs and enables nothing here: install/login/sddm.sh only strips
# gnome-keyring lines from /etc/pam.d/sddm, and the single `systemctl enable
# sddm.service` lives in install/config/enable-services.sh. Everything else --
# the greeter theme, the compositor config, the session file and the
# /etc/sddm.conf.d drop-ins -- is installed by the omarchy-settings package.
# Mapping taken from omacom-io/omarchy-pkgs (pkgbuilds/omarchy-settings-dev,
# lines 285-291) and etc/sddm.conf.d/. See sddm-design.md.
#
# SDDM is the only BOOT-CRITICAL script ported: it is a systemd unit, so a
# failure falls back to a getty, which is the state the system is already in.
# Nothing here touches getty, and the step asserts as much before finishing.

set -euo pipefail

SRC="$OMARCHY_PATH"

[[ -d $SRC/default/sddm ]] || {
  echo "Error: SDDM assets not found at $SRC/default/sddm" >&2
  exit 1
}

# The sddm package must already be present; it is in the Fedora manifest, and it
# is what creates the `sddm` system user the greeter runs as.
rpm -q sddm >/dev/null 2>&1 || {
  echo "Error: sddm is not installed; packages.sh should have installed it" >&2
  exit 1
}
getent passwd sddm >/dev/null || {
  echo "Error: the sddm user does not exist" >&2
  exit 1
}

# --- greeter theme ----------------------------------------------------------
install -d -m 0755 /usr/share/sddm/themes
rm -rf /usr/share/sddm/themes/omarchy
# cp -a inherits git's modes; the explicit chmods below are what upstream's
# PKGBUILD specifies (omarchy-settings-dev:287-288) and are what actually set
# the mode. Kept as a separate pass because the theme is a whole tree.
cp -a "$SRC/default/sddm/omarchy" /usr/share/sddm/themes/
find /usr/share/sddm/themes/omarchy -type d -exec chmod 0755 {} +
find /usr/share/sddm/themes/omarchy -type f -exec chmod 0644 {} +
echo "  greeter theme -> /usr/share/sddm/themes/omarchy"

# --- greeter compositor config ---------------------------------------------
install -Dm644 "$SRC/default/sddm/hyprland.lua" /usr/share/sddm/hyprland.lua
echo "  greeter compositor config -> /usr/share/sddm/hyprland.lua"

# --- session file -----------------------------------------------------------
# SDDM's compiled SessionDir already includes /usr/local/share/wayland-sessions
# on Fedora; only the directory is missing. The session runs uwsm, which is what
# exports OMARCHY_PATH via /usr/share/uwsm/env.d/10-omarchy.
install -Dm644 "$SRC/default/wayland-sessions/omarchy.desktop" \
  /usr/local/share/wayland-sessions/omarchy.desktop
echo "  session -> /usr/local/share/wayland-sessions/omarchy.desktop"

# --- sddm drop-ins ----------------------------------------------------------
# Fedora ships /etc/sddm.conf.d/ empty, so there is nothing to clobber.
for conf in "$SRC"/etc/sddm.conf.d/*.conf; do
  [[ -f $conf ]] || continue
  install -Dm644 "$conf" "/etc/sddm.conf.d/${conf##*/}"
  echo "  config -> /etc/sddm.conf.d/${conf##*/}"
done

# The compositor command must exist or the greeter cannot start.
command -v start-hyprland >/dev/null || {
  echo "Error: start-hyprland not found; /etc/sddm.conf.d/10-wayland.conf needs it" >&2
  exit 1
}

# --- lock screen PAM --------------------------------------------------------
# bin/omarchy-setup-lock writes this file with `account include
# system-local-login`, which is Arch's pambase and does not exist on Fedora.
# The file itself is Omarchy's -- Fedora ships nothing by this name -- so it is
# written here directly with the include translated to Fedora's system-auth.
#
# This is the stack hyprlock authenticates against. Without it the lock screen
# engages (omarchy-sleep-lock is active) with nothing to unlock against.
install -Dm644 /dev/stdin /etc/pam.d/omarchy-lock-password <<'PAM'
#%PAM-1.0
auth       required                    pam_faillock.so preauth silent deny=10 unlock_time=120
-auth      [success=2 default=ignore]  pam_systemd_home.so
auth       [success=1 default=bad]     pam_unix.so try_first_pass nullok
auth       [default=die]               pam_faillock.so authfail deny=10 unlock_time=120
auth       optional                    pam_permit.so
auth       required                    pam_env.so
auth       required                    pam_faillock.so authsucc
account    include                     system-auth
PAM
echo "  lock screen PAM -> /etc/pam.d/omarchy-lock-password (include: system-auth)"

# Upstream also writes /etc/pam.d/omarchy-lock-fingerprint when fprintd reports
# an enrolled finger. Nothing is enrolled here and fprintd is not installed, so
# upstream's own else-branch applies: remove any stale file.
rm -f /etc/pam.d/omarchy-lock-fingerprint

# --- last-user state --------------------------------------------------------
# The greeter theme has no username field: Main.qml:85-106 renders one password
# TextInput and calls sddm.login(root.currentUser, ...), where
#   Main.qml:10  property string currentUser: userModel.lastUser
#
# lastUser comes from SDDM's own state file. On a fresh install that file does
# not exist, currentUser is empty, and every login attempt fails with
#   pam_unix(sddm:auth): check pass; user unknown
#
# Upstream never hits this because, as install/login/sddm.sh says in its own
# comment, "The ISO owns autologin/session state". This installer is the ISO
# equivalent, so it seeds the same state. SDDM owns this path; Fedora ships
# nothing there, so there is nothing to clobber. SDDM rewrites the file itself
# on every subsequent login.
sddm_state="/var/lib/sddm/state.conf"
install_user="${OMARCHY_INSTALL_USER:-${SUDO_USER:-}}"
if [[ -n $install_user ]] && getent passwd "$install_user" >/dev/null; then
  if [[ ! -f $sddm_state ]]; then
    install -d -o sddm -g sddm -m 0755 /var/lib/sddm
    install -o sddm -g sddm -m 0600 /dev/stdin "$sddm_state" <<STATE
[Last]
User=$install_user
Session=/usr/local/share/wayland-sessions/omarchy.desktop
STATE
    echo "  last user -> $install_user (seeded $sddm_state)"
  else
    echo "  last user -> $sddm_state already exists, left alone"
  fi
else
  echo "Error: cannot determine the install user; the greeter has no username" >&2
  echo "       field and would authenticate with an empty user." >&2
  exit 1
fi

# --- enable ------------------------------------------------------------------
# Fedora's sddm package enables the unit by preset, but a minimal install
# defaults to multi-user.target, so it never starts. Setting the default target
# is the actual missing piece -- upstream never needs it because an Arch desktop
# install is already graphical.
systemctl enable sddm.service >/dev/null 2>&1 || true
systemctl set-default graphical.target >/dev/null
echo "  default target -> $(systemctl get-default)"

# --- getty must survive ------------------------------------------------------
# A graphical login that works only because tty was removed is a failure. Assert
# rather than assume.
getty_state=$(systemctl is-enabled getty@tty1.service 2>&1 || true)
case "$getty_state" in
  masked | disabled)
    echo "Error: getty@tty1.service is $getty_state -- refusing to leave the system" >&2
    echo "       without a text-console fallback." >&2
    exit 1
    ;;
esac
systemctl is-enabled autovt@tty2.service >/dev/null 2>&1 ||
  systemctl unmask getty@tty2.service >/dev/null 2>&1 || true
echo "  getty@tty1: $getty_state (fallback preserved)"

echo "Graphical login configured."
