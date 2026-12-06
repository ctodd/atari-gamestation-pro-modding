# Custom firmware: clean-room SD card hook for the Atari Gamestation Pro

This directory implements the SD card boot hook for the AGSP.

**Credit:** Brad_from_the_80s (AtariAge) demonstrated this approach in 2024 with his 1.30c firmware: mounting `/data` from an exFAT SD card and running a `startup.sh` hook at every boot. His work showed what was possible. This implementation is written independently from the documentation and community analysis in `docs/` — no code was copied from Brad's binary.
Brad_from_the_80s' 1.30c firmware, built entirely from documentation and
reverse-engineering of the official 1.30 firmware. No binary from Brad's
release is used or referenced.

---

## Why do this instead of flashing 1.30c?

1. **Control.** Every line is in source control and auditable.
2. **Legality.** Brad's image redistributes My Arcade's proprietary frontend
   and licensed game data. This avoids that entirely.
3. **Reproducibility.** `make firmware-build-custom` produces the same image
   every time from the official 1.30 inputs.
4. **Extension.** Additional hooks, cores, and patches can be added without
   waiting for a community release.

If you just want to add games quickly, Brad's 1.30c is the lower-effort path.
See `docs/modding-guide.md` for instructions.

---

## How it works

The official 1.30 firmware uses BusyBox init. The init system reads
`/etc/inittab`, runs `sysinit` entries in order, then starts `/usr/bin/game`
(the AGSP frontend). Our hook sits between those two steps:

```
BusyBox init
  └── /etc/init.d/rcS          (sysinit — filesystem mounts, standard setup)
  └── /etc/init.d/sdcard_hook.sh   ← injected: our mount_sd_hook.sh
  └── /usr/bin/game            (the AGSP frontend, reads /data/games.db)
```

On every boot `sdcard_hook.sh`:
1. Detects the SD card block device.
2. Mounts it (exFAT first, FAT32 fallback) to `/sdcard`.
3. Checks for `/sdcard/agsp/mount_sd.ini`. If absent → stock boot, nothing changes.
4. If present and first boot → copies `/data` from internal flash to `/sdcard/data`.
5. Bind-mounts `/sdcard/data` over `/data`.
6. Runs `/sdcard/agsp/startup.sh` (the user-editable hook on the card).

After step 5, everything the frontend writes to `/data` goes to the SD card.
Removing the card restores stock behaviour on the next boot.

---

## File structure

```
firmware/custom/
├── README.md                        ← this file
│
├── scripts/                         ← goes into the rootfs at /data/ and /etc/init.d/
│   ├── mount_sd_hook.sh             → /etc/init.d/sdcard_hook.sh   (init injection point)
│   ├── startup.sh                   → /data/startup.sh             (system-side boot hook)
│   ├── gen_games_ini.sh             → /data/gen_games_ini.sh       (db → ini)
│   └── import_games_ini.sh         → /data/import_games_ini.sh    (ini → db)
│
├── patches/
│   └── README.md                   ← injection point docs + squashfs rebuild steps
│
└── sdcard/                          ← this directory is copied to the SD card root
    └── agsp/
        ├── mount_sd.ini             ← activation trigger (presence = hook enabled)
        └── startup.sh               ← user-editable template (copy this to your card)
```

---

## Workflow

### Prerequisites

- Official `firmware/v1.30/Firmware.img` present (see main README for how to obtain it).
- Dev container built: `make build`.
- `rkdeveloptool` installed on your Mac host for flashing: run `scripts/setup-local.sh`.
- UART access is strongly recommended. See `docs/modding-guide.md → Hardware mods`.

### 1. Extract and inspect the rootfs

```sh
make firmware-extract-rootfs
# Produces: firmware/v1.30/squashfs-root/
```

Then find the init injection point (see `firmware/custom/patches/README.md`):

```sh
cat firmware/v1.30/squashfs-root/etc/inittab
cat firmware/v1.30/squashfs-root/etc/init.d/rcS
grep -r 'usr/bin/game' firmware/v1.30/squashfs-root/etc/
```

Also resolve the SQLite schema so the placeholder scripts work:

```sh
sqlite3 firmware/v1.30/squashfs-root/data/games.db .schema
# or:
sqlite3 firmware/v1.30/data/database.sqlite3 .schema
```

Update `GAME_TABLE` and the column names in `scripts/gen_games_ini.sh` and
`scripts/import_games_ini.sh` based on what you find.

### 2. Build the custom firmware image

```sh
make firmware-build-custom
# (Makefile target to be added — see note below)
```

This target will:
1. Copy the scripts into `firmware/v1.30/squashfs-root/`.
2. Apply the `inittab` patch.
3. Rebuild the squashfs with the same compression and block size as the original.
4. Produce `firmware/v1.30/rootfs-custom.img`.

The Makefile target is not yet written. Manual steps are in
`firmware/custom/patches/README.md`.

### 3. Flash the modified rootfs

```sh
# Enter MaskROM: hold the rear button while connecting USB-C to your Mac.
rkdeveloptool ld                              # confirm device is found
rkdeveloptool ppt                             # check partition table
rkdeveloptool wl 11264 firmware/v1.30/rootfs-custom.img
```

Only the rootfs partition (LBA 11264) is written. The loader, U-Boot, and
boot partitions are untouched.

### 4. Prepare the SD card

Format the card as exFAT. Copy `firmware/custom/sdcard/` to the card root:

```sh
# macOS:
cp -r firmware/custom/sdcard/agsp /Volumes/YOUR_CARD/agsp
chmod +x /Volumes/YOUR_CARD/agsp/startup.sh
```

The card must contain:
```
/agsp/
  mount_sd.ini    ← activates the hook
  startup.sh      ← user hook (chmod +x)
```

### 5. First boot

Insert the card and power on. The first boot takes ~40 s while `/data` is
copied to the card. Subsequent boots are fast (just a bind-mount).

Watch progress over UART (115 200 baud) or check `/sdcard/agsp/startup.log`
after the boot completes.

---

## SD card customisation

Once the firmware is flashed and the first-boot copy is done, **all further
customisation is done on the SD card only** — no reflashing needed.

### Adding games to the native menu

1. Copy ROMs and art to `/sdcard/data/Games/Your_System/`.
2. Add sections to `/sdcard/data/games.ini`:

```ini
[Adventure]
display_name=Adventure
suffix=.a26
class_type=1
game_type=5
timer=/data/Games/Atari_Games/Atari 2600/Adventure.a26
about=Guide your hero through dungeons to recover the enchanted chalice.
controls=Joystick
players=1
save=0
vertical=0
```

3. Set `update_db=1` on the first line of `games.ini` to trigger a database
   re-import on the next boot.

### Adding a custom game_type

Edit `/sdcard/agsp/startup.sh` (the template in `firmware/custom/sdcard/agsp/startup.sh`
has commented examples) or maintain a patched `/sdcard/agsp/start_local_sd_custom.sh`.

```sh
# Example in start_local_sd.sh
case "$GAME_TYPE" in
    42)  export LD_LIBRARY_PATH=/sdcard/lib:$LD_LIBRARY_PATH
         exec /sdcard/games/mygame/mygame "$ROM_PATH"
         ;;
    43)  exec /usr/bin/retroarch -L /sdcard/cores/hatari_libretro.so "$ROM_PATH"
         ;;
    *)   # existing routing …
esac
```

### Reverting to stock

Remove or rename `/sdcard/agsp/mount_sd.ini`. The hook will mount the card
but do nothing, and the AGSP boots from internal flash as normal.

---

## Schema placeholders

`gen_games_ini.sh` and `import_games_ini.sh` both contain `# TODO` markers
where the real SQLite table name and column names must be filled in. Until
those are updated the scripts exit with a "table not found" error (safe — no
data is modified). See `firmware/custom/patches/README.md` for the resolution
steps.

---

## Clean-room basis

This implementation is derived entirely from:
- `docs/firmware-findings.md` — partition layout, filesystem analysis, database schema
- `docs/modding-guide.md` — boot sequence, games.ini format, start_local_sd.sh routing
- Publicly documented BusyBox ash, SQLite 3, and Linux mount semantics

No code, binary, or file from Brad_from_the_80s' 1.30c release is used here.
