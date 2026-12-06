#!/usr/bin/env bash
# agsp-launch — simple game selector for the AGSP display container
#
# Mimics the AGSP's game-selection experience: pick a ROM file, launch it
# in the correct RetroArch core (matching the actual device cores).
#
# Requires: DISPLAY=:99, zenity (for the file picker), RetroArch + cores
# Install: copy this file to /usr/local/bin/agsp-launch (done by Dockerfile.display)
#
# Usage:
#   agsp-launch                 interactive picker from workspace Games dir
#   agsp-launch /path/to/game   launch a specific ROM

set -euo pipefail

GAMES_DIR="${AGSP_GAMES_DIR:-/workspace/firmware/v1.30/data/Games}"
CORE_DIR_SYSTEM="/usr/lib/aarch64-linux-gnu/libretro"
CORE_DIR_WORKSPACE="/workspace/cores"

# game_type → core mapping from start_local_sd.sh (confirmed from rootfs analysis)
declare -A CORE_MAP=(
    [".a26"]="stella2014_libretro.so"
    [".a52"]="a5200_libretro.so"
    [".a78"]="prosystem_libretro.so"
    [".nes"]="fceumm_libretro.so"
    [".fds"]="fceumm_libretro.so"
    [".smc"]="snes9x_libretro.so"
    [".sfc"]="snes9x_libretro.so"
    [".md"]="genesis_plus_gx_libretro.so"
    [".gen"]="genesis_plus_gx_libretro.so"
    [".sms"]="genesis_plus_gx_libretro.so"
    [".gg"]="genesis_plus_gx_libretro.so"
    [".bin"]="genesis_plus_gx_libretro.so"
    [".gb"]="mgba_libretro.so"
    [".gbc"]="mgba_libretro.so"
    [".gba"]="mgba_libretro.so"
    [".pce"]="mednafen_pce_fast_libretro.so"
    [".jag"]="virtualjaguar_libretro.so"
    [".j64"]="virtualjaguar_libretro.so"
)

find_core() {
    local core="$1"
    if   [ -f "$CORE_DIR_WORKSPACE/$core" ]; then echo "$CORE_DIR_WORKSPACE/$core"
    elif [ -f "$CORE_DIR_SYSTEM/$core" ];    then echo "$CORE_DIR_SYSTEM/$core"
    else echo ""; fi
}

launch() {
    local rom="$1"
    local ext="${rom##*.}"
    ext=".${ext,,}"
    local core_so="${CORE_MAP[$ext]:-}"

    if [ -z "$core_so" ]; then
        zenity --error --title="AGSP Launcher" \
            --text="No core mapped for extension: $ext\nAdd a mapping in agsp-launch.sh" 2>/dev/null \
            || echo "No core for $ext" >&2
        exit 1
    fi

    local core_path
    core_path=$(find_core "$core_so")
    if [ -z "$core_path" ]; then
        zenity --error --title="AGSP Launcher" \
            --text="Core not found: $core_so\nInstall it to $CORE_DIR_WORKSPACE/ or via RetroArch Online Updater" 2>/dev/null \
            || echo "Core not found: $core_so" >&2
        exit 1
    fi

    echo "Launching: $rom"
    echo "     Core: $core_path"
    exec retroarch --libretro "$core_path" "$rom"
}

# If a ROM was given as argument, launch it directly
if [ $# -ge 1 ]; then
    launch "$1"
fi

# Interactive file picker
if ! command -v zenity &>/dev/null; then
    echo "zenity not found — install it or pass a ROM path directly" >&2
    echo "Usage: agsp-launch /path/to/game.a26" >&2
    exit 1
fi

# Build filter list from supported extensions
FILTER=""
for ext in "${!CORE_MAP[@]}"; do
    FILTER+="*${ext} "
done

START_DIR="$GAMES_DIR"
[ -d "$START_DIR" ] || START_DIR="/workspace"

ROM=$(zenity --file-selection \
    --title="AGSP Game Launcher" \
    --filename="$START_DIR/" \
    --file-filter="Atari / Retro ROMs | $FILTER" \
    --file-filter="All files | *" \
    2>/dev/null) || exit 0  # user cancelled

launch "$ROM"
