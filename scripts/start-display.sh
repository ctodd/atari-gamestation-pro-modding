#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────────────────────
# start-display.sh — Virtual framebuffer + noVNC entrypoint
#
# Starts Xvfb, Openbox, x11vnc, and websockify, then drops to an interactive
# bash shell. GUI applications (Stella, RetroArch, etc.) launched from that
# shell appear in the VNC session.
#
# ARMv7 note: this container runs native arm64 Linux. The kernel's AArch32
# compat layer means cross-compiled ARMv7 AGSP binaries run directly here —
# no QEMU. Build with the cross-compiler, run immediately in this container.
#
# Access:
#   Browser (noVNC) : http://localhost:6080/vnc.html
#   VNC client      : localhost:5900  (no password)
# ─────────────────────────────────────────────────────────────────────────────
set -uo pipefail

DISPLAY_NUM=":99"
SCREEN_RES="1280x720x24"
VNC_PORT=5900
NOVNC_PORT=6080
# Use the GitHub-sourced noVNC if available (better clipboard support), else fall back to apt version
NOVNC_WEB="${NOVNC_DIR:-/usr/share/novnc}"

# XDG dirs — RetroArch and other tools need these; without them you get
# "XDG_RUNTIME_DIR not set" errors and xdg-screensaver failures.
export XDG_RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp/runtime-$(id -u)}"
export XDG_CONFIG_HOME="${XDG_CONFIG_HOME:-/root/.config}"
export XDG_DATA_HOME="${XDG_DATA_HOME:-/root/.local/share}"
mkdir -p "$XDG_RUNTIME_DIR" && chmod 0700 "$XDG_RUNTIME_DIR"
mkdir -p "$XDG_CONFIG_HOME" "$XDG_DATA_HOME"

# RetroArch core directory — cores/ in the workspace persists across container
# restarts. Download or copy .so files there; RetroArch will find them.
WORKSPACE_CORES="/workspace/cores"
mkdir -p "$WORKSPACE_CORES"
# Write a minimal retroarch.cfg that extends the system config with our extras
RA_CFG="$XDG_CONFIG_HOME/retroarch/retroarch.cfg"
mkdir -p "$(dirname "$RA_CFG")"
if [ ! -f "$RA_CFG" ]; then
    cat > "$RA_CFG" <<EOF
# AGSP display container RetroArch config
# System cores: /usr/lib/aarch64-linux-gnu/libretro/
# Workspace cores (persisted on host): /workspace/cores/
libretro_directory = "/workspace/cores:/usr/lib/aarch64-linux-gnu/libretro/"
content_directory = "/workspace/firmware/v1.30/data/Games"
savefile_directory = "/tmp/retroarch-saves"
savestate_directory = "/tmp/retroarch-saves"
screenshot_directory = "/workspace/cores/screenshots"
video_driver = "sdl2"
audio_driver = "alsa"
menu_driver = "rgui"
EOF
    mkdir -p /tmp/retroarch-saves "$WORKSPACE_CORES/screenshots"
fi

# ── Cleanup ───────────────────────────────────────────────────────────────────
cleanup() {
    echo ""
    echo "[display] Shutting down display services..."
    pkill -f "websockify" 2>/dev/null || true
    pkill x11vnc       2>/dev/null || true
    pkill openbox      2>/dev/null || true
    pkill Xvfb         2>/dev/null || true
    echo "[display] Done."
}
trap cleanup EXIT INT TERM

# ── 1. Xvfb ──────────────────────────────────────────────────────────────────
echo "[display] Starting Xvfb ${DISPLAY_NUM} at ${SCREEN_RES}..."
Xvfb "${DISPLAY_NUM}" -screen 0 "${SCREEN_RES}" -ac +extension GLX +render -noreset &
XVFB_PID=$!

export DISPLAY="${DISPLAY_NUM}"

# Wait until Xvfb is ready to accept connections
for i in $(seq 1 20); do
    if xdpyinfo -display "${DISPLAY_NUM}" >/dev/null 2>&1; then
        break
    fi
    sleep 0.2
done

# ── 2. Openbox window manager ─────────────────────────────────────────────────
echo "[display] Starting Openbox..."
openbox &
OPENBOX_PID=$!
sleep 0.5

# Set a visible desktop background colour. Without this, openbox renders a
# plain black root window and the VNC client looks like it's not working.
xsetroot -solid '#0d1b2a'

# ── 3. Auto-launch xterm so the display shows something immediately ────────────
# Users connecting via noVNC see this terminal right away.
# Right-click the desktop to open more windows (Openbox menu).
xterm \
    -title "AGSP Dev — $(hostname)" \
    -geometry 190x50+0+0 \
    -fa 'Monospace' -fs 10 \
    -bg '#0d1b2a' -fg '#00d4aa' \
    -e bash &
sleep 0.3

# ── 3. x11vnc (VNC server) ────────────────────────────────────────────────────
echo "[display] Starting x11vnc on port ${VNC_PORT}..."
# VNC password for macOS Screen Sharing compatibility.
# macOS Screen Sharing always prompts for a password even on -nopw servers;
# it then rejects the connection or spins on empty/wrong passwords.
# We set a simple fixed password so macOS Screen Sharing and other VNC clients
# that require auth all work. For no-password access use noVNC in a browser.
VNC_PASSWORD="${VNC_PASSWORD:-agsp}"
x11vnc_PASSFILE="$XDG_RUNTIME_DIR/x11vnc.passwd"
x11vnc -storepasswd "$VNC_PASSWORD" "$x11vnc_PASSFILE" 2>/dev/null
x11vnc \
    -display "${DISPLAY_NUM}" \
    -rfbauth "$x11vnc_PASSFILE" \
    -listen 0.0.0.0 \
    -rfbport "${VNC_PORT}" \
    -forever \
    -shared \
    -quiet \
    -xkb \
    -bg        # clipboard sync is on by default; use -noclipboard to disable

# Give x11vnc a moment to bind its port
sleep 0.5

# ── 4. websockify / noVNC ─────────────────────────────────────────────────────
echo "[display] Starting noVNC on port ${NOVNC_PORT}..."
websockify \
    --web "${NOVNC_WEB}" \
    "0.0.0.0:${NOVNC_PORT}" \
    "localhost:${VNC_PORT}" \
    >/tmp/websockify.log 2>&1 &
WEBSOCKIFY_PID=$!

sleep 0.5

# ── Connection info ───────────────────────────────────────────────────────────
echo ""
echo "┌─────────────────────────────────────────────────────────────┐"
echo "│            AGSP Display Container Ready                     │"
echo "├─────────────────────────────────────────────────────────────┤"
echo "│  Browser (noVNC) : http://localhost:${NOVNC_PORT}/vnc.html          │"
echo "│  VNC / macOS     : localhost:${VNC_PORT}  password: ${VNC_PASSWORD}         │"
echo "│    macOS:  Finder → Go → Connect to Server → vnc://localhost│"
echo "│    or open Screen Sharing and enter localhost:${VNC_PORT}           │"
echo "├─────────────────────────────────────────────────────────────┤"
echo "│  An xterm is open — DISPLAY=:99 is already set.             │"
echo "│                                                             │"
echo "│  Run games:                                                 │"
echo "│    stella                              2600 file browser    │"
echo "│    retroarch                           libretro game picker  │"
echo "│    agsp-launch                         AGSP-style launcher  │"
echo "│                                                             │"
echo "│  Add custom cores:                                          │"
echo "│    cp mycore_libretro.so /workspace/cores/arm64/            │"
echo "│    (also persists on host at ./cores/arm64/)                │"
echo "│                                                             │"
echo "│  ARMv7 binaries from cross-compilation run directly here.   │"
echo "└─────────────────────────────────────────────────────────────┘"
echo ""

# ── Interactive shell ─────────────────────────────────────────────────────────
# exec replaces this process with bash (bash becomes the container's main
# process). Background display services keep running. On `docker stop`,
# SIGTERM reaches bash → bash exits → the EXIT trap above fires cleanup.
exec /bin/bash
