#!/usr/bin/env bash
# setup-local.sh — macOS host setup for AGSP development (Apple Silicon).
#
# This machine is Apple Silicon (arm64). It has an Intel Homebrew installation
# at /usr/local (kept for compatibility). This script installs a native arm64
# Homebrew at /opt/homebrew and builds all tools as native arm64 binaries.
#
# These complement the Docker container:
#   - Docker handles cross-compilation and firmware analysis
#   - The macOS host handles USB flashing (rkdeveloptool), UART (picocom),
#     and running emulators natively
#
# Usage: bash scripts/setup-local.sh
set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RESET='\033[0m'

info()  { echo -e "${GREEN}==> $*${RESET}"; }
warn()  { echo -e "${YELLOW}==> WARN: $*${RESET}"; }

ARCH="$(uname -m)"
info "Architecture: $ARCH"

# ── Apple Silicon (arm64) Homebrew at /opt/homebrew ───────────────────────────
if [[ ! -x /opt/homebrew/bin/brew ]]; then
  info "Native arm64 Homebrew not found at /opt/homebrew — installing..."
  # The install script handles sudo itself; no wrapper needed.
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
else
  info "Native arm64 Homebrew already installed at /opt/homebrew."
fi

# Use arm64 Homebrew; fall back to Intel if something went wrong.
if [[ -x /opt/homebrew/bin/brew ]]; then
  BREW=/opt/homebrew/bin/brew
else
  warn "/opt/homebrew/bin/brew not found — falling back to Intel Homebrew at /usr/local/bin/brew."
  BREW=/usr/local/bin/brew
fi

# Prepend arm64 paths so native tools take precedence over Intel equivalents.
export PATH="/opt/homebrew/bin:/opt/homebrew/sbin:$PATH"

info "Updating Homebrew ($BREW)..."
"$BREW" update

# ── Core tools ────────────────────────────────────────────────────────────────
info "Installing core tools..."
"$BREW" install \
  picocom \
  libusb \
  pkg-config \
  autoconf \
  automake \
  cmake \
  p7zip \
  sqlite \
  python3 \
  git \
  wasmtime
# picocom  — UART access (115200 baud on the AGSP debug header)
# libusb   — required by rkdeveloptool (arm64 build below)
# wasmtime — runs the WASM builds of batariBasic and 7800basic inside Docker

# ── rkdeveloptool — native arm64 build ────────────────────────────────────────
# The previous x86_64 build (linked against Intel libusb at /usr/local) may still
# exist at /usr/local/bin/rkdeveloptool and continues to work under Rosetta.
# We now build a native arm64 binary against /opt/homebrew libusb and install it
# to /opt/homebrew/bin, so it is preferred via PATH.
#
# Usage:
#   rkdeveloptool ld                               # list connected devices
#   rkdeveloptool ppt                              # partition table
#   rkdeveloptool rl 0 <sectors> flash-backup.bin  # dump flash
#   rkdeveloptool wl 0 Firmware.img                # write firmware
# To enter MaskROM: hold the rear button while connecting USB-C.

if [[ -x /opt/homebrew/bin/rkdeveloptool ]]; then
  warn "Native arm64 rkdeveloptool already found at /opt/homebrew/bin — skipping build."
else
  info "Building native arm64 rkdeveloptool against /opt/homebrew libusb..."
  RK_TMP="$(mktemp -d)"
  trap 'rm -rf "$RK_TMP"' EXIT

  git clone --depth 1 \
    https://github.com/rockchip-linux/rkdeveloptool \
    "$RK_TMP/rkdeveloptool"
  cd "$RK_TMP/rkdeveloptool"

  PKG_CONFIG_PATH="/opt/homebrew/lib/pkgconfig" \
  LDFLAGS="-L/opt/homebrew/lib" \
  CPPFLAGS="-I/opt/homebrew/include" \
  autoreconf -fi

  PKG_CONFIG_PATH="/opt/homebrew/lib/pkgconfig" \
  LDFLAGS="-L/opt/homebrew/lib" \
  CPPFLAGS="-I/opt/homebrew/include" \
  ./configure --prefix=/opt/homebrew

  # Clang on macOS treats VLAs in C++ as errors; suppress the warning
  make -j"$(sysctl -n hw.ncpu)" \
    CXXFLAGS="-Wno-error=vla-cxx-extension -Wno-vla-cxx-extension"
  # /opt/homebrew/bin is user-writable; no sudo needed
  cp rkdeveloptool /opt/homebrew/bin/rkdeveloptool
  chmod 755 /opt/homebrew/bin/rkdeveloptool
  cd -
  info "Native arm64 rkdeveloptool installed to /opt/homebrew/bin/rkdeveloptool."
fi

# ── Stella 7.0 ────────────────────────────────────────────────────────────────
# Download DMG from GitHub and install to /Applications.
# Test a 2600 ROM: open -a Stella game.a26

STELLA_VERSION="7.0"
STELLA_DMG="Stella-${STELLA_VERSION}-macos.dmg"
STELLA_URL="https://github.com/stella-emu/stella/releases/download/${STELLA_VERSION}/${STELLA_DMG}"

if [[ -d /Applications/Stella.app ]]; then
  warn "Stella already installed at /Applications/Stella.app — skipping."
else
  info "Downloading Stella ${STELLA_VERSION}..."
  STELLA_TMP="$(mktemp -d)"
  curl -L --progress-bar -o "$STELLA_TMP/$STELLA_DMG" "$STELLA_URL"
  hdiutil attach "$STELLA_TMP/$STELLA_DMG" -mountpoint "$STELLA_TMP/mnt" -nobrowse -quiet
  cp -R "$STELLA_TMP/mnt/Stella.app" /Applications/
  hdiutil detach "$STELLA_TMP/mnt" -quiet
  rm -rf "$STELLA_TMP"
  info "Stella installed at /Applications/Stella.app"
fi

# ── RetroArch 1.22.2 ──────────────────────────────────────────────────────────
# Download universal DMG from the libretro buildbot.
# After install: Online Updater → Core Downloader → download the cores that
# match the AGSP:
#   Atari - 2600 (Stella 2014)       ← stella2014  (game_type 5)
#   Atari - 7800 (ProSystem)         ← prosystem   (game_type 6)
#   Atari - 5200 (Atari800)          ← atari800    (game_type 12)
#   Nintendo - NES / Famicom (FCEUmm)← fceumm      (game_type 1)
#   Sega - Mega Drive (Genesis Plus GX) ← genesisplusgx (game_type 2)

RETROARCH_VERSION="1.22.2"
RA_DMG="RetroArch.dmg"
RA_URL="https://buildbot.libretro.com/stable/${RETROARCH_VERSION}/apple/osx/${RA_DMG}"

if [[ -d /Applications/RetroArch.app ]]; then
  warn "RetroArch already installed at /Applications/RetroArch.app — skipping."
else
  info "Downloading RetroArch ${RETROARCH_VERSION}..."
  RA_TMP="$(mktemp -d)"
  curl -L --progress-bar -o "$RA_TMP/$RA_DMG" "$RA_URL"
  hdiutil attach "$RA_TMP/$RA_DMG" -mountpoint "$RA_TMP/mnt" -nobrowse -quiet
  cp -R "$RA_TMP/mnt/RetroArch.app" /Applications/
  hdiutil detach "$RA_TMP/mnt" -quiet
  rm -rf "$RA_TMP"
  info "RetroArch installed at /Applications/RetroArch.app"
fi

# ── Rust + ARMv7 cross-compilation target ─────────────────────────────────────
if ! command -v rustup &>/dev/null; then
  info "Installing Rust via rustup..."
  curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh -s -- -y
  # shellcheck disable=SC1090
  source "$HOME/.cargo/env"
fi
info "Adding ARMv7 Rust target (armv7-unknown-linux-gnueabihf)..."
rustup target add armv7-unknown-linux-gnueabihf

# ── VS Code + Atari Dev Studio ────────────────────────────────────────────────
# Atari Dev Studio bundles batari Basic, 7800basic, dasm, Stella, and A7800 — a
# GUI-based IDE for 2600/7800 development. Requires the VS Code 'code' CLI.
if command -v code &>/dev/null; then
  info "Installing Atari Dev Studio VS Code extension..."
  code --install-extension chunkypixel.atari-dev-studio
else
  warn "'code' CLI not found — skipping Atari Dev Studio installation."
  warn "To enable: VS Code → Command Palette → 'Shell Command: Install code in PATH'"
  warn "Then run:  code --install-extension chunkypixel.atari-dev-studio"
fi

# ── Summary ───────────────────────────────────────────────────────────────────
echo ""
info "Local setup complete."
echo ""
echo "Installed tools:"
printf "  %-20s %s\n" "Homebrew (arm64)"  "$("$BREW" --version | head -1)"
if command -v rkdeveloptool &>/dev/null; then
  printf "  %-20s %s\n" "rkdeveloptool" "$(rkdeveloptool 2>&1 | head -1 || true)"
fi
if command -v picocom &>/dev/null; then
  printf "  %-20s %s\n" "picocom" "$(picocom --version 2>&1 | head -1)"
fi
if command -v rustc &>/dev/null; then
  printf "  %-20s %s\n" "Rust" "$(rustc --version)"
fi
if command -v wasmtime &>/dev/null; then
  printf "  %-20s %s\n" "wasmtime" "$(wasmtime --version)"
fi
[[ -d /Applications/Stella.app ]]    && printf "  %-20s %s\n" "Stella"    "/Applications/Stella.app"
[[ -d /Applications/RetroArch.app ]] && printf "  %-20s %s\n" "RetroArch" "/Applications/RetroArch.app"
echo ""
echo "Quick reference:"
echo "  UART:          picocom -b 115200 /dev/tty.usbserial-XXXX"
echo "  Flash device:  rkdeveloptool wl 0 firmware/v1.30/Firmware.img"
echo "  Custom fw:     make firmware-build-custom && make firmware-flash-custom"
echo "  Test 2600 ROM: open -a Stella <rom.a26>"
echo "  Dev shell:     make shell"
echo "  Display (VNC): make display"
echo ""
warn "Intel Homebrew at /usr/local is preserved. Tools installed there (including the"
warn "x86_64 rkdeveloptool) remain available. Native arm64 tools are now preferred via /opt/homebrew."
