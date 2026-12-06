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
