#!/usr/bin/env bash
# setup.sh — complete one-time developer setup for the AGSP modding project
#
# Idempotent: safe to run multiple times. Pauses on errors with recovery guidance.
# Run from the project root: bash scripts/setup.sh
#
# What this does:
#   1. Checks system prerequisites
#   2. Installs macOS host tools (via setup-local.sh)
#   3. Builds the dev container and runs tool checks
#   4. Builds the display container
#   5. Checks for required firmware files
#   6. Prints a summary of what's ready
# ─────────────────────────────────────────────────────────────────────────────
set -euo pipefail

GREEN='\033[0;32m'
YELLOW='\033[1;33m'
RED='\033[0;31m'
BOLD='\033[1m'
RESET='\033[0m'

SKIP_DISPLAY=${SKIP_DISPLAY:-0}   # set to 1 to skip the display container build
SKIP_FIRMWARE_CHECK=${SKIP_FIRMWARE_CHECK:-0}

ok()   { echo -e "${GREEN}  ✓${RESET}  $*"; }
warn() { echo -e "${YELLOW}  ⚠${RESET}  $*"; }
fail() { echo -e "${RED}  ✗${RESET}  $*"; }
info() { echo -e "${BOLD}==> $*${RESET}"; }

pause_on_error() {
    local step="$1"
    local hint="$2"
    fail "$step failed."
    echo ""
    echo -e "${YELLOW}Recovery:${RESET}"
    echo "  $hint"
    echo ""
    echo "Press Enter to retry, or Ctrl-C to exit and fix manually."
    read -r
}

STEPS_DONE=()
STEPS_SKIPPED=()
STEPS_WARNED=()

# ── 0. Working directory ──────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"
cd "$PROJECT_ROOT"

echo ""
echo -e "${BOLD}╔══════════════════════════════════════════════════════╗${RESET}"
echo -e "${BOLD}║   AGSP Development Environment Setup                ║${RESET}"
echo -e "${BOLD}╚══════════════════════════════════════════════════════╝${RESET}"
echo ""
echo "Project root: $PROJECT_ROOT"
echo ""

# ── 1. Prerequisites ──────────────────────────────────────────────────────────
info "Step 1/6: Checking prerequisites"

# macOS check
if [[ "$(uname -s)" != "Darwin" ]]; then
    fail "This script targets macOS. Linux users: run setup-local.sh manually or skip to make build."
    exit 1
fi
ok "macOS detected ($(uname -m))"

# Docker check
while ! docker info &>/dev/null 2>&1; do
    pause_on_error "Docker" \
        "Docker Desktop is not running. Open Docker Desktop from Applications, wait for it to start, then press Enter."
done
DOCKER_VERSION=$(docker --version | grep -o '[0-9]\+\.[0-9]\+\.[0-9]\+' | head -1)
ok "Docker Desktop running (v$DOCKER_VERSION)"

# Disk space check (need at least 15 GB free)
FREE_GB=$(df -g "$PROJECT_ROOT" | awk 'NR==2{print $4}')
if [[ "$FREE_GB" -lt 15 ]]; then
    warn "Only ${FREE_GB} GB free — containers need ~10 GB. Build may fail."
    STEPS_WARNED+=("disk space")
else
    ok "Disk space: ${FREE_GB} GB free"
fi

STEPS_DONE+=("prerequisites")

# ── 2. macOS host tools ───────────────────────────────────────────────────────
info "Step 2/6: Installing macOS host tools"

# Check if already set up
TOOLS_NEEDED=()
command -v rkdeveloptool &>/dev/null || TOOLS_NEEDED+=("rkdeveloptool")
command -v picocom       &>/dev/null || TOOLS_NEEDED+=("picocom")
command -v unrar         &>/dev/null || TOOLS_NEEDED+=("unrar")
[[ -d /Applications/Stella.app ]] || TOOLS_NEEDED+=("Stella")

if [[ ${#TOOLS_NEEDED[@]} -eq 0 ]]; then
    ok "Host tools already installed (rkdeveloptool, picocom, unrar, Stella)"
    STEPS_DONE+=("host tools")
else
    echo "  Missing: ${TOOLS_NEEDED[*]}"
    echo "  Running scripts/setup-local.sh..."
    echo ""
    while ! bash scripts/setup-local.sh; do
        pause_on_error "setup-local.sh" \
            "Check the error above. Common fixes:
            - 'sudo chown -R \$(whoami) /usr/local/libexec' if Homebrew permissions fail
            - Run 'brew doctor' to diagnose Homebrew issues
            - Ensure Xcode Command Line Tools: 'xcode-select --install'"
    done
    ok "Host tools installed"
    STEPS_DONE+=("host tools")
fi

# TigerVNC recommendation (best clipboard on macOS)
if ! command -v vncviewer &>/dev/null && [[ ! -d "/Applications/TigerVNC Viewer.app" ]]; then
    warn "TigerVNC Viewer not found. For best clipboard support in VNC: brew install --cask tiger-vnc"
    STEPS_WARNED+=("TigerVNC")
fi

# ── 3. Dev container ──────────────────────────────────────────────────────────
info "Step 3/6: Building dev container (agsp-dev)"

# Check if already built
if docker image inspect agsp-dev:latest &>/dev/null 2>&1; then
    ok "agsp-dev:latest already exists — skipping build (run 'make rebuild' to force)"
else
    echo "  Building agsp-dev (this takes ~10 min on first run)..."
    while ! docker build -t agsp-dev . 2>&1; do
        pause_on_error "docker build agsp-dev" \
            "Common fixes:
            - Increase Docker Desktop memory: Settings → Resources → Memory → 6+ GB
            - Check internet connection (downloads Ubuntu packages)
            - Run 'docker system prune' to clear space if disk is tight
            - Check /tmp/agsp-build.log for details"
    done
    ok "agsp-dev built"
fi

# Run tool checks
info "  Verifying dev container tools (make test)..."
if docker compose run --rm dev /workspace/scripts/docker-test.sh 2>&1; then
    ok "All container tools verified (25/25)"
    STEPS_DONE+=("dev container")
else
    warn "Some container tools failed — check output above"
    STEPS_WARNED+=("dev container tools")
fi

# ── 4. Display container ──────────────────────────────────────────────────────
if [[ "$SKIP_DISPLAY" == "1" ]]; then
    warn "Skipping display container (SKIP_DISPLAY=1)"
    STEPS_SKIPPED+=("display container")
else
    info "Step 4/6: Building display container (agsp-dev-display)"

    if docker image inspect agsp-dev-display:latest &>/dev/null 2>&1; then
        ok "agsp-dev-display:latest already exists — skipping build (run 'make rebuild-display' to force)"
    else
        echo "  Building agsp-dev-display (~15 min on first run)..."
        while ! docker build -t agsp-dev-display -f Dockerfile.display . 2>&1; do
            pause_on_error "docker build agsp-dev-display" \
                "Common fixes:
                - Ensure agsp-dev was built first (Step 3)
                - Check internet connection (downloads noVNC, libretro cores)
                - Increase Docker Desktop memory if build fails mid-way
                - Run 'make rebuild-display' to force a no-cache build if script changes are not picked up"
        done
        ok "agsp-dev-display built"
    fi
    STEPS_DONE+=("display container")
fi

# ── 5. Firmware check ─────────────────────────────────────────────────────────
if [[ "$SKIP_FIRMWARE_CHECK" == "1" ]]; then
    warn "Skipping firmware check (SKIP_FIRMWARE_CHECK=1)"
    STEPS_SKIPPED+=("firmware check")
else
    info "Step 5/6: Checking firmware files"

    FW_IMG="firmware/v1.30/Firmware.img"
    if [[ -f "$FW_IMG" ]]; then
        FW_SIZE=$(stat -f%z "$FW_IMG" 2>/dev/null || stat -c%s "$FW_IMG")
        if [[ "$FW_SIZE" -eq 225968128 ]]; then
            ok "Firmware.img present and correct size (216 MB)"
            STEPS_DONE+=("firmware")
        else
            warn "Firmware.img exists but unexpected size ($FW_SIZE bytes, expected 225968128)"
            STEPS_WARNED+=("firmware size")
        fi
    else
        warn "Firmware.img not found at $FW_IMG"
        echo ""
        echo "  Download from:"
        echo "    https://myarcade.com/pages/atari-gamestation-firmware-upgrade-to-v-1-3-only"
        echo "  After downloading the zip, extract and place:"
        echo "    Firmware.img   → firmware/v1.30/Firmware.img"
        echo "    Loader.bin     → firmware/v1.30/Loader.bin"
        echo "  See firmware/v1.30/README.md for details."
        echo ""
        STEPS_WARNED+=("firmware missing")
    fi
fi

# ── 6. Summary ────────────────────────────────────────────────────────────────
info "Step 6/6: Summary"
echo ""

if [[ ${#STEPS_DONE[@]} -gt 0 ]]; then
    echo -e "${GREEN}Completed:${RESET}"
    for s in "${STEPS_DONE[@]}"; do echo "  ✓  $s"; done
fi

if [[ ${#STEPS_WARNED[@]} -gt 0 ]]; then
    echo ""
    echo -e "${YELLOW}Warnings (non-fatal):${RESET}"
    for s in "${STEPS_WARNED[@]}"; do echo "  ⚠  $s"; done
fi

if [[ ${#STEPS_SKIPPED[@]} -gt 0 ]]; then
    echo ""
    echo -e "Skipped:"
    for s in "${STEPS_SKIPPED[@]}"; do echo "  –  $s"; done
fi

echo ""
echo -e "${BOLD}Next steps:${RESET}"
echo "  make shell          # enter dev container (cross-compile, build ROMs)"
echo "  make display        # start display container → http://localhost:6080/vnc.html"
echo "  make firmware-info  # read AGSP firmware partition table"
echo ""
echo "Full walkthrough: DEVELOPER.md"
