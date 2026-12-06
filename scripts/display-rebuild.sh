#!/usr/bin/env bash
# display-rebuild.sh — full no-cache rebuild of the display image, then start
#
# Use this after changes to:
#   - Dockerfile.display
#   - scripts/start-display.sh
#   - scripts/agsp-launch.sh
#   - Any other file copied into the image
#
# A regular 'make display-start' reuses the cached image and will NOT pick up
# script changes. This script forces a clean rebuild every time.
#
# Usage:  bash scripts/display-rebuild.sh
#    or:  make display-rebuild
set -euo pipefail
cd "$(dirname "$0")/.."

echo "Rebuilding display container from scratch..."
echo "(This takes ~15 min — go get a coffee)"
echo ""

docker build --no-cache -t agsp-dev-display -f Dockerfile.display .

echo ""
echo "Rebuild complete. Starting container..."
bash "$(dirname "$0")/display-start.sh"
