# Atari Gamestation Pro firmware v1.30: running findings

Workspace: `3. Firmware/` (Firmware.img, Loader.bin). Newest entries at the bottom.

## Session 1: image and loader
- `Firmware.img` (225,968,128 B) is a protective-MBR + GPT disk image. It attaches read-only with
  `hdiutil attach -imagekey diskimage-class=CRawDiskImage -nomount -readonly Firmware.img`.
  macOS cannot mount any partition (Linux filesystems).
- Partition table (512 B sectors):

| # | Name    | Start LBA | Sectors | Size   |
|---|---------|-----------|---------|--------|
| 1 | IDBlock | 64        | 896     | 448 KB |
| 2 | uboot   | 1024      | 1024    | 512 KB |
| 3 | boot    | 2048      | 9216    | 4.5 MB |
| 4 | rootfs  | 11264     | 151552  | 74 MB  |
| 5 | data    | 162816    | 278528  | 136 MB |

- `Loader.bin` is a Rockchip `BOOT` container (v0x254, built 2023-12-08 14:45:09), chip ID "3032"
  (RK3036/RK3032 family, SLC NAND). Entries (RC4-obfuscated with the standard Rockchip key,
  512 B blocks):
  - `rk3036_ddr_456MHz_v` (4 KB, DDR init, 471)
  - `rk3032_usbplug_slc_` (86 KB, USB recovery, 472)
  - `FlashData` (4 KB, "DDR V1.09 20171120")
  - `FlashBoot` (90 KB, miniloader, build "Dec 23 2020")
- IDBlock sector 0 decrypts to the Rockchip ID header (`55 AA F0 0F`).
- Open: usbplug only partly decrypts (strings still scrambled). IDBlock contents not yet
  compared byte for byte with FlashData/FlashBoot.

## Session 2: data partition
- Partition 5 is **ext2** (1 KiB blocks, UUID ca7a0f82-7739-42c1-b83e-238b500f576e),
  expanded into `data/` (819 files, ~101 MB).
- 7z extracted everything except `Games/Bonus_Games/16-Bit/Mega 3D Noah's Ark.bin`
  ("Unsupported Method", left a 0-byte file). Recovered with `docs/ext2_reader.py`
  (small pure-Python ext2 reader, handles double-indirect blocks). Result is a valid 2 MiB
  Genesis ROM ("SEGA GENESIS" header).
- Verification: all 819 files compared against the ext2 reader's output, 0 mismatches.
- Contents:
  - `start_local_sd.sh`: launcher; maps system numbers to libretro cores (fceumm,
    genesisplusgx, snes9x, mgba, stella2014, prosystem, ...); `LC_ALL=zh_CN.utf8`;
    `XDG_CONFIG_HOME`/`XDG_RUNTIME_DIR` = `/data`.
  - `database.sqlite3` (16 KB): tables GameInfo, History, History_BG (each: ID, GameID, STATUS). All three are empty, so it only stores favorites/history at runtime.
  - `asound.conf`, `compiling_time.txt` (2023-12-08:14-47-28), empty `lost+found`.
  - `Games/`:

| Folder                  | Files | Size   |
|-------------------------|-------|--------|
| Atari_Games/Atari 2600  | 329   | 15 MB  |
| Atari_Games/Atari 5200  | 33    | 1.6 MB |
| Atari_Games/Atari 7800  | 43    | 3.3 MB |
| Atari_Games/Atari Arcade| 203   | 11 MB  |
| Bonus_Games/16-Bit      | 57    | 21 MB  |
| Bonus_Games/8-Bit       | 93    | 9.9 MB |
| Bonus_Games/8-Bit_bg    | 3     | 140 KB |
| Bonus_Games/Piko Arcade | 54    | 37 MB  |

- By extension: 388 png, 208 jpg, 82 a26, 58 zip, 27 nes, 14 bin, 11 a78, 7 a52, 5 ROM, 5 gb.

## Next steps
- Read the rest of start_local_sd.sh (system number to core/path mapping).
- Unpack rootfs (partition 4) and boot (partition 3); inspect uboot.
- Resolve usbplug decryption; compare IDBlock to loader blobs.

## Session 3: rootfs analysis

Extracted via `make firmware-extract-rootfs` → `firmware/v1.30/squashfs-root/`.
Squashfs compression: lzo (1636 inodes, 1084 files, 136 dirs, 416 symlinks).

### Init system

`/etc/inittab` (BusyBox init):
- `::sysinit:/etc/init.d/rcS` — runs all `S??*` scripts in order
- `::respawn:-/bin/sh` — shell on console
- `::shutdown:/etc/init.d/rcK`

Init scripts (confirmed order):
S01logging, S10udev, S20urandom, S21mountall.sh, S40_recovery, S40network, **S49launcher**, S50dropbear, S50usbdevice, S99input-event-daemon

**S48 slot is free** — the injection point for our SD card hook.

### S49launcher — how the game starts

```sh
/usr/bin/ffplay -x 1280 -y 720 -fs -vcodec h264 -autoexit \
    /usr/local/share/minigui/res/images/logo.mp4
dd if=/dev/zero of=/dev/fb0    # clear framebuffer after video
/usr/bin/game &
```

Also enables HDMI: `echo on > /sys/class/drm/card0-HDMI-A-1/status`

### S50dropbear — SSH is already in the firmware

Dropbear SSH server starts at boot. Useful once network is working (kernel module for USB Ethernet → `S40network` calls `ifup -a` → `udhcpc` or static IP).

### Frontend binary: `/usr/bin/game`

- ARM32 ELF, MiniGUI 3.2 based
- Dependencies: `libsqlite3.so.0`, `libdrm.so.2`, `libminigui_ths-3.2.so.0`, `libjpeg.so.62`, `libpng12.so.0`, `libfreetype.so.6`, `libasound.so.2`, `libc.so.6`
- **No libmali in static deps** — uses DRM/KMS for display, possibly software-rendered via Mali's DRM driver
- `libmali-utgard-400-r7p0-wayland.so` present as `libmali.so`/`libmali.so.1` symlinks — Wayland-build Mali 400 driver

### Games database: `/usr/local/share/minigui/res/db/games.db`

Confirmed schema (not `/data/games.db` — that's empty):

```sql
CREATE TABLE tbl_game (
    gameid INTEGER, game CHAR(64), suffix CHAR(4),
    release_date INTEGER, players INTEGER,
    ko_id INTEGER, video_id INTEGER,
    class_type INTEGER, game_type INTEGER,
    hard INTEGER, save INTEGER,
    timer CHAR(50), about CHAR(1024),
    controls CHAR(1024), Vertical INTEGER
);
CREATE TABLE tbl_en (en_id INTEGER, en_title CHAR(50));
CREATE TABLE tbl_ko (ko_id INTEGER, ko_title CHAR(50));
CREATE TABLE tbl_zh (zh_id INTEGER, zh_title CHAR(50));
CREATE TABLE tbl_tw (tw_id INTEGER, tw_title CHAR(50));
-- also: tbl_path, tbl_video, tbl_match, tbl_total
```

ROM path: `{timer}/{game}{suffix}` — e.g. `/data/Games/Bonus_Games/8-Bit/8 Eyes.nes`

Sample rows (first 5 by game name):

| gameid | game | suffix | class_type | game_type | timer |
|---|---|---|---|---|---|
| 1 | 8 Eyes | .nes | 11 | 1 | /data/Games/Bonus_Games/8-Bit |
| 2 | Bad Street Brawler | .nes | 11 | 1 | /data/Games/Bonus_Games/8-Bit |
| 3 | Beast Ball | .bin | 12 | 2 | /data/Games/Bonus_Games/16-Bit |

class_type values observed: 11=8-bit bonus, 12=16-bit bonus, 13=arcade bonus. Atari tabs use different values (TBD from full query).

### start_local_sd.sh (data partition)

The game_type→core mapping is confirmed from `/data/start_local_sd.sh`:

| game_type | core |
|---|---|
| 1 | fceumm_libretro.so |
| 2 | genesisplusgx_libretro.so |
| 3 | snes9x_libretro.so |
| 4 | mgba_libretro.so |
| 5 | stella2014_libretro.so |
| 6 | prosystem_libretro.so |
| 9 | Jungle2014_libretro.so |
| 10 | Jungle2003_libretro.so |
| 11 | Jungle2016_libretro.so |
| 12 | a5200_libretro.so |
| 13 | a5200_libretro_new.so |
| 14 | virtualjaguar_libretro.so |
| 15 | stella (standalone, for paddle games) |
| 16 | mednafen_pce_fast_libretro.so |
| 17 | vice_xpet_libretro.so |

Custom game_type values (42+) can be added by editing start_local_sd.sh on the SD card.

### Network

`/etc/network/interfaces` only configures loopback. `S40network` runs `ifup -a`. Network requires a USB Ethernet kernel module — see `docs/usb-and-networking.md`.

## Next steps

- Determine full class_type encoding for Atari tabs (query complete tbl_game)
- Build `r8152.ko` for Linux 4.4.194 to enable USB Ethernet → SSH via dropbear
- Test USB gadget networking on rear USB-C (check `/sys/class/udc` over UART)
- Verify Mali DRM rendering path (is libmali loaded at runtime via dlopen?)
