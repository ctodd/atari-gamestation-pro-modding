# Developer Guide

This guide takes you from zero to a working development environment for the Atari Gamestation Pro. By the end you'll have:
- A cross-compilation container that builds ARMv7 binaries, ROMs, and libretro cores
- A visual container with VNC for running and testing games
- The official firmware unpacked and ready to analyze
- The custom firmware hook ready to build and flash

---

## 1. Prerequisites

| Requirement | Minimum | Notes |
|---|---|---|
| macOS | Apple Silicon (arm64) | Intel works but Docker will be slower |
| Docker Desktop | Any recent version | docker.com/products/docker-desktop |
| ~10 GB free disk | — | Containers + firmware images |
| AGSP console | — | For flashing; not needed for game dev |

---

## 2. One-time setup (macOS host tools)

```bash
# Clone this repo
git clone https://github.com/ctodd/atari-gamestation-pro-modding
cd atari-gamestation-pro-modding

# Install host tools: Homebrew (arm64), rkdeveloptool, picocom,
# Stella, RetroArch, unrar, Rust + ARMv7 target
bash scripts/setup-local.sh
```

What this installs:
- `/opt/homebrew` — native arm64 Homebrew (if not already present)
- `rkdeveloptool` — Rockchip USB flashing tool (arm64 native)
- `picocom` — UART serial terminal (for the debug header, later)
- `/Applications/Stella.app` — 2600 emulator for ROM testing on macOS
- `/Applications/RetroArch.app` — libretro host for core testing on macOS
- `unrar` — required to extract PCUAE (RAR5 format; p7zip doesn't handle it)
- `rustup` + `armv7-unknown-linux-gnueabihf` target

---

## 3. Build the dev containers

```bash
make build          # ~10 min; builds agsp-dev (all cross-compilation tools)
make test           # runs 25 tool checks inside the container
make build-display  # ~5 min extra; builds agsp-dev-display (adds VNC + emulators)
```

**What's in the containers:**

| Tool | Dev container | Display container |
|---|---|---|
| ARM cross-compiler (GCC 11, armv7hf) | ✓ | ✓ |
| dasm assembler | ✓ | ✓ |
| batari Basic (2600 BASIC → ROM) | ✓ (WASM) | ✓ |
| 7800basic (7800 BASIC → ROM) | ✓ (WASM) | ✓ |
| cc65 (6502 C/asm toolchain) | ✓ | ✓ |
| Rust + ARMv7 target + cargo-zigbuild | ✓ | ✓ |
| rkdeveloptool (partition inspection) | ✓ | ✓ |
| squashfs-tools, gdisk, dtc, abootimg | ✓ | ✓ |
| Xvfb + x11vnc + noVNC | ✗ | ✓ |
| Stella (2600 emulator) | ✗ | ✓ |
| RetroArch arm64 | ✗ | ✓ |
| ARMv7 binary execution (no QEMU) | ✓ | ✓ |

> **ARM32 note:** both containers run native arm64 Linux. The kernel's AArch32 compatibility mode means cross-compiled ARMv7 binaries execute directly — no QEMU emulation.

---

## 4. Get the official firmware

The firmware is not in the repo (licensed content). Download it once and place it here:

```
firmware/v1.30/Firmware.img   ← 225,968,128 bytes
firmware/v1.30/Loader.bin
firmware/v1.30/data/          ← extract from Firmware.img (see below)
```

**Download:** https://myarcade.com/pages/atari-gamestation-firmware-upgrade-to-v-1-3-only

After downloading the zip, reorganize the extracted contents per the layout above. See `firmware/v1.30/README.md` for the exact expected files.

```bash
# Verify the partition table (confirms you have the right file)
make firmware-info
```

Expected output: 5 partitions — IDBlock, uboot, boot, rootfs, data.

---

## 5. (Optional) Extract PCUAE

PCUAE is a multi-system emulation environment for the AGSP. Its files are interesting for development (pre-built cores, scripts, games.ini reference). The installers are RAR5 format.

```bash
# Download from: https://projectcarouselusb.eu/pcuae-agsp-edition/
# or: https://github.com/CommodoreOS/PCUAE/releases
# Place the .exe files in pcuae/

# Extract (requires unrar from setup-local.sh):
unrar x -y pcuae/agsp-boot-files-for-on-the-sdcard-setup.exe pcuae/extracted/boot-files/
unrar x -y "pcuae/pcuae-v6.1.0-*-setup-1.exe" pcuae/extracted/pcuae-main/
unrar x -y "pcuae/pcuae-v6.1.0-*-setup-2.exe" pcuae/extracted/pcuae-part2/
```

Key things you get:
- `pcuae/extracted/pcuae-main/.options/agsp_files/libretro/` — ARM32 RetroArch + exact AGSP libretro cores
- `pcuae/extracted/pcuae-main/.options/agsp_files/data/games.ini` — reference games.ini confirming the exact field format

> **Note on the kernel modules:** PCUAE ships `.ko` networking modules but they're compiled for Linux 3.4.39 (THEC64 kernel). They **will not load** on the AGSP's Linux 4.4.194. See `docs/usb-and-networking.md`.

---

## 6. Dev environment overview

```
Daily workflow commands:

make shell              # enter the headless dev container (cross-compile, build, analyze)
make display            # start the display container (VNC for visual testing)
docker exec -it agsp-display bash   # second terminal in the running display container

make test               # verify all 25 tools are working
make firmware-info      # read partition table from Firmware.img
make cross-c SRC=... OUT=...  # cross-compile a C file for ARMv7
make rom-2600 SRC=...   # build a 2600 ROM with batari Basic
make rom-7800 SRC=...   # build a 7800 ROM with 7800basic
make cross-rust         # build Rust src/ for ARMv7 / glibc 2.24
make terminal           # build the on-device terminal app (yaft, ARMv7)
```

Connecting to the display container:

```
Browser:    http://localhost:6080/vnc.html   (recommended)
VNC client: localhost:5900  (no password)
```

---

## 7. Firmware modification workflow

This is the path to custom firmware, taking an approach inspired by Brad_from_the_80s's 1.30c firmware. Everything goes through the Makefile and runs inside the dev container.

### 7.1 Back up the device (do this first, every time)

```bash
# Put device in MaskROM: hold rear button while plugging USB-C into Mac
rkdeveloptool ld                                          # confirm device found
rkdeveloptool ppt                                         # read partition table (note total sectors)
rkdeveloptool rl 0 <total_sectors> firmware/build/original-backup.bin
```

### 7.2 Extract and analyze the rootfs

```bash
make firmware-extract-rootfs    # dd + unsquashfs → firmware/v1.30/squashfs-root/
make firmware-analyze-init      # find where init scripts live → tells you the injection point
```

After this you can browse `firmware/v1.30/squashfs-root/` to understand the device:
```bash
make shell
ls /workspace/firmware/v1.30/squashfs-root/etc/
cat /workspace/firmware/v1.30/squashfs-root/etc/inittab      # or init.d/rcS, etc.
sqlite3 /workspace/firmware/v1.30/squashfs-root/data/games.db .schema   # fill in TODO in gen_games_ini.sh
```

### 7.3 Update the SQL schema (one-time)

The games.db schema TODO in `firmware/custom/scripts/gen_games_ini.sh` and `import_games_ini.sh` needs the real column names from the extracted database. Run:

```bash
make shell
sqlite3 /workspace/firmware/v1.30/squashfs-root/data/games.db .schema
```

Update `GAME_TABLE` and the `SELECT`/`INSERT` column lists in both scripts. The reference `games.ini` from PCUAE (at `pcuae/extracted/pcuae-main/.options/agsp_files/data/games.ini`) shows the expected field names.

### 7.4 Build and flash custom firmware

```bash
make firmware-build-custom      # inject hook into rootfs, repack, produce Firmware-custom.img
# Review firmware/build/Firmware-custom.img before flashing

# Flash (device must be in MaskROM mode):
make firmware-flash-custom
```

### 7.5 Prepare the SD card

Format a microSD card as exFAT and copy from `firmware/custom/sdcard/`:
```
/agsp/mount_sd.ini      ← activation trigger (must exist)
/agsp/startup.sh        ← your customizable hook (edit as needed)
/agsp/run_terminal.sh   ← optional: on-device terminal
/agsp/bin/yaft          ← terminal binary (build first: make terminal)
```

Boot with the SD card inserted. First boot takes ~40 s while it copies `/data` to the SD card.

---

## 8. Game development workflow

### 8.1 Atari 2600 (batari Basic)

```bash
# batari Basic project requires a symlink to the runtime:
mkdir -p src/my-game
cd src/my-game
ln -s /opt/batariBasic/includes includes
ln -s /opt/batariBasic/macro    macro

# Write your game in my-game.bas, then build:
make rom-2600 SRC=src/my-game/my-game.bas
# → produces src/my-game/my-game.bin  (copy to SD as my-game.a26)
```

Test locally: `open -a Stella src/my-game/my-game.bin`

### 8.2 Atari 7800 (7800basic)

```bash
make rom-7800 SRC=src/my-game/my-game.bas
# → produces my-game.a78
```

### 8.3 Libretro core (C, recommended for new games)

```bash
make shell
# Inside the container:
arm-linux-gnueabihf-gcc -shared -fPIC \
    -I /usr/local/include \           # libretro.h is here
    -march=armv7-a -mfpu=vfpv3 -mfloat-abi=hard \
    -o src/my-core/my-core_libretro.so \
    src/my-core/my-core.c

# Test on desktop (arm64 RetroArch, arm64 build of core):
# In the display container → open http://localhost:6080/vnc.html
# retroarch -L my-core_libretro.so game.rom
```

The core runs on the AGSP via `start_local_sd.sh` routing — see `firmware/custom/sdcard/agsp/startup.sh` for the routing example.

### 8.4 Native ARMv7 binary (SDL2 app, launcher, tool)

```bash
make cross-c SRC=src/my-app/main.c OUT=src/my-app/my-app

# Test immediately in the dev container (no QEMU needed):
make test-armv7 SRC="./src/my-app/my-app"

# Or test with display in the display container:
docker exec -it agsp-display bash
./src/my-app/my-app    # runs natively — arm64 kernel supports ARM32
```

### 8.5 Routing a custom game_type

Add to `/sdcard/data/start_local_sd.sh` (on the SD card, editable without reflashing):

```sh
case "$GAME_TYPE" in
  42)  export LD_LIBRARY_PATH=/sdcard/lib:$LD_LIBRARY_PATH
       /sdcard/my-app "$ROM_PATH" ;;
  99)  /sdcard/agsp/run_terminal.sh ;;   # on-device terminal
  *)   # existing routing
esac
```

Add a corresponding entry in `games.ini`:
```ini
[My Game]
display_name=My Game
class_type=1
game_type=42
timer=/sdcard/my-game.dat
players=1
```

---

## 9. On-device terminal

The terminal app lets you open a shell on the AGSP's HDMI output with a USB keyboard.

```bash
# Build:
make terminal

# Deploy:
cp src/terminal/yaft firmware/custom/sdcard/agsp/bin/yaft
# (run_terminal.sh is already in firmware/custom/sdcard/agsp/)

# Then sync the SD card, boot with it, and select Terminal from the game menu.
# Keyboard: USB-A keyboard via front USB-C port + USB-C to USB-A adapter
```

---

## 10. Checklist

- [ ] `bash scripts/setup-local.sh` — host tools installed
- [ ] `make build && make test` — dev container verified (25/25 checks)
- [ ] `make build-display` — display container built
- [ ] `make display` → http://localhost:6080/vnc.html — VNC working
- [ ] Download firmware → `firmware/v1.30/Firmware.img`
- [ ] `make firmware-info` — partition table readable
- [ ] Back up device flash → `rkdeveloptool rl 0 <n> firmware/build/original-backup.bin`
- [ ] `make firmware-extract-rootfs` — rootfs unpacked
- [ ] `make firmware-analyze-init` — init injection point found
- [ ] Update SQL schema in `firmware/custom/scripts/gen_games_ini.sh`
- [ ] `make firmware-build-custom && make firmware-flash-custom` — custom firmware flashed
- [ ] SD card prepared and working (first boot copy ~40 s)
- [ ] Build a test ROM: `make rom-2600 SRC=src/hello/hello.bas`
- [ ] Solder UART header (optional but highly recommended — see `docs/modding-guide.md`)
