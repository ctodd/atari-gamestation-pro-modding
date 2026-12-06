#!/usr/bin/env bash
# dev-shell.sh — open a shell in the headless dev container
#
# Gives you: cross-compiler, dasm, batariBasic, 7800basic, cc65, Rust/Zig,
# rkdeveloptool, squashfs-tools, dtc, and all firmware analysis tools.
# No display — for building, compiling, and analysis only.
#
# The workspace is mounted read-write at /workspace.
# For a read-only analysis shell: bash scripts/dev-shell.sh --analyze
# For a safer shell (firmware/ read-only): bash scripts/dev-shell.sh --safe
#
# Usage:  bash scripts/dev-shell.sh [--safe | --analyze]
#    or:  make shell
set -euo pipefail
cd "$(dirname "$0")/.."

IMAGE=agsp-dev
MODE="${1:-}"

# Build the image if it does not exist
if ! docker image inspect "$IMAGE" &>/dev/null; then
    echo "Image $IMAGE not found — building now (~10 min)..."
    docker build -t "$IMAGE" .
fi

case "$MODE" in
    --safe)
        echo "Opening dev shell (firmware/ pcuae/ tools/ read-only)..."
        docker run --rm -it \
            -v "$(pwd)/src:/workspace/src" \
            -v "$(pwd)/firmware:/workspace/firmware:ro" \
            -v "$(pwd)/pcuae:/workspace/pcuae:ro" \
            -v "$(pwd)/tools:/workspace/tools:ro" \
            -v "$(pwd)/docs:/workspace/docs" \
            -v "$(pwd)/firmware/build:/workspace/firmware/build" \
            -w /workspace \
            "$IMAGE"
        ;;
    --analyze)
        echo "Opening dev shell (entire workspace read-only — inspection only)..."
        docker run --rm -it \
            -v "$(pwd):/workspace:ro" \
            -w /workspace \
            "$IMAGE"
        ;;
    *)
        echo "Opening dev shell (full read-write access)..."
        docker run --rm -it \
            -v "$(pwd):/workspace" \
            -w /workspace \
            "$IMAGE"
        ;;
esac
