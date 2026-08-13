# Omarchy for Fedora 44

A port of [Omarchy](https://github.com/basecamp/omarchy) (the `quattro` branch) to
Fedora 44.

Upstream Omarchy is by [Basecamp](https://github.com/basecamp/omarchy) and targets Arch
Linux. This fork changes only what Fedora requires. The upstream MIT license applies
unchanged; see [LICENSE](LICENSE).

This is a personal port. **No support is promised.** Read the whole of this file before
running anything — it will reconfigure your machine.

## Requirements

These are hard requirements, not recommendations.

- **Fedora 44.** Not 43, not rawhide. The installer refuses anything else. The Hyprland
  COPR is pinned to the `fedora-44-x86_64` chroot.
- **A minimal install.** Everything was built and tested against a `@core` Fedora 44
  install. **Workstation, KDE, and other spins were never tested and are not supported** —
  they bring their own display manager and default target. The installer refuses if it
  finds a desktop environment already installed.
- **x86_64.**
- **A normal user with sudo.** Do not run the installer as root.
- **Network.** The install downloads roughly 1.3 GB.

## Install

```bash
sudo dnf install -y git
git clone https://github.com/Sothcheat/omarchy.git
cd omarchy
./install.sh
```

The first line is not optional: a `@core` Fedora 44 install does not ship `git`, so the
clone fails without it. Nothing else needs installing by hand.

The install itself is one command, unattended, no prompts. Expect **10–35 minutes**, almost entirely package
downloads — the spread is mirror speed, not the script.

Then reboot. SDDM presents a graphical login with the Omarchy session preselected.

Useful flags:

```
./install.sh --from STEP     # resume at a named step
./install.sh --force         # re-run steps already marked complete
./install.sh --skip-preflight
```

The installer is **idempotent** (a second run takes about 2 seconds and skips everything)
and **resumable** (a failed or killed run re-runs safely; completed steps are skipped).

## What works

- **Package layer** — 129 Fedora packages plus vendored and source-built software that
  Fedora does not carry. Installer exits 0.
- **Full desktop** — the Quickshell shell, bar, theme, keybindings, terminal, launcher,
  and the Setup menu.
- **Graphical login** — SDDM with the Omarchy greeter theme, verified across three boots.
- **Lock screen** — authenticates against a PAM stack written for Fedora.
- **Flatpak** — Flathub is added; LocalSend and Moonlight install from it.
- **`omarchy update`** — `dnf upgrade` plus Flathub, with orphan review and the
  reboot/restart prompts. Same command and flags as upstream.
- **Install and Remove menus** — the Package tab is dnf (COPRs included, so it covers CLI
  tools); the Flatpak tab searches and installs from Flathub. Both have matching uninstall
  paths. Cross-source duplicates are marked at search time and warn before installing.
- **Browsers** — Chrome, Edge, Brave, Brave Origin, Firefox and Zen all install from
  Fedora-native sources (the vendors' own RPM repos, and a pinned COPR for Zen).
- **Two drift guards** — `omarchy-pkg-drift` and `omarchy-pkgbuild-drift`, which report
  when upstream changes something this port has hand-translated. Run both after any merge
  from upstream.

## What does not work yet

**13 of the 14 BOOT-CRITICAL scripts are not ported.** SDDM is the only one done. Not
ported, and what you lose:

| not ported | consequence |
|---|---|
| `install/config/snapper.sh` | **No btrfs snapshots and no rollback.** If something breaks there is nothing to roll back to. |
| `install/config/lockscreen-pam.sh` | Upstream's own PAM setup is unused; this port writes its own equivalent. |
| `install/config/increase-lockout-limit.sh` | Failed-login lockout stays at Fedora's default, not Omarchy's. |
| `install/config/ssh-command-path.sh` | Non-login SSH commands miss `~/.local/bin` and the mise shims. |
| plymouth (`etc/plymouth/plymouthd.conf`) | No Omarchy boot splash. |
| dracut / initramfs (`etc/mkinitcpio.conf.d/*`) | Upstream's initramfs drop-ins are mkinitcpio; Fedora uses dracut. Not translated. |
| bootloader (`etc/limine-entry-tool.d/*`, `install/hardware/intel/fred.sh`, `install/hardware/asus/*`) | Limine has **no Fedora equivalent**. No Omarchy kernel cmdline tweaks. |
| `install/hardware/apple/fix-t2.sh`, `intel/ptl-kernel.sh`, `apple/fix-spi-keyboard.sh`, `fix-surface-keyboard.sh`, `nvidia.sh` | Hardware-specific kernel and DKMS work, untouched. |
| SELinux policy | Not modified. Fedora's policy is left as shipped. |

Also not working or not proven:

- **Suspend/resume unlock is unverified.** The lock engages before suspend, but QEMU
  cannot resume from S3, so the unlock-after-resume path was never exercised. **Test this
  with an SSH session open before you rely on it.**
- **No hardware acceleration was ever tested.** Every run was in a VM on `llvmpipe`. On a
  real GPU, check `glxinfo -B` names your card and not `llvmpipe`.
- **`install/omarchy-other.packages` is not translated.** Hardware-gated scripts would
  fail at package installation on matching hardware.
- **Five packages are deliberately not installed** — `expac`, `pacman-contrib`, `yay`,
  `kernel-modules-hook`, `gnome-themes-extra`. Four are pacman-ecosystem tools that cannot
  exist without libalpm; the fifth is a GTK2 theme Fedora dropped. The installer prints
  each one's reason and its user-visible effect. Neither of the two consequences that used
  to follow still applies: `omarchy-debug` lists packages via `rpm -qa`, and
  `omarchy-update-available` reports dnf's upgrade set plus Flathub.
- **The Install > Services and Install > Gaming entries do not work.** They ask dnf for
  Arch package names (`nordvpn-bin`, `once-bin`, `heroic-games-launcher-bin`, `spotify`
  and others) and fail with `no match for argument`. Each needs its own Fedora source
  decided. The full list is in the port notes. Browsers are the exception — those are
  ported.
- **Release channels are gone.** Update > Channel is hidden. Upstream's stable/rc/edge/dev
  are pacman repositories on Omarchy's mirrors; this port installs from Fedora plus two
  pinned COPRs, which have no channel dimension.

## Known issues

- **`omarchy-sleep-lock.service` exits 1** while still locking correctly. It restarts and
  the lock works; the exit code is not understood. Not chased.
- **`omarchy-hw-webcam` calls `v4l2-ctl` but nothing installs `v4l-utils`** — an upstream
  bug present on every distro. Webcam detection silently reports "no webcam". Left alone
  deliberately, so it stays diffable against upstream.
- **The screensaver spams `File not found` and respawns in a tight loop on a fresh
  install.** `omarchy-screensaver:26` runs `tte -i ~/.config/omarchy/branding/screensaver.txt`
  inside `while true`, and nothing on a fresh install creates that file — not in this fork
  and not in `upstream/quattro`. The only thing that writes it is
  `omarchy-upgrade-to-quattro:2041`, so an upgraded machine has it and never sees this.
  Style > Screensaver > Restore Default does not fix it either: it `cp`s without
  `mkdir -p`. **Upstream bug, left alone** so this stays diffable. Workaround:
  `mkdir -p ~/.config/omarchy/branding && cp /usr/share/omarchy/logo.txt ~/.config/omarchy/branding/screensaver.txt`

## How this differs from upstream

Upstream assumes an Arch ISO. That ISO does several things no script in the repository
does, and each was a real blocker here:

- **It pacstraps the package set.** `quattro` ships no package-installation script at all,
  so this port supplies `install/fedora/`.
- **Arch's `base` implies `tar` and `fontconfig`**, which appear in no manifest anywhere.
- **`/etc/skel` ships inside a package**, not from any script — without it `~/.config/hypr`
  never exists and the shell never starts.
- **The whole `omarchy-settings` payload** — systemd user units, the uwsm environment file,
  fontconfig, the terminal list — is installed by packaging and never reached the system.
- **SDDM's `state.conf`** is created by the ISO. Without it the greeter has no username
  and every login fails.
- **File modes** come from the PKGBUILD's `install -Dm755`, not from git.
- **Arch bundles what Fedora splits.** `tar` is in `base`; `script` is in `util-linux`;
  `JSON::PP` is in `perl`; `xkbcli` is in `libxkbcommon`. Upstream never installs any of
  them, so none appears in a manifest on any distro — and each one broke something here
  before it was found. `omarchy update` exited 127 for want of `script`; SUPER+K opened
  nothing for want of `JSON::PP`. **No drift guard can catch this class**, because the
  package is missing from upstream's manifest too.
- **Ordering:** Arch's ISO creates the user *after* installing packages; a Fedora kickstart
  creates it first, which made every fresh login report dozens of pending migrations.

Concretely, this fork adds `install.sh`, `install/fedora/`, `bin/omarchy-setup-packages`,
and the two drift guards; translates `omarchy-pkg-{add,present,missing}` from pacman to
dnf; and removes one line from `install/config/enable-services.sh` (a unit provided by a
package that has no Fedora equivalent, for a problem Fedora does not have).

Full list, with what would silently break each, in the port notes kept outside this
repository.

### The drift guards

Because most of this port lives in files upstream will never touch, a merge from upstream
succeeds cleanly while leaving the Fedora side stale. Two commands report that:

```bash
omarchy-pkg-drift        # upstream's package manifest vs the Fedora translation
omarchy-pkgbuild-drift   # upstream's PKGBUILD install map vs what gets deployed
```

Both **report only** — neither translates anything. Run them after every merge.

## Recovering if the desktop fails

SDDM is a systemd unit, so a failure falls back to a text console. Press **Ctrl+Alt+F2**
for a login. From there:

```bash
sudo systemctl stop sddm
sudo systemctl set-default multi-user.target   # back to a text-only boot
sudo reboot
```

That returns the machine to a working tty-launched system. Nothing in this port touches
the bootloader, the initramfs, or the filesystem, so it should not be able to make a
machine unbootable — but there are no snapshots, so **back up first**.

## Credit

All of the actual desktop is [Basecamp's Omarchy](https://github.com/basecamp/omarchy).
This fork only makes it install on Fedora.
