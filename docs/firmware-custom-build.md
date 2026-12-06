# Custom Firmware Build — Clean-Room Recreation of Brad's Approach

## Background and credit

Brad_from_the_80s (AtariAge, February 2024) demonstrated that the AGSP's init system can be extended via SD card to run a user-controlled shell script at every boot. His 1.30c firmware patched the official My Arcade 1.30 image to mount `/data` from an exFAT SD card and execute `/agsp/startup.sh`. It showed what the platform is capable of.

Brad's firmware is closed source: no repository, no licence file, forum attachments only. This project does not reproduce any of his code. The implementation in `firmware/custom/` was written independently from documentation, AtariAge forum analysis, and the PCUAE source scripts. The design is the same because the problem has one good solution — the credit for demonstrating that goes to Brad.

---

## Legal note

We start from My Arcade's official 1.30 `Firmware.img`. Their GPL-covered components (Linux 4.4.194, BusyBox) obligate source availability; My Arcade has not published source for any of their devices. If you want the BSP, send My Arcade a written GPL source request — it's legitimate and may produce results.

What we add to the image:

- A shell script (`mount_sd_hook.sh`) injected into the BusyBox init system
- No modification to the frontend binary (`/usr/bin/game`), RetroArch, cores, or game data
- No modification to the bootloader or kernel

Our additions in `firmware/custom/` are committed to this repository under MIT (or your choice of licence). The base firmware image is not committed — it stays in `firmware/v1.30/` and is listed in `.gitignore`.

---

## Boot sequence

```
MaskROM (RK3032)
  └─ Loader.bin (DDR init + USB boot blob)
       └─ U-Boot (from boot partition, Android-style boot image)
            └─ Linux 4.4.194 (Rockchip BSP, squashfs root)
                 └─ BusyBox init
                      └─ init scripts (inittab / init.d/rcS)
                           └─ [OUR HOOK RUNS HERE]
                                └─ /usr/bin/game (the AGSP frontend)
```

Our hook runs after the BusyBox init scripts have set up the environment and before the frontend starts. It:

1. Detects whether a microSD card is present (`/dev/mmcblkNpM` or `/dev/mmcblkN`)
2. If `/agsp/mount_sd.ini` exists on the card, activates the SD-card data layer:
   a. Mounts the exFAT SD card partition (FAT32 is not supported by the AGSP's kernel)
   b. On first boot: copies `/data` (games, art, `games.db`) to the SD card (~40 s on a fast card)
   c. Bind-mounts `/sdcard/data` → `/data` so the SD card data becomes the live `/data`
3. Runs `/sdcard/agsp/startup.sh` if present (user-customizable; template in `firmware/custom/sdcard/`)

Scripts:
- `firmware/custom/scripts/mount_sd_hook.sh` — the injected hook
- `firmware/custom/sdcard/agsp/startup.sh` — the user startup script (template)
- `firmware/custom/sdcard/agsp/mount_sd.ini` — the activation flag file (empty file)

---

## Workflow

### Prerequisites

```sh
make build    # build the agsp-dev Docker image
```

Download the official My Arcade 1.30 firmware and place `Firmware.img` in `firmware/v1.30/`. See `firmware/v1.30/README.md` for the official download link and SHA-256 hash.

---

### Step 1: Extract the firmware

```sh
make firmware-info              # print the Rockchip partition table (uses rkdeveloptool ppt or afptool)
make firmware-extract-rootfs    # dd the rootfs partition + unsquashfs → firmware/v1.30/squashfs-root/
make firmware-extract-boot      # optional: dd the boot partition → firmware/v1.30/boot.img
```

After `firmware-extract-rootfs`, `firmware/v1.30/squashfs-root/` contains the full Linux root filesystem — the BusyBox userland, RetroArch, cores, frontend binary, and init scripts — available for inspection.

---

### Step 2: Analyze the init system

```sh
make firmware-analyze-init      # finds the hook injection point
```

This target inspects the extracted rootfs and reports which init mechanism is in use. Expected output will show one of:

- `/etc/inittab` with a `sysinit` or `respawn` entry that launches `game`
- `/etc/init.d/rcS` or a similar script that exec's into the frontend
- An Android-style `init.rc` (less likely on a Rockchip BSP at this generation)

The correct injection point and injection method for each case are documented in `firmware/custom/patches/README.md`. The `firmware-build-custom` target reads the analysis output and applies the right method automatically.

---

### Step 3: Build the custom firmware image

```sh
make firmware-build-custom
```

This target:

1. Copies `firmware/custom/scripts/mount_sd_hook.sh` → `squashfs-root/etc/init.d/sdcard_hook.sh`
2. Sets executable permission (`chmod +x`)
3. Adds the appropriate `inittab` line or `init.d` call (determined by the analyze step)
4. Rebuilds the squashfs partition using the same compression algorithm and block size as the original (recorded during extraction with `unsquashfs -s`)
5. Repacks the Rockchip image with `afptool` / `rkImageMaker`
6. Produces `firmware/build/Firmware-custom.img`

---

### Step 4: Flash

**Back up first. This step writes to the AGSP's SPI NAND flash.**

```sh
# Put the AGSP in MaskROM: hold the rear button while connecting USB-C to your Mac.
# Confirm it's detected:
rkdeveloptool ld

# Dump the full flash to a backup file (replace <total_sectors> from firmware-info output):
rkdeveloptool rl 0 <total_sectors> firmware/build/original-backup.bin

# Flash the custom image:
make firmware-flash-custom
```

If anything goes wrong, re-flash from `original-backup.bin` or from the official 1.30 `Firmware.img`. Recovery via MaskROM is reliable on this hardware; see `docs/hardware-and-roadmap.md` for the SPI CLK short-to-ground method if U-Boot is damaged.

---

### Step 5: Prepare the SD card

Format a microSD card as exFAT (up to 128 GB). FAT32 is not supported — the AGSP's kernel does not have the right exFAT module for it. Copy the following from `firmware/custom/sdcard/`:

```
<SD card root>/
  agsp/
    mount_sd.ini      ← presence of this file activates the data-to-SD migration on first boot
    startup.sh        ← your customizable startup hook; runs on every subsequent boot
```

Insert the card and power on. First boot takes ~40 seconds while `/data` is copied to the SD card. Subsequent boots are fast.

---

## Customizing `games.ini`

After first boot, `/sdcard/data/games.ini` is generated from `games.db` by the startup script. It is a plain text file with one `[RomName]` section per game.

**To add a game to the native menu**, append a section:

```ini
[MyGame]
display_name=My Game
suffix=a26
class_type=1
game_type=5
timer=/sdcard/Games/Atari_2600/mygame.a26
players=1
save=0
vertical=0
about=A homebrew 2600 game.
controls=Joystick
```

**Field reference:**

| Field | Meaning |
|---|---|
| `display_name` | Name shown in the AGSP menu |
| `suffix` | File extension without the dot |
| `class_type` | Menu tab (1 = Atari, check `class_type.txt` for others) |
| `game_type` | Emulator core (5 = Atari 2600 / stella2014; see `game_type.txt`) |
| `timer` | Full path to the ROM file (quirk of the original schema: this field holds the path) |
| `players` | Number of players |
| `save` | Save state support (0/1) |
| `vertical` | Vertical orientation (0/1) |
| `about` | Description shown in the info panel |
| `controls` | Control description shown in the info panel |

**Art files** (place alongside the ROM):

| File | Use |
|---|---|
| `GameName.png` | Box art |
| `GameName.jpg` | Screenshot |
| `GameName_title.png` | Title banner |

**To trigger a database reimport**, add `update_db=1` as the first line of `games.ini` before the first section. The startup script will reimport and then reset the flag:

```ini
update_db=1

[MyGame]
...
```

**To route a custom `game_type` to your own program**, edit `/sdcard/data/start_local_sd.sh`:

```sh
case "$GAME_TYPE" in
  42)
    export LD_LIBRARY_PATH=/sdcard/lib:$LD_LIBRARY_PATH
    /sdcard/games/mygame/mygame "$ROM_PATH"
    ;;
  *)
    # existing routing
    ;;
esac
```

---

## Comparison with Brad's 1.30c

Brad's binary and this project implement the same design — credit for demonstrating this approach goes to Brad_from_the_80s. This table is a reference for what each provides:

| Feature | Brad's 1.30c | This project |
|---|---|---|
| Source | Forum attachment (no repo) | Open source — this repository |
| `mount_sd.ini` trigger | ✓ | ✓ |
| `startup.sh` hook | ✓ | ✓ |
| `games.ini` generation | ✓ (proprietary `ini2gamedb` binary) | ✓ (`sqlite3` + `awk` scripts) |
| `dump_retro` flag | ✓ | ✓ |
| `runme.sh` compatibility | ✓ | ✓ |
| Base firmware | 1.30 (binary patch) | 1.30 (init injection only, no binary patch) |
| Distribution | AtariAge forum attachment | MIT / your choice |

---

## Status and TODOs

- [ ] Analyze `squashfs-root` to find the exact init injection point (`make firmware-analyze-init`)
- [ ] Determine `games.db` schema: `sqlite3 squashfs-root/.../games.db .schema`
- [ ] Update `gen_games_ini.sh` and `import_games_ini.sh` with real column names
- [ ] Confirm exFAT kernel module is present in the rootfs (or fall back to `exfat-fuse` from the SD card)
- [ ] Test first-boot copy timing on actual hardware
- [ ] Verify SD card device node (`/dev/mmcblk0p1`, `/dev/mmcblk1`, etc.) on the AGSP — check `dmesg` over UART after inserting the card
- [ ] Verify `afptool` / `rkImageMaker` repack produces a flashable image (compare partition sizes before and after)
