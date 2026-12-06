#!/bin/sh
# ─────────────────────────────────────────────────────────────────────────────
# mount_sd_hook.sh — SD card boot hook for the Atari Gamestation Pro
#
# This script is injected into the rootfs init system (see
# firmware/custom/patches/README.md for the exact injection point). It runs
# as root, before /usr/bin/game, on every boot.
#
# Behaviour:
#   1. Detect the SD card block device (/dev/mmcblk?p1 / /dev/mmcblk?1)
#   2. Try to mount it exFAT-first, then FAT32, to /sdcard
#   3. If /sdcard/agsp/mount_sd.ini is NOT present → do nothing (stock boot)
#   4. If present and /data has never been copied → first-boot copy, then
#      bind-mount /sdcard/data over /data (~40 s the first time)
#   5. If present and already initialised → just bind-mount /sdcard/data
#   6. Run /sdcard/agsp/startup.sh (the user-editable hook)
#
# BusyBox ash compatible: no bash-isms, no [[ ]], no arrays, POSIX test only.
#
# Target: ARMv7 / Linux 4.4.194 / BusyBox ash
# ─────────────────────────────────────────────────────────────────────────────

SDCARD_MOUNT="/sdcard"
SDCARD_DATA="/sdcard/data"
SDCARD_AGSP="/sdcard/agsp"
TRIGGER_FILE="$SDCARD_AGSP/mount_sd.ini"
MARKER_FILE="$SDCARD_AGSP/.data_synced"
INTERNAL_DATA="/data"
STARTUP_SCRIPT="$SDCARD_AGSP/startup.sh"
HOOK_LOG="$SDCARD_AGSP/mount_sd_hook.log"

# ── Helpers ───────────────────────────────────────────────────────────────────

log() {
    # Write to both the log file (once it is reachable) and the kernel log.
    printf '%s mount_sd_hook: %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$HOOK_LOG" 2>/dev/null
    printf 'mount_sd_hook: %s\n' "$*" > /dev/kmsg 2>/dev/null
    true
}

die() {
    log "FATAL: $*"
    exit 1
}

# ── 1. Ensure /sdcard mount point exists ──────────────────────────────────────

if [ ! -d "$SDCARD_MOUNT" ]; then
    mkdir -p "$SDCARD_MOUNT" || die "cannot create $SDCARD_MOUNT"
fi

# ── 2. Find the SD card block device ─────────────────────────────────────────
# The internal NAND is usually mmcblk0; the SD card is mmcblk1 (or mmcblk0 on
# some board variants). We probe all mmcblk?p1 and bare mmcblk?1 nodes to stay
# robust. /dev/mmcblk?p1 is the standard partitioned form; some cards formatted
# without a partition table present as /dev/mmcblk?1 (alias of the whole device).
# We skip the device that holds the running rootfs (mounted as squashfs).

find_sd_device() {
    # Collect candidate mmcblk devices (sorted so mmcblk0 < mmcblk1).
    for blkdev in /dev/mmcblk0 /dev/mmcblk1 /dev/mmcblk2; do
        [ -b "$blkdev" ] || continue

        # Try partitioned form first (mmcblk?p1), then whole-device.
        for candidate in "${blkdev}p1" "${blkdev}1" "$blkdev"; do
            [ -b "$candidate" ] || continue

            # Skip if this device backs the squashfs rootfs.
            if grep -q "$blkdev" /proc/mounts 2>/dev/null; then
                # Only skip if it is mounted as squashfs (the root device).
                if grep "$blkdev" /proc/mounts | grep -q squashfs; then
                    continue
                fi
            fi

            printf '%s' "$candidate"
            return 0
        done
    done
    return 1
}

SD_DEV=$(find_sd_device)
if [ -z "$SD_DEV" ]; then
    log "no SD card block device found — stock boot"
    exit 0
fi
log "SD device candidate: $SD_DEV"

# ── 3. Mount the SD card (exFAT first, FAT32 fallback) ───────────────────────
# Official 1.30c requires exFAT; we also try vfat so the hook works during
# development with a plain FAT32 card.

mount_sd() {
    local dev="$1"

    # Already mounted? Nothing to do.
    if grep -q "^$dev " /proc/mounts 2>/dev/null; then
        log "$dev already mounted"
        return 0
    fi

    # exFAT — preferred (required by the official 1.30c).
    if mount -t exfat "$dev" "$SDCARD_MOUNT" 2>/dev/null; then
        log "mounted $dev as exFAT on $SDCARD_MOUNT"
        return 0
    fi

    # vfat fallback (FAT32 — useful for dev/test).
    if mount -t vfat -o utf8 "$dev" "$SDCARD_MOUNT" 2>/dev/null; then
        log "mounted $dev as vfat on $SDCARD_MOUNT"
        return 0
    fi

    return 1
}

if ! mount_sd "$SD_DEV"; then
    log "cannot mount $SD_DEV (tried exFAT, vfat) — stock boot"
    exit 0
fi

# ── 4. Check for the activation trigger ──────────────────────────────────────

if [ ! -f "$TRIGGER_FILE" ]; then
    log "$TRIGGER_FILE not found — stock boot (card mounted but hook inactive)"
    umount "$SDCARD_MOUNT" 2>/dev/null
    exit 0
fi
log "trigger file found: $TRIGGER_FILE"

# ── 5. First-boot: copy /data from internal flash to SD card ──────────────────
# Detection: the marker file $MARKER_FILE is written after a successful copy.
# If /sdcard/data does not exist OR the marker is absent, do the copy.

if [ ! -f "$MARKER_FILE" ]; then
    log "first boot detected — copying $INTERNAL_DATA to $SDCARD_DATA (~40 s)"

    # Create destination directory.
    mkdir -p "$SDCARD_DATA" || die "cannot create $SDCARD_DATA"

    # Prefer rsync (atomic, restartable) but fall back to cp -a.
    if command -v rsync > /dev/null 2>&1; then
        if ! rsync -a --no-owner --no-group "$INTERNAL_DATA/" "$SDCARD_DATA/"; then
            die "rsync of $INTERNAL_DATA to $SDCARD_DATA failed"
        fi
    else
        if ! cp -a "$INTERNAL_DATA/." "$SDCARD_DATA/"; then
            die "cp -a of $INTERNAL_DATA to $SDCARD_DATA failed"
        fi
    fi

    log "copy complete"

    # Write the marker so we never copy again on this card.
    printf 'copied %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" > "$MARKER_FILE"
fi

# ── 6. Bind-mount /sdcard/data over /data ────────────────────────────────────
# Every boot (first or subsequent) we redirect /data reads to the SD card.

if ! grep -q "^$SDCARD_DATA $INTERNAL_DATA " /proc/mounts 2>/dev/null; then
    if ! mount --bind "$SDCARD_DATA" "$INTERNAL_DATA"; then
        die "bind-mount of $SDCARD_DATA over $INTERNAL_DATA failed"
    fi
    log "bind-mounted $SDCARD_DATA over $INTERNAL_DATA"
else
    log "$INTERNAL_DATA already bind-mounted from SD"
fi

# ── 7. Run the user hook ──────────────────────────────────────────────────────

if [ -f "$STARTUP_SCRIPT" ]; then
    if [ -x "$STARTUP_SCRIPT" ]; then
        log "running $STARTUP_SCRIPT"
        # Run in the same process so the hook can set env vars if needed.
        # It is sourced, not exec'd, so a failure does not abort the boot.
        . "$STARTUP_SCRIPT" || log "WARNING: $STARTUP_SCRIPT exited with error $?"
    else
        log "WARNING: $STARTUP_SCRIPT exists but is not executable — skipping"
    fi
else
    log "no $STARTUP_SCRIPT — skipping user hook"
fi

log "done"
exit 0
