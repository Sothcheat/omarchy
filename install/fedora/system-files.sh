#!/bin/bash

# Deploy the state that Arch's omarchy / omarchy-settings packages install and
# that no install/ script ever creates.
#
# Mapping taken from the upstream PKGBUILDs in omacom-io/omarchy-pkgs
# (pkgbuilds/omarchy-dev, pkgbuilds/omarchy-settings-dev). Without this, units
# sit in /usr/share/omarchy/default/systemd where systemd never looks, omarchy-*
# commands are off PATH, xdg-terminal-exec has no terminal list, and the uwsm
# session never exports OMARCHY_PATH.
#
# BOOT-CRITICAL paths are deliberately skipped; see the SKIPPED block at the end.

set -euo pipefail

SRC="$OMARCHY_PATH"

[[ -d $SRC/default && -d $SRC/config ]] || {
  echo "Error: expected Omarchy tree at $SRC" >&2
  exit 1
}

# --- commands on PATH -------------------------------------------------------
# Upstream installs bin/* to /usr/bin and symlinks them back under
# /usr/share/omarchy/bin. Keep that shape so $OMARCHY_PATH/bin still resolves.
install -d /usr/bin
for binary in "$SRC"/bin/*; do
  [[ -f $binary ]] || continue
  install -m 0755 "$binary" "/usr/bin/${binary##*/}"
done

# --- session environment ----------------------------------------------------
# uwsm sources this; it is what exports OMARCHY_PATH for the whole session.
install -Dm644 "$SRC/default/uwsm/env.d/10-omarchy" /usr/share/uwsm/env.d/10-omarchy
install -Dm644 "$SRC/default/environment.d/10-omarchy-fcitx.conf" \
  /usr/lib/environment.d/10-omarchy-fcitx.conf
install -Dm644 "$SRC/etc/profile.d/omarchy.sh" /etc/profile.d/omarchy.sh

# --- fonts ------------------------------------------------------------------
install -Dm644 "$SRC/default/fontconfig/conf.avail/50-omarchy.conf" \
  /usr/share/fontconfig/conf.avail/50-omarchy.conf
install -d /etc/fonts/conf.d
ln -sfn /usr/share/fontconfig/conf.avail/50-omarchy.conf /etc/fonts/conf.d/50-omarchy.conf

# --- terminal + mime --------------------------------------------------------
# xdg-terminal-exec reads this to decide what SUPER+Return actually launches.
install -Dm644 "$SRC/default/xdg-terminal-exec/hyprland-xdg-terminals.list" \
  /usr/share/xdg-terminal-exec/hyprland-xdg-terminals.list
install -Dm644 "$SRC/default/applications/mimeapps.list" \
  /usr/share/applications/mimeapps.list

# --- systemd user units -----------------------------------------------------
install -d /usr/lib/systemd/user
for unit in bt-agent omarchy-sleep-lock omarchy-recover-internal-monitor \
            omarchy-migrate-notify omarchy-tailscale-receive omarchy-fcitx5 \
            omarchy-speaker-tuning omarchy-crash-watch; do
  src="$SRC/default/systemd/user/$unit.service"
  [[ -f $src ]] && install -m 0644 "$src" "/usr/lib/systemd/user/$unit.service"
done
# Compatibility alias upstream ships for the pre-rename unit.
ln -sfn omarchy-migrate-notify.service /usr/lib/systemd/user/omarchy-update-user-notify.service
install -Dm644 "$SRC/default/systemd/user/app.slice.d/10-oomd.conf" \
  /usr/lib/systemd/user/app.slice.d/10-oomd.conf
install -Dm644 "$SRC/default/systemd/zram-generator.conf.d/90-omarchy.conf" \
  /usr/lib/systemd/zram-generator.conf.d/90-omarchy.conf

# --- system-sleep hooks -----------------------------------------------------
install -d /usr/lib/systemd/system-sleep
for hook in "$SRC"/default/systemd/system-sleep/*; do
  [[ -f $hook ]] && install -m 0755 "$hook" "/usr/lib/systemd/system-sleep/${hook##*/}"
done

# --- /etc drop-ins the package owns ----------------------------------------
# Everything under etc/ except the BOOT-CRITICAL paths listed at the end.
etc_files=(
  docker/daemon.json
  fastfetch/config.jsonc
  gnupg/dirmngr.conf
  modprobe.d/omarchy-usb-autosuspend.conf
  NetworkManager/conf.d/omarchy-wifi-powersave.conf
  sysctl.d/90-omarchy-file-watchers.conf
  sysctl.d/99-omarchy-sysctl.conf
  systemd/logind.conf.d/10-ignore-power-button.conf
  systemd/logind.conf.d/20-inhibit-delay.conf
  systemd/oomd.conf.d/10-omarchy.conf
  systemd/resolved.conf.d/10-disable-multicast.conf
  systemd/resolved.conf.d/20-docker-dns.conf
  systemd/system.conf.d/10-faster-shutdown.conf
  systemd/system.conf.d/20-omarchy-nofile.conf
  systemd/user.conf.d/20-omarchy-nofile.conf
  systemd/system/docker.service.d/no-block-boot.conf
  systemd/system/plocate-updatedb.service.d/ac-only.conf
  systemd/system/user@.service.d/10-faster-shutdown.conf
  tmpfiles.d/omarchy-zswap.conf
)
for rel in "${etc_files[@]}"; do
  [[ -f $SRC/etc/$rel ]] && install -Dm644 "$SRC/etc/$rel" "/etc/$rel"
done

# sudoers.d must be 0440 or sudo refuses the whole directory.
install -d -m 0750 /etc/sudoers.d
for policy in "$SRC"/etc/sudoers.d/*; do
  [[ -f $policy ]] && install -m 0440 "$policy" "/etc/sudoers.d/${policy##*/}"
done

# --- staged upstream-owned overrides ---------------------------------------
# Upstream stages rather than owns these; post-install copies them in.
install -d /usr/share/omarchy/etc-overrides
install -m 0644 "$SRC/default/bashrc" /usr/share/omarchy/etc-overrides/dot.bashrc
install -m 0644 "$SRC/etc/nsswitch.conf" /usr/share/omarchy/etc-overrides/nsswitch.conf
install -m 0644 "$SRC/etc/cups/cups-browsed.conf" \
  /usr/share/omarchy/etc-overrides/cups-cups-browsed.conf

# --- application launchers and icons ---------------------------------------
install -d /etc/skel/.local/share/applications
for desktop in "$SRC"/applications/*.desktop "$SRC"/applications/hidden/*.desktop; do
  [[ -f $desktop ]] && install -m 0644 "$desktop" "/etc/skel/.local/share/applications/"
done

if [[ -d $SRC/applications/icons ]]; then
  install -d /usr/share/icons/hicolor/256x256/apps /usr/share/icons/hicolor/scalable/apps
  for icon in "$SRC"/applications/icons/*; do
    [[ -f $icon ]] || continue
    name="${icon##*/}"
    id=$(printf '%s\n' "${name%.*}" | tr '[:upper:]' '[:lower:]' | sed 's/[^[:alnum:]]\+/-/g; s/^-//; s/-$//')
    if [[ $name == *.svg ]]; then
      install -m 0644 "$icon" "/usr/share/icons/hicolor/scalable/apps/$id.svg"
    else
      magick "$icon" -thumbnail 256x256 -background transparent -gravity center \
        -extent 256x256 "PNG32:/usr/share/icons/hicolor/256x256/apps/$id.png" 2>/dev/null || true
    fi
  done
  gtk-update-icon-cache -f /usr/share/icons/hicolor >/dev/null 2>&1 || true
fi

# --- migration markers for new users ---------------------------------------
# Fresh users are already on this layout, so shipped migrations are pre-marked.
install -d /etc/skel/.local/state/omarchy/migrations
for migration in "$SRC"/migrations/*.sh; do
  [[ -f $migration ]] && : >"/etc/skel/.local/state/omarchy/migrations/${migration##*/}"
done

systemctl daemon-reload
systemd-tmpfiles --create /etc/tmpfiles.d/omarchy-zswap.conf >/dev/null 2>&1 || true

echo "Deployed package-owned system files."

# --- SKIPPED, with reasons --------------------------------------------------
# Not installed here, deliberately:
#
#   etc/limine-entry-tool.d/*      BOOT-CRITICAL. Limine bootloader; Fedora uses
#                                  GRUB2/BLS. Out of scope.
#   etc/mkinitcpio.conf.d/*        BOOT-CRITICAL. Fedora uses dracut.
#   etc/plymouth/plymouthd.conf    BOOT-CRITICAL. Boot splash.
#   etc/sddm.conf.d/*              BOOT-CRITICAL. Display manager.
#   etc/security/faillock.conf     BOOT-CRITICAL. PAM lockout policy.
#   default/libalpm/hooks/*        Arch-only. pacman hooks have no dnf analogue;
#                                  the closest is a dnf plugin, which is a
#                                  different mechanism, not a translation.
#   etc-overrides/os-release       Upstream replaces /etc/os-release with
#                                  ID=omarchy, ID_LIKE=arch. On Fedora that
#                                  would misidentify the distro to dnf, DNF
#                                  plugins and any ID_LIKE consumer. Staged
#                                  above is deliberate; installing it is not.
