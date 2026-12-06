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
NOVNC_WEB="/usr/share/novnc"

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
x11vnc \
    -display "${DISPLAY_NUM}" \
    -nopw \
    -listen 0.0.0.0 \
    -rfbport "${VNC_PORT}" \
    -forever \
    -shared \
    -quiet \
    -bg        # daemonises; PID tracked via pkill on exit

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
echo "│  VNC client      : localhost:${VNC_PORT}  (no password)          │"
echo "├─────────────────────────────────────────────────────────────┤"
echo "│  DISPLAY=${DISPLAY_NUM} is set — GUI apps open in the VNC window   │"
echo "│  Examples:                                                  │"
echo "│    stella /workspace/firmware/v1.30/data/Games/.../*.a26    │"
echo "│    retroarch                                                │"
echo "│    ./my-armv7-binary   (runs natively — no QEMU needed)     │"
echo "│                                                             │"
echo "│  ARMv7 binaries from cross-compilation run directly here.  │"
echo "│  The arm64 kernel supports AArch32 compat mode natively.   │"
echo "└─────────────────────────────────────────────────────────────┘"
echo ""

# ── Interactive shell ─────────────────────────────────────────────────────────
# exec replaces this process with bash (bash becomes the container's main
# process). Background display services keep running. On `docker stop`,
# SIGTERM reaches bash → bash exits → the EXIT trap above fires cleanup.
exec /bin/bash
