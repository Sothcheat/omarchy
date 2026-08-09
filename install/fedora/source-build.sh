#!/bin/bash

# Build the three packages that have neither a Fedora package nor an upstream
# Linux binary. Upstreams taken from the PKGBUILDs in omacom-io/omarchy-pkgs.

set -euo pipefail

ASDCONTROL_VERSION="0.6.0"
TZUPDATE_VERSION="3.1.0"
OMACALC_VERSION="0.2.2"

BIN_DIR="/usr/local/bin"
STAMP_DIR="/usr/local/share/omarchy-vendor"

command -v tar >/dev/null || dnf -y install tar >/dev/null

install -d "$BIN_DIR" "$STAMP_DIR"

built() {
  [[ -x $BIN_DIR/$1 && -f $STAMP_DIR/$1.version && $(<"$STAMP_DIR/$1.version") == "$2" ]]
}

stamp() {
  printf '%s' "$2" >"$STAMP_DIR/$1.version"
}

echo "Building from source..."

# --- asdcontrol: single-file C, plain make ---------------------------------
if built asdcontrol "$ASDCONTROL_VERSION"; then
  echo "  asdcontrol $ASDCONTROL_VERSION already built"
else
  dnf -y install gcc make >/dev/null
  tmp="$(mktemp -d)"
  curl -fsSL --retry 3 \
    "https://github.com/omakasui/asdcontrol/archive/refs/tags/v${ASDCONTROL_VERSION}.tar.gz" \
    -o "$tmp/src.tar.gz"
  tar -xzf "$tmp/src.tar.gz" -C "$tmp"
  src="$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -1)"
  make -C "$src" >/dev/null
  install -m 0755 "$src/asdcontrol" "$BIN_DIR/asdcontrol"
  rm -rf "$tmp"
  stamp asdcontrol "$ASDCONTROL_VERSION"
  echo "  asdcontrol $ASDCONTROL_VERSION built"
fi

# --- tzupdate: Rust, cargo -------------------------------------------------
if built tzupdate "$TZUPDATE_VERSION"; then
  echo "  tzupdate $TZUPDATE_VERSION already built"
else
  dnf -y install cargo rust >/dev/null
  tmp="$(mktemp -d)"
  curl -fsSL --retry 3 \
    "https://github.com/cdown/tzupdate/archive/refs/tags/${TZUPDATE_VERSION}.tar.gz" \
    -o "$tmp/src.tar.gz"
  tar -xzf "$tmp/src.tar.gz" -C "$tmp"
  src="$(find "$tmp" -mindepth 1 -maxdepth 1 -type d | head -1)"
  (cd "$src" && cargo build --release --quiet)
  install -m 0755 "$src/target/release/tzupdate" "$BIN_DIR/tzupdate"
  rm -rf "$tmp"
  stamp tzupdate "$TZUPDATE_VERSION"
  echo "  tzupdate $TZUPDATE_VERSION built"
fi

# --- omacalc: C++ / Qt Quick, CMake ----------------------------------------
if built omacalc "$OMACALC_VERSION"; then
  echo "  omacalc $OMACALC_VERSION already built"
else
  # omacalc is qmake-based (omacalc.pro), not CMake, and ships its own build
  # script. qmake6 comes from qt6-qtbase-devel.
  dnf -y install gcc-c++ make qt6-qtbase-devel qt6-qtdeclarative-devel >/dev/null
  tmp="$(mktemp -d)"
  curl -fsSL --retry 3 \
    "https://github.com/omacom-io/omacalc/archive/refs/tags/v${OMACALC_VERSION}.tar.gz" \
    -o "$tmp/src.tar.gz"
  tar -xzf "$tmp/src.tar.gz" -C "$tmp"
  src="$(find "$tmp" -mindepth 1 -maxdepth 1 -type d -name 'omacalc-*' | head -1)"
  [[ -n $src ]] || {
    echo "Error: omacalc source directory not found after extraction" >&2
    exit 1
  }
  sh "$src/bin/build" >/dev/null
  built_bin="$src/build/omacalc"
  [[ -x $built_bin ]] || {
    echo "Error: omacalc built but no binary at $built_bin" >&2
    exit 1
  }
  install -m 0755 "$built_bin" "$BIN_DIR/omacalc"
  rm -rf "$tmp"
  stamp omacalc "$OMACALC_VERSION"
  echo "  omacalc $OMACALC_VERSION built"
fi

echo "Source builds complete."
