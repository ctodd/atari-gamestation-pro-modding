#!/usr/bin/env bash
# display-start.sh — start the display container
#
# - Builds the image if it does not exist yet
# - Stops any already-running display container first
# - Starts a fresh container
# - Waits for the services to come up and prints the VNC connection info
#
# Usage:  bash scripts/display-start.sh
#    or:  make display-start
set -euo pipefail
cd "$(dirname "$0")/.."

IMAGE=agsp-dev-display

# ── Build if the image does not exist ─────────────────────────────────────────
if ! docker image inspect "$IMAGE" &>/dev/null; then
    echo "Image $IMAGE not found — building now (this takes ~15 min on first run)..."
    echo "To force a clean rebuild later, run: scripts/display-rebuild.sh"
    echo ""
    docker build -t "$IMAGE" -f Dockerfile.display .
fi

# ── Stop any existing container ───────────────────────────────────────────────
if docker ps -q --filter name=agsp-display | grep -q .; then
    echo "Stopping existing display container..."
    docker rm -f agsp-display >/dev/null
fi

# ── Start fresh ───────────────────────────────────────────────────────────────
docker run -d -it \
    --name agsp-display \
    -p 5900:5900 \
    -p 6080:6080 \
    -v "$(pwd):/workspace" \
    -v "$(pwd)/cores:/workspace/cores" \
    -w /workspace \
    "$IMAGE"

# ── Wait for services to initialise ──────────────────────────────────────────
echo "Waiting for display services..."
for i in $(seq 1 20); do
    if docker logs agsp-display 2>&1 | grep -q "password:"; then
        break
    fi
    sleep 0.5
done

# ── Extract and display the VNC password ──────────────────────────────────────
VNC_PASSWORD=$(docker logs agsp-display 2>&1 | grep -o 'password: [A-Za-z0-9]*' | awk '{print $2}' | head -1)

echo ""
echo "┌─────────────────────────────────────────────────────────────┐"
echo "│  Display container running                                  │"
echo "├─────────────────────────────────────────────────────────────┤"
echo "│  Browser (no password):  http://localhost:6080/vnc.html     │"
if [ -n "$VNC_PASSWORD" ]; then
echo "│  TigerVNC / Screen Share: localhost:5900                    │"
echo "│  Password: $VNC_PASSWORD$(printf '%*s' $((45 - ${#VNC_PASSWORD})) '')│"
fi
echo "├─────────────────────────────────────────────────────────────┤"
echo "│  Right-click the desktop for the app menu.                  │"
echo "│  To stop:    scripts/display-stop.sh                        │"
echo "│  New shell:  scripts/display-shell.sh                       │"
echo "└─────────────────────────────────────────────────────────────┘"
