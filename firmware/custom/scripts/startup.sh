#!/bin/sh
# ─────────────────────────────────────────────────────────────────────────────
# startup.sh — system-side boot hook (lives in rootfs at /data/startup.sh)
#
# This is the SYSTEM version of the startup script, baked into the custom
# firmware image. It is called by mount_sd_hook.sh after /data has been
# bind-mounted from the SD card.
#
# The USER-EDITABLE version lives on the SD card at /sdcard/agsp/startup.sh
# and is what mount_sd_hook.sh actually invokes. That version sources this
# script (via /data/startup.sh) and then adds site-specific overrides.
# See: firmware/custom/sdcard/agsp/startup.sh
#
# Actions performed on every boot (in order):
#   1. Source /data/runme.sh if it exists (legacy compat with 1.30 SD folders)
#   2. Regenerate /data/games.ini from /data/games.db if games.ini is missing
#   3. If the first line of games.ini contains update_db=1, re-import games.ini
#      into games.db, then clear the flag
#   4. If /sdcard/agsp/dump_retro is present, extract the RetroArch binary and
#      cores to /sdcard/retroarch/
#
# BusyBox ash compatible: no bash-isms, no [[ ]], no arrays, POSIX test only.
#
# Target: ARMv7 / Linux 4.4.194 / BusyBox ash
# ─────────────────────────────────────────────────────────────────────────────

SDCARD_AGSP="/sdcard/agsp"
DATA_DIR="/data"
GAMES_DB="$DATA_DIR/games.db"
GAMES_INI="$DATA_DIR/games.ini"
RUNME="$DATA_DIR/runme.sh"
DUMP_RETRO_FLAG="$SDCARD_AGSP/dump_retro"
RETROARCH_DEST="/sdcard/retroarch"
STARTUP_LOG="$SDCARD_AGSP/startup.log"

GEN_INI_SCRIPT="$DATA_DIR/gen_games_ini.sh"
IMPORT_INI_SCRIPT="$DATA_DIR/import_games_ini.sh"

# ── Helpers ───────────────────────────────────────────────────────────────────

log() {
    printf '%s startup: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$STARTUP_LOG" 2>/dev/null
    true
}

log "--- boot start ---"

# ── 1. Legacy runme.sh ────────────────────────────────────────────────────────
# Official 1.30 looks for /data/runme.sh on the SD card. Source it here so
# existing setups that only have a runme.sh continue to work without changes.

if [ -f "$RUNME" ]; then
    log "sourcing legacy $RUNME"
    . "$RUNME" || log "WARNING: $RUNME exited with error $?"
fi

# ── 2. Regenerate games.ini if missing ───────────────────────────────────────
# The frontend reads games.db; games.ini is the human-editable source of truth.
# If the ini file is absent (new card, or manually deleted to force a rebuild),
# regenerate it from the database.

if [ ! -f "$GAMES_INI" ]; then
    log "$GAMES_INI missing — regenerating from $GAMES_DB"
    if [ -f "$GAMES_DB" ]; then
        if [ -f "$GEN_INI_SCRIPT" ] && [ -x "$GEN_INI_SCRIPT" ]; then
            "$GEN_INI_SCRIPT" || log "WARNING: gen_games_ini.sh failed (exit $?)"
        else
            log "WARNING: $GEN_INI_SCRIPT not found or not executable — skipping ini generation"
        fi
    else
        log "WARNING: $GAMES_DB not found — cannot generate games.ini"
    fi
fi

# ── 3. Re-import games.ini → games.db when update_db=1 ───────────────────────
# The user (or a tool like GSP Games Manager) sets update_db=1 on the first
# line of games.ini to signal that the ini has been edited and the database
# needs to be rebuilt from it. After import the flag is cleared so it only
# runs once.

UPDATE_DB=0
if [ -f "$GAMES_INI" ]; then
    # Read only the preamble (lines before the first section header) to find
    # the update_db key. We stop at the first '[' to avoid false matches inside
    # game sections.
    while IFS= read -r _line; do
        case "$_line" in
            update_db=1)
                UPDATE_DB=1
                break
                ;;
            '['*)
                # Reached the first section header — flag is not set.
                break
                ;;
        esac
    done < "$GAMES_INI"
fi

if [ "$UPDATE_DB" = "1" ]; then
    log "update_db=1 found — re-importing $GAMES_INI into $GAMES_DB"
    if [ -f "$IMPORT_INI_SCRIPT" ] && [ -x "$IMPORT_INI_SCRIPT" ]; then
        "$IMPORT_INI_SCRIPT" || log "WARNING: import_games_ini.sh failed (exit $?)"
    else
        log "WARNING: $IMPORT_INI_SCRIPT not found or not executable — skipping import"
    fi

    # Clear the flag in-place: replace the first occurrence of update_db=1
    # with update_db=0 at the top of the file.
    # Use sed with a temp file — BusyBox sed does not have -i on all builds.
    if [ -f "$GAMES_INI" ]; then
        _tmpini="${GAMES_INI}.tmp"
        sed 's/^update_db=1$/update_db=0/' "$GAMES_INI" > "$_tmpini" \
            && mv "$_tmpini" "$GAMES_INI" \
            || log "WARNING: could not clear update_db flag in games.ini"
        unset _tmpini
        log "update_db flag cleared"
    fi
fi
unset UPDATE_DB _line

# ── 4. dump_retro — extract RetroArch binary and cores to SD ─────────────────
# If the file /sdcard/agsp/dump_retro exists, copy the RetroArch executable,
# libretro cores, and config to /sdcard/retroarch/ so they can be inspected or
# replaced. Useful for adding updated cores without reflashing.
#
# After extraction the flag file is removed so this only runs once per card.

if [ -f "$DUMP_RETRO_FLAG" ]; then
    log "dump_retro flag found — extracting RetroArch to $RETROARCH_DEST"
    mkdir -p "$RETROARCH_DEST/cores" "$RETROARCH_DEST/bin" "$RETROARCH_DEST/lib"

    # Locate the RetroArch binary. Try common paths used by vendor builds.
    _retro_bin=""
    for _candidate in \
        /usr/bin/retroarch \
        /usr/local/bin/retroarch \
        /usr/bin/retroarch_rk \
        /usr/lib/retroarch/retroarch
    do
        if [ -f "$_candidate" ]; then
            _retro_bin="$_candidate"
            break
        fi
    done

    if [ -n "$_retro_bin" ]; then
        cp "$_retro_bin" "$RETROARCH_DEST/bin/retroarch" \
            && log "copied RetroArch binary: $_retro_bin" \
            || log "WARNING: could not copy RetroArch binary"
    else
        log "WARNING: RetroArch binary not found in known locations"
    fi

    # Copy libretro cores (*.so).
    _cores_found=0
    for _core_dir in \
        /usr/lib/libretro \
        /usr/local/lib/libretro \
        /usr/share/retroarch/cores \
        /data/cores
    do
        if [ -d "$_core_dir" ]; then
            _n=$(find "$_core_dir" -name '*_libretro.so' 2>/dev/null | wc -l)
            if [ "$_n" -gt 0 ]; then
                cp "$_core_dir"/*_libretro.so "$RETROARCH_DEST/cores/" 2>/dev/null
                log "copied $_n cores from $_core_dir"
                _cores_found=$((_cores_found + _n))
            fi
        fi
    done
    [ "$_cores_found" -eq 0 ] && log "WARNING: no libretro cores found"

    # Copy RetroArch config and assets if reachable.
    for _cfg in \
        /etc/retroarch.cfg \
        /usr/share/retroarch/retroarch.cfg
    do
        if [ -f "$_cfg" ]; then
            cp "$_cfg" "$RETROARCH_DEST/" \
                && log "copied config: $_cfg"
        fi
    done

    # Remove the flag so this never runs again on this card.
    rm -f "$DUMP_RETRO_FLAG"
    log "dump_retro flag removed"

    unset _retro_bin _candidate _cores_found _core_dir _n _cfg
fi

log "--- boot done ---"
exit 0
