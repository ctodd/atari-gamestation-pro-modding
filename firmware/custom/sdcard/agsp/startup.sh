#!/bin/sh
# ─────────────────────────────────────────────────────────────────────────────
# startup.sh — user-editable SD card hook (TEMPLATE)
#
# This file lives on the SD card at /sdcard/agsp/startup.sh and is called by
# mount_sd_hook.sh on every boot. Edit this file to customise the AGSP without
# reflashing firmware.
#
# This template:
#   1. Sources the system startup.sh from /data/startup.sh (handles games.ini
#      regeneration, database re-import, and dump_retro extraction).
#   2. Demonstrates how to load extra libretro cores from the SD card.
#   3. Demonstrates how to route a custom game_type to your own binary via
#      start_local_sd.sh injection.
#
# BusyBox ash compatible: no bash-isms, no [[ ]], no arrays, POSIX test only.
# ─────────────────────────────────────────────────────────────────────────────

SDCARD="/sdcard"
SDCARD_AGSP="$SDCARD/agsp"
STARTUP_LOG="$SDCARD_AGSP/startup.log"
DATA_DIR="/data"

log() {
    printf '%s sdcard_startup: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" \
        >> "$STARTUP_LOG" 2>/dev/null
    true
}

log "--- sdcard startup.sh begin ---"

# ── 1. Run the system-side startup.sh ────────────────────────────────────────
# This handles games.ini regeneration, database re-import, and dump_retro.
# Keep this call; remove only if you are replacing all of its functionality.

if [ -f "$DATA_DIR/startup.sh" ]; then
    log "sourcing system startup.sh"
    . "$DATA_DIR/startup.sh"
else
    log "WARNING: $DATA_DIR/startup.sh not found — system hook skipped"
fi

# ── 2. Load extra libretro cores from the SD card ────────────────────────────
# Put ARMv7 hard-float libretro core .so files in /sdcard/cores/ and they will
# be available to RetroArch via start_local_sd.sh.
#
# Proven working (community-confirmed on the AGSP):
#   - atari800_libretro.so  → Atari 800/XE (game_type 12 uses this already)
#   - hatari_libretro.so    → Atari ST
#   - bluemsx_libretro.so   → ColecoVision, MSX
#   - freeintv_libretro.so  → Intellivision
#   - o2em_libretro.so      → Odyssey 2 / Videopac
#   - mednafen_pce_libretro.so → PC Engine (game_type 16 uses this already)
#   - pcsx_rearmed_libretro.so → PlayStation 1 (needs BIOS in /sdcard/system/)
#
# Source: GB_Baker's RetroArch 1.18 thread on AtariAge.
#
# Cores must be built for armv7hf (hard-float, same ABI as the firmware).
# Cross-compile in the dev container:
#   make cross-c SRC=cores/my_core.c OUT=cores/my_libretro.so
# Or fetch prebuilt cores from the RetroArch nightly builds for armv7hf.

EXTRA_CORES_DIR="$SDCARD/cores"
RETROARCH_CORES_DIR="/usr/lib/libretro"   # TODO: verify path after rootfs analysis

if [ -d "$EXTRA_CORES_DIR" ]; then
    _n=$(find "$EXTRA_CORES_DIR" -name '*_libretro.so' 2>/dev/null | wc -l)
    if [ "$_n" -gt 0 ]; then
        log "extra cores found in $EXTRA_CORES_DIR ($_n files)"
        # RetroArch reads cores from RETROARCH_CORES_DIR (read-only squashfs).
        # We cannot copy there, but start_local_sd.sh can reference the SD path
        # directly. See section 3 below.
        # If overlayfs is available, cores can be bind-mounted into the core dir.
        # Uncomment and test if /proc/filesystems contains "overlay":
        #   mount -t overlay overlay \
        #     -o lowerdir=$RETROARCH_CORES_DIR,upperdir=$EXTRA_CORES_DIR,\
        #        workdir=$SDCARD/cores_work \
        #     $RETROARCH_CORES_DIR
    fi
fi

# ── 3. Patch start_local_sd.sh to add custom game_type routes ────────────────
# start_local_sd.sh lives in /data/ and routes game_type numbers to libretro
# cores or native binaries. It is now on the SD card (after first-boot copy),
# so we can rewrite it here.
#
# The safest approach is to maintain your own patched copy on the SD card at
# /sdcard/agsp/start_local_sd_custom.sh and copy it over /data/start_local_sd.sh
# every boot. That way git on your PC is the source of truth.
#
# Example: uncomment the block below to deploy a custom routing script.

# CUSTOM_LAUNCH="$SDCARD_AGSP/start_local_sd_custom.sh"
# if [ -f "$CUSTOM_LAUNCH" ]; then
#     cp "$CUSTOM_LAUNCH" "$DATA_DIR/start_local_sd.sh"
#     chmod +x "$DATA_DIR/start_local_sd.sh"
#     log "deployed custom start_local_sd.sh"
# fi

# ── 4. Example: route game_type 42 to a custom native binary ─────────────────
# This shows how to add a new system to the AGSP by editing start_local_sd.sh
# in-place. The example adds game_type 42 → a hypothetical native SDL2 game.
#
# To use:
#   a) Build your binary for armv7hf:
#        make cross-c SRC=src/mygame/main.c OUT=mygame.elf
#      or for Rust:
#        make cross-rust
#   b) Copy the binary to /sdcard/games/mygame/mygame
#   c) Add a games.ini entry (and set update_db=1):
#        [MyGame]
#        display_name=My Game
#        class_type=1
#        game_type=42
#        timer=/sdcard/games/mygame/level1.dat
#        about=A custom game for the AGSP.
#        controls=Joystick
#        players=1
#        save=0
#        vertical=0
#   d) Put box art at:
#        /data/Games/Atari_Games/Atari 2600/MyGame.png       (box cover, 290×170)
#        /data/Games/Atari_Games/Atari 2600/MyGame.jpg       (screenshot)
#        /data/Games/Atari_Games/Atari 2600/MyGame_title.png (title screen)
#
# The patch below only runs if game_type 42 is not already present, so it is
# safe to leave enabled — it is idempotent.
#
# Uncomment to activate:

# LAUNCH_SCRIPT="$DATA_DIR/start_local_sd.sh"
# if [ -f "$LAUNCH_SCRIPT" ] && ! grep -q 'game_type.*42\|^[[:space:]]*42)' "$LAUNCH_SCRIPT" 2>/dev/null; then
#     log "patching start_local_sd.sh: adding game_type 42"
#     # Insert before the closing *) default case.
#     _tmp="${LAUNCH_SCRIPT}.tmp"
#     awk '
#         /^\s*\*\)/ && !patched {
#             print "    42)"
#             print "        export LD_LIBRARY_PATH=/sdcard/lib:$LD_LIBRARY_PATH"
#             print "        exec /sdcard/games/mygame/mygame \"$ROM_PATH\""
#             print "        ;;"
#             patched=1
#         }
#         { print }
#     ' "$LAUNCH_SCRIPT" > "$_tmp" && mv "$_tmp" "$LAUNCH_SCRIPT"
#     unset _tmp
# fi

# ── 5. Example: route game_type 43 to an extra libretro core on the SD card ──
# RetroArch can be invoked directly with a core path that lives on the SD card,
# bypassing the need to place cores in the read-only /usr/lib/libretro/.
#
# Useful for newer cores (e.g. Hatari for Atari ST, pcsx_rearmed for PS1).
#
# Uncomment and adapt:

# LAUNCH_SCRIPT="$DATA_DIR/start_local_sd.sh"
# RETROARCH_BIN="/usr/bin/retroarch"   # TODO: verify after rootfs analysis
# if [ -f "$LAUNCH_SCRIPT" ] && ! grep -q '^[[:space:]]*43)' "$LAUNCH_SCRIPT" 2>/dev/null; then
#     log "patching start_local_sd.sh: adding game_type 43 (hatari/Atari ST)"
#     _tmp="${LAUNCH_SCRIPT}.tmp"
#     awk -v ra="$RETROARCH_BIN" '
#         /^\s*\*\)/ && !patched {
#             print "    43)"
#             print "        exec " ra " -L /sdcard/cores/hatari_libretro.so \"$ROM_PATH\""
#             print "        ;;"
#             patched=1
#         }
#         { print }
#     ' "$LAUNCH_SCRIPT" > "$_tmp" && mv "$_tmp" "$LAUNCH_SCRIPT"
#     unset _tmp
# fi

# ── 6. Developer helpers ──────────────────────────────────────────────────────
# Uncomment these blocks during active development.

# Copy a fresh build from USB stick to the SD card every boot.
# Plug a USB stick with your build output into one of the front USB-C ports.
# (The mount path /media/usb may differ — check dmesg output via UART.)
#
# USB_MOUNT="/media/usb"
# BUILD_SRC="$USB_MOUNT/mygame"
# BUILD_DST="$SDCARD/games/mygame"
# if [ -d "$USB_MOUNT" ] && [ -d "$BUILD_SRC" ]; then
#     log "deploying new build from USB stick"
#     mkdir -p "$BUILD_DST"
#     cp -a "$BUILD_SRC/." "$BUILD_DST/"
#     sync
#     log "build deployed to $BUILD_DST"
# fi

# Dump kernel log to SD card (read it on your PC instead of using UART).
#
# dmesg > "$SDCARD_AGSP/dmesg.log" 2>/dev/null && \
#     log "dmesg written to $SDCARD_AGSP/dmesg.log"

log "--- sdcard startup.sh done ---"
exit 0
