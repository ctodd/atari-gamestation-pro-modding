#!/usr/bin/env bash
# docker-test.sh — verify every tool in the dev container
# Run via: make test
set -euo pipefail

GREEN='\033[0;32m'
RED='\033[0;31m'
RESET='\033[0m'

pass() { echo -e "  ${GREEN}✓${RESET}  $1"; }
fail() { echo -e "  ${RED}✗${RESET}  $1"; exit 1; }

check() {
  local label="$1"; shift
  if "$@" &>/dev/null; then
    pass "$label"
  else
    fail "$label  ($*)"
  fi
}

# Like check(), but the command is allowed to exit non-zero (many tools do when
# called with no arguments). We only care that the output contains a pattern.
check_output() {
  local label="$1"
  local pattern="$2"
  shift 2
  if { "$@" 2>&1 || true; } | grep -qi "$pattern"; then
    pass "$label"
  else
    fail "$label  (pattern '$pattern' not found in output of: $*)"
  fi
}

echo "── Cross-compilers ──────────────────────────────────────────────────────"
check "arm-linux-gnueabihf-gcc"     arm-linux-gnueabihf-gcc --version
check "arm-linux-gnueabihf-g++"     arm-linux-gnueabihf-g++ --version
check "arm-linux-gnueabihf-objdump" arm-linux-gnueabihf-objdump --version

echo "── Retro game tools ─────────────────────────────────────────────────────"
check_output "dasm"               "DASM"    dasm
check        "wasmtime"                     wasmtime --version
test -f /opt/batariBasic/2600basic.wasm \
  && pass "batari Basic (WASM)"   || fail "batari Basic WASM not found at /opt/batariBasic/2600basic.wasm"
test -f /opt/7800basic/7800basic.wasm \
  && pass "7800basic (WASM)"      || fail "7800basic WASM not found at /opt/7800basic/7800basic.wasm"
check_output "cc65 (6502)"        "cc65"    cc65 --version
test -f /usr/local/include/libretro.h \
  && pass "libretro.h header"     || fail "libretro.h missing"

echo "── Firmware analysis tools ──────────────────────────────────────────────"
check        "rkdeveloptool"      rkdeveloptool --version
check_output "unsquashfs"         "squashfs" unsquashfs -version
check_output "gdisk"              "gdisk"    gdisk --version
check        "dtc"                dtc --version
check_output "abootimg"           "abootimg" abootimg
check_output "7-Zip (p7zip)"      "7-Zip"    7z i
check_output "fdtdump"            "fdtdump"  fdtdump --version

echo "── Python / analysis ────────────────────────────────────────────────────"
check "python3"      python3 --version
check "pyserial"     python3 -c "import serial"
check "construct"    python3 -c "import construct"
check "sqlite3 CLI"  sqlite3 --version

echo "── Rust / Zig ───────────────────────────────────────────────────────────"
check "rustc"           rustc --version
check "cargo"           cargo --version
check "cargo-zigbuild"  cargo-zigbuild --help
check "zig"             zig version
rustup target list --installed | grep -q armv7-unknown-linux-gnueabihf \
  && pass "armv7-unknown-linux-gnueabihf Rust target" \
  || fail "armv7 Rust target not installed"

echo ""
echo -e "${GREEN}All checks passed.${RESET}"
