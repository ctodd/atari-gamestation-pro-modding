#!/usr/bin/env bash
# display-stop.sh — stop and remove the display container
#
# Usage:  bash scripts/display-stop.sh
#    or:  make display-stop
set -euo pipefail

if docker ps -q --filter name=agsp-display | grep -q .; then
    docker rm -f agsp-display >/dev/null
    echo "Display container stopped."
else
    echo "Display container is not running."
fi
