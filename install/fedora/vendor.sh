#!/bin/bash

# Fetch upstream release artifacts for packages Omarchy builds itself on Arch
# (pkgs.omarchy.org, from PKGBUILDs in omacom-io/omarchy-pkgs) and that Fedora
# does not carry. Versions are pinned; see manifest-fedora.md for provenance.

set -euo pipefail

HERDR_VERSION="0.8.0"
CLIAMP_VERSION="1.62.0"
AETHER_VERSION="4.28.1"
LOCALSEND_VERSION="1.17.0"
OBSIDIAN_VERSION="1.13.4"
TRY_VERSION="1.8.1"
UFW_DOCKER_VERSION="251123"

BIN_DIR="/usr/local/bin"
OPT_DIR="/opt"
FONT_DIR="/usr/share/fonts/ia-writer"

# A minimal Fedora install (@core) ships neither tar nor fontconfig, and this
# step needs both. packages.sh installs fontconfig, but tar is not in Omarchy's
# package set at all -- Arch's base group provides it implicitly.
for tool in tar:tar fc-cache:fontconfig; do
  command -v "${tool%%:*}" >/dev/null || dnf -y install "${tool##*:}" >/dev/null
done

install -d "$BIN_DIR" "$OPT_DIR"

fetch() {
  curl -fsSL --retry 3 --retry-delay 2 "$1" -o "$2"
}

# Install a single executable from a URL, unless it is already at the pinned version.
install_binary() {
  local name="$1" url="$2" version="$3" stamp="/usr/local/share/omarchy-vendor/$1.version"

  install -d "$(dirname "$stamp")"
  if [[ -x $BIN_DIR/$name && -f $stamp && $(<"$stamp") == "$version" ]]; then
    echo "  $name $version already installed"
    return 0
  fi

  local tmp
  tmp="$(mktemp)"
  fetch "$url" "$tmp" || {
    echo "Error: failed to download $name from $url" >&2
    rm -f "$tmp"
    exit 1
  }
  install -m 0755 "$tmp" "$BIN_DIR/$name"
  rm -f "$tmp"
  printf '%s' "$version" >"$stamp"
  echo "  $name $version installed"
}

# Extract a tarball into /opt and symlink one binary out of it.
install_tarball_app() {
  local name="$1" url="$2" version="$3" binary_path="$4"
  local stamp="/usr/local/share/omarchy-vendor/$name.version"

  install -d "$(dirname "$stamp")"
  if [[ -f $stamp && $(<"$stamp") == "$version" && -e $OPT_DIR/$name ]]; then
    echo "  $name $version already installed"
    return 0
  fi

  local tmp
  tmp="$(mktemp -d)"
  install -d "$tmp/x"
  fetch "$url" "$tmp/archive.tar.gz" || {
    echo "Error: failed to download $name from $url" >&2
    rm -rf "$tmp"
    exit 1
  }
  tar -xzf "$tmp/archive.tar.gz" -C "$tmp/x"

  # Archives differ: some wrap everything in a single top-level directory,
  # others unpack their contents flat. Only unwrap when there is exactly one
  # top-level entry and it is a directory.
  local root entries
  mapfile -t entries < <(find "$tmp/x" -mindepth 1 -maxdepth 1)
  if ((${#entries[@]} == 1)) && [[ -d ${entries[0]} ]]; then
    root="${entries[0]}"
  else
    root="$tmp/x"
  fi

  # Locate the binary by name anywhere in the tree rather than assuming a path.
  local found
  found="$(find "$root" -type f -name "$binary_path" | head -1)"
  [[ -n $found ]] || {
    echo "Error: $name binary '$binary_path' not found in archive" >&2
    rm -rf "$tmp"
    exit 1
  }

  rm -rf "${OPT_DIR:?}/$name"
  mv "$root" "$OPT_DIR/$name"
  rm -rf "$tmp"

  local relative="${found#"$root"/}"
  chmod +x "$OPT_DIR/$name/$relative"
  ln -sfn "$OPT_DIR/$name/$relative" "$BIN_DIR/$name"

  printf '%s' "$version" >"$stamp"
  echo "  $name $version installed"
}

echo "Vendoring upstream release artifacts..."

install_binary herdr \
  "https://github.com/herdrdev/herdr/releases/download/v${HERDR_VERSION}/herdr-linux-x86_64" \
  "$HERDR_VERSION"

install_binary cliamp \
  "https://github.com/bjarneo/cliamp/releases/download/v${CLIAMP_VERSION}/cliamp-linux-amd64" \
  "$CLIAMP_VERSION"

install_binary aether \
  "https://github.com/bjarneo/aether/releases/download/v${AETHER_VERSION}/aether-linux-amd64" \
  "$AETHER_VERSION"

# tobi-try ships as a single Ruby script; upstream installs it as `try`.
install_binary try \
  "https://raw.githubusercontent.com/tobi/try/v${TRY_VERSION}/try.rb" \
  "$TRY_VERSION"

install_binary ufw-docker \
  "https://raw.githubusercontent.com/chaifeng/ufw-docker/${UFW_DOCKER_VERSION}/ufw-docker" \
  "$UFW_DOCKER_VERSION"

install_tarball_app localsend \
  "https://github.com/localsend/localsend/releases/download/v${LOCALSEND_VERSION}/LocalSend-${LOCALSEND_VERSION}-linux-x86-64.tar.gz" \
  "$LOCALSEND_VERSION" "localsend_app"

install_tarball_app obsidian \
  "https://github.com/obsidianmd/obsidian-releases/releases/download/v${OBSIDIAN_VERSION}/obsidian-${OBSIDIAN_VERSION}.tar.gz" \
  "$OBSIDIAN_VERSION" "obsidian"

# ttf-ia-writer: a subset of the iA Writer fonts, fetched as individual files.
if [[ ! -d $FONT_DIR ]] || [[ -z $(find "$FONT_DIR" -name '*.ttf' -print -quit 2>/dev/null) ]]; then
  install -d "$FONT_DIR"
  ia_base="https://raw.githubusercontent.com/iaolo/iA-Fonts/master/iA%20Writer%20Mono/Static"
  for face in Bold BoldItalic Italic Regular; do
    fetch "${ia_base}/iAWriterMonoS-${face}.ttf" "$FONT_DIR/iAWriterMonoS-${face}.ttf" || {
      echo "Error: failed to download iA Writer font face $face" >&2
      exit 1
    }
  done
  fc-cache -f "$FONT_DIR" >/dev/null
  echo "  ttf-ia-writer installed"
else
  echo "  ttf-ia-writer already installed"
fi

# omarchy-nvim: Arch prebuilds a LazyVim config with plugins cached. Vendoring the
# upstream starter gets the config; the plugin cache is not reproduced here.
NVIM_SKEL="/usr/share/omarchy/default/nvim"
if [[ ! -d $NVIM_SKEL ]]; then
  install -d "$NVIM_SKEL"
  tmp="$(mktemp -d)"
  fetch "https://github.com/LazyVim/starter/archive/refs/heads/main.tar.gz" "$tmp/starter.tar.gz" || {
    echo "Error: failed to download LazyVim starter" >&2
    rm -rf "$tmp"
    exit 1
  }
  tar -xzf "$tmp/starter.tar.gz" -C "$tmp"
  cp -r "$tmp"/starter-main/. "$NVIM_SKEL/"
  rm -rf "$tmp"
  echo "  omarchy-nvim (LazyVim starter) installed"
else
  echo "  omarchy-nvim already installed"
fi

echo "Vendored artifacts complete."
