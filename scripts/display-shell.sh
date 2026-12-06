#!/usr/bin/env bash
# display-shell.sh — open a second terminal inside the running display container
#
# The container must be running (start it with scripts/display-start.sh first).
# This shell has DISPLAY=:99 and SDL_AUDIODRIVER=dummy already set, so you can
# launch GUI apps (Stella, RetroArch, agsp-launch) and they appear in the VNC window.
#
# Usage:  bash scripts/display-shell.sh
#    or:  make display-shell
set -euo pipefail

if ! docker ps -q --filter name=agsp-display | grep -q .; then
    echo "Display container is not running."
    echo "Start it first: bash scripts/display-start.sh"
    exit 1
fi

echo "Opening shell in running display container..."
echo "(GUI apps launched here appear in the VNC window)"
echo ""
docker exec -it agsp-display bash
