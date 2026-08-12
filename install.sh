#!/bin/bash

# Omarchy installer for Fedora 44.
#
# quattro ships no install.sh: the Arch ISO is its installer, pacstrapping the
# package set, installing the omarchy/omarchy-settings packages, creating the
# user, and then calling omarchy-setup-system in the target chroot. Fedora has
# no such builder, so this supplies the step. See entrypoint-design.md for the
# reference read of dev's install.sh and what did and did not transfer.
#
# Takes a clean minimal Fedora 44 install to a working Omarchy desktop.
# Excludes every BOOT-CRITICAL step; the closing report says what remains.

set -eEo pipefail

readonly REPO_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
readonly TARGET_PATH="/usr/share/omarchy"
readonly LOG_FILE="/var/log/omarchy-install.log"
readonly DONE_DIR="$HOME/.local/state/omarchy/done"

SKIP_PREFLIGHT=0
FORCE=0
FROM_STEP=""
ASSUME_YES=0

STEPS=(deploy packages system user theme login reconcile)

usage() {
  cat <<USAGE
Usage: ./install.sh [options]

Installs Omarchy on a clean minimal Fedora 44 system. Non-interactive.

Options:
  --yes               Assume yes for any prompt (nothing prompts today)
  --skip-preflight    Skip the preflight checks (not recommended)
  --from STEP         Start at STEP, skipping earlier ones
  --force             Re-run steps even if already marked complete
  -h, --help          Show this message

Steps, in order:
  ${STEPS[*]}
USAGE
}

while (($#)); do
  case "$1" in
    --yes) ASSUME_YES=1; shift ;;
    --skip-preflight) SKIP_PREFLIGHT=1; shift ;;
    --from) FROM_STEP="${2:-}"; shift 2 ;;
    --force) FORCE=1; shift ;;
    -h | --help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 1 ;;
  esac
done

if [[ -n $FROM_STEP ]] && [[ ! " ${STEPS[*]} " == *" $FROM_STEP "* ]]; then
  echo "Error: --from must name one of: ${STEPS[*]}" >&2
  exit 1
fi

# ---------------------------------------------------------------- presentation

CURRENT_STEP=""

say() { printf '\n\033[1;34m==>\033[0m \033[1m%s\033[0m\n' "$1"; }
info() { printf '    %s\n' "$1"; }
warn() { printf '\033[33m    %s\033[0m\n' "$1"; }
fail() { printf '\033[31mError: %s\033[0m\n' "$1" >&2; }

# dev guards against double-trapping with an ERROR_HANDLING flag and captures $?
# before it can be overwritten; both are worth keeping.
ERROR_HANDLED=0

on_error() {
  local exit_code=$?
  ((ERROR_HANDLED)) && exit "$exit_code"
  ERROR_HANDLED=1

  echo
  fail "step '${CURRENT_STEP:-preflight}' failed with exit code $exit_code"
  if [[ -f $LOG_FILE ]]; then
    echo
    echo "Last 20 lines of $LOG_FILE:" >&2
    tail -n 20 "$LOG_FILE" >&2
  fi
  echo
  echo "Nothing after this step ran. Fix the cause and re-run ./install.sh --" >&2
  echo "completed steps are skipped, so it resumes where it stopped." >&2
  exit "$exit_code"
}

trap on_error ERR

# ------------------------------------------------------------------- preflight

preflight() {
  say "Preflight"

  # Fedora 44 specifically: the whole port is pinned to it, including the
  # lionheartp COPR chroot.
  [[ -r /etc/fedora-release ]] || {
    fail "this installer targets Fedora; /etc/fedora-release not found"
    exit 1
  }
  local version
  version=$(rpm -E %fedora 2>/dev/null || echo "")
  [[ $version == "44" ]] || {
    fail "Fedora 44 required, found ${version:-unknown}"
    exit 1
  }
  info "Fedora 44"

  # Must not be root: the install seeds $HOME and needs a real user.
  ((EUID != 0)) || {
    fail "run as your normal user, not root (sudo is called per step)"
    exit 1
  }
  info "running as $USER"

  sudo -n true 2>/dev/null || sudo true || {
    fail "sudo access is required"
    exit 1
  }
  info "sudo available"

  # x86_64 only: the COPR was verified for fedora-44-x86_64.
  [[ $(uname -m) == "x86_64" ]] || {
    fail "x86_64 required, found $(uname -m)"
    exit 1
  }
  info "x86_64"

  # Minimal base. Every proof run was from @core; a Workstation or spin base
  # brings its own display manager and default target and is untested.
  if rpm -q gnome-shell plasma-workspace >/dev/null 2>&1; then
    fail "this expects a minimal Fedora base; a desktop environment is already installed"
    info "tested only against a @core install. Re-run with --skip-preflight to override."
    exit 1
  fi
  info "minimal base"

  # Network: the run downloads ~1.3 GB of packages plus release artifacts.
  curl -fsS --max-time 15 -o /dev/null https://dl.fedoraproject.org/pub/fedora/linux/releases/ 2>/dev/null ||
    curl -fsS --max-time 15 -o /dev/null https://mirrors.fedoraproject.org/ || {
      fail "no network reachable; this installer downloads packages and release artifacts"
      exit 1
    }
  info "network reachable"

  # Already installed: the ISO always runs on a fresh system, this may not.
  if [[ -e $TARGET_PATH/version && -e $HOME/.config/hypr/hyprland.lua ]] && ((!FORCE)); then
    warn "Omarchy already appears installed at $TARGET_PATH"
    warn "completed steps will be skipped; use --force to redo them"
  fi

  info "preflight passed"
}

# ----------------------------------------------------------------------- steps

step_done() { [[ -e $DONE_DIR/install-$1 ]]; }
mark_done() { install -d "$DONE_DIR" && : >"$DONE_DIR/install-$1"; }

# Deploy the repository to the packaging location. Everything after this reads
# $OMARCHY_PATH, so nothing works before it.
step_deploy() {
  sudo rm -rf "$TARGET_PATH"
  sudo install -d "$TARGET_PATH"
  sudo cp -a "$REPO_DIR/." "$TARGET_PATH/"
  sudo rm -rf "$TARGET_PATH/.git"

  # cp -a inherits whatever mode git recorded. On Arch the mode comes from the
  # PKGBUILD's `install -Dm755`, never from the checkout, so a file committed
  # 100644 there still lands executable. Set the modes explicitly rather than
  # trusting the copy: a file committed with the wrong mode should still deploy
  # correctly, and the failure it would otherwise cause -- Permission denied --
  # reads like a missing dependency.
  sudo find "$TARGET_PATH/bin" -type f -exec chmod 0755 {} +
  sudo find "$TARGET_PATH/install" -type f -name '*.sh' -exec chmod 0755 {} +
  sudo find "$TARGET_PATH/default/systemd/system-sleep" -type f -exec chmod 0755 {} +
  # Everything a shebang says is a program gets 0755 wherever it lives, except
  # the .sample hook templates, which omarchy-hook:25 skips by name.
  sudo find "$TARGET_PATH/default" "$TARGET_PATH/config" -type f ! -name '*.sample' \
    -exec sh -c 'head -c2 "$1" | grep -q "#!" && chmod 0755 "$1"' _ {} \; 2>/dev/null || true

  info "deployed to $TARGET_PATH"
}

# The Fedora package layer. Internally ordered and already proven; system-files
# must precede skel, because skel replays /etc/skel and the migration markers
# are written there by system-files.
step_packages() {
  sudo "$TARGET_PATH/bin/omarchy-setup-packages"
}

# Root-scoped DEFER scripts. After packages: theme-system needs yaru-icon-theme,
# firewall needs ufw, docker needs the group moby-engine creates.
step_system() {
  local scripts=(
    config/theme-system.sh
    config/fix-powerprofilesctl-shebang.sh
    config/docker.sh
    config/locate.sh
    config/firewall.sh
    post-install/udev.sh
    post-install/localdb.sh
  )
  for script in "${scripts[@]}"; do
    info "$script"
    sudo env \
      OMARCHY_PATH="$TARGET_PATH" \
      OMARCHY_INSTALL="$TARGET_PATH/install" \
      OMARCHY_INSTALL_USER="$USER" \
      bash "$TARGET_PATH/install/$script"
  done
}

# User-scoped DEFER scripts. Run as the user, not root: all write to $HOME or
# the user dbus session.
step_user() {
  local scripts=(
    user/chromium.sh
    user/git.sh
    user/xcompose.sh
    user/default-keyring.sh
    user/first-run/gtk-primary-paste.sh
  )
  for script in "${scripts[@]}"; do
    info "$script"
    OMARCHY_PATH="$TARGET_PATH" \
      OMARCHY_INSTALL="$TARGET_PATH/install" \
      OMARCHY_USER_NAME="${OMARCHY_USER_NAME:-$USER}" \
      OMARCHY_USER_EMAIL="${OMARCHY_USER_EMAIL:-}" \
      dbus-run-session -- bash "$TARGET_PATH/install/$script"
  done
}

# omarchy-theme-set creates ~/.local/state/omarchy/current/theme, which the
# shell reads at startup for colors.toml.
step_theme() {
  for script in user/theme.sh user/first-run/gnome-theme.sh; do
    info "$script"
    OMARCHY_PATH="$TARGET_PATH" \
      OMARCHY_INSTALL="$TARGET_PATH/install" \
      PATH="$TARGET_PATH/bin:$PATH" \
      dbus-run-session -- bash "$TARGET_PATH/install/$script"
  done
}

# Graphical login. Placed after theme because the greeter theme is deployed
# alongside the user theme, and before reconcile so the final step still closes
# the run. SDDM is the only BOOT-CRITICAL script ported: it is a systemd unit,
# so a failure falls back to a getty. See sddm-design.md.
step_login() {
  sudo env \
    OMARCHY_PATH="$TARGET_PATH" \
    OMARCHY_INSTALL="$TARGET_PATH/install" \
    OMARCHY_INSTALL_USER="$USER" \
    bash "$TARGET_PATH/install/fedora/login.sh"
}

# Arch's ISO creates the user after installing packages, so /etc/skel seeding
# applies to them. A Fedora kickstart creates the user first, so from Omarchy's
# perspective they are pre-existing with no state -- which is what produced the
# "63 pending migrations" notification on first login.
#
# install/fedora/skel.sh seeds users who have no hypr/hyprland.lua, but this
# entrypoint can be invoked by a user created either before or after the tree
# was deployed. Reconcile explicitly so the outcome does not depend on that.
step_reconcile() {
  if [[ ! -e $HOME/.config/hypr/hyprland.lua ]]; then
    info "seeding ~/.config from /etc/skel"
    for entry in /etc/skel/.[!.]* /etc/skel/*; do
      [[ -e $entry ]] || continue
      cp -a "$entry" "$HOME/"
    done
  fi

  local marker_dir="$HOME/.local/state/omarchy/migrations"
  local shipped=0 present=0
  shipped=$(find "$TARGET_PATH/migrations" -maxdepth 1 -name '*.sh' 2>/dev/null | wc -l)
  present=$(find "$marker_dir" -maxdepth 1 -type f 2>/dev/null | wc -l)

  if ((shipped > 0 && present < shipped)); then
    info "pre-marking $shipped shipped migrations (had $present)"
    install -d "$marker_dir"
    for migration in "$TARGET_PATH"/migrations/*.sh; do
      [[ -f $migration ]] && : >"$marker_dir/${migration##*/}"
    done
  else
    info "migrations already marked ($present/$shipped)"
  fi
}

# ------------------------------------------------------------------- reporting

report() {
  cat <<'REPORT'

================================================================================
  Omarchy is installed. What remains is not automated here.
================================================================================

Start a session:

  Reboot. SDDM presents a graphical login and the Omarchy (Hyprland uwsm)
  session is preselected.

  A text console remains available on the other VTs. If the greeter ever fails,
  Ctrl+Alt+F2 gets you a login and `Hyprland` starts a session by hand.

Not done, and why -- 13 of the 14 BOOT-CRITICAL steps remain excluded:

  Login lockout policy  install/config/increase-lockout-limit.sh
  SSH command PATH      install/config/ssh-command-path.sh
  Btrfs snapshots       install/config/snapper.sh
  Kernel/initramfs      install/hardware/{apple,intel,nvidia,surface} variants
  Bootloader cmdline    install/hardware/{intel/fred,asus/*} -> Limine, which
                        has no Fedora equivalent at all.

Five packages are intentionally absent. Run for the reasons and effects:

      omarchy-setup-packages   (re-run is safe; it prints the drop list)

Drift guards -- run after every merge from upstream:

      omarchy-pkg-drift        upstream package manifest vs the Fedora list
      omarchy-pkgbuild-drift   upstream PKGBUILD install map vs system-files.sh

REPORT
}

# ---------------------------------------------------------------------- driver

main() {
  say "Omarchy for Fedora 44"

  ((SKIP_PREFLIGHT)) && warn "preflight skipped" || preflight

  local started=0
  [[ -z $FROM_STEP ]] && started=1

  for step in "${STEPS[@]}"; do
    [[ $step == "$FROM_STEP" ]] && started=1
    ((started)) || { info "skipping $step (before --from $FROM_STEP)"; continue; }

    CURRENT_STEP="$step"

    if ((!FORCE)) && step_done "$step"; then
      say "Step: $step"
      info "already complete, skipping"
      continue
    fi

    say "Step: $step"
    "step_$step"
    mark_done "$step"
    info "done"
  done

  CURRENT_STEP=""
  report
}

main "$@"
