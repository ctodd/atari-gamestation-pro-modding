# Firmware v1.30 — Download Instructions

> **These files are NOT tracked in git due to licensing.**
> `Firmware.img` is My Arcade's proprietary firmware; `data/` contains 815 licensed ROMs and artwork.
> Do not commit them.

## Official firmware v1.30

Download from My Arcade:

**URL:** https://myarcade.com/pages/atari-gamestation-firmware-upgrade-to-v-1-3-only

The ZIP contains:

| Folder | Contents |
|--------|----------|
| `1. Driver/` | Rockchip Windows USB driver (for Windows flashing only) |
| `2. Firmware Updater/` | My Arcade Windows flasher tool |
| `3. Firmware/` | `Firmware.img` (225,968,128 bytes) and `Loader.bin` |

After downloading, reorganize into this project as:

```
firmware/v1.30/Firmware.img     ← from "3. Firmware/"
firmware/v1.30/Loader.bin       ← from "3. Firmware/"
firmware/v1.30/driver/          ← from "1. Driver/"
firmware/v1.30/updater/         ← from "2. Firmware Updater/"
```

## Verifying the download

Verify the size and SHA-256 hash of `Firmware.img` once downloaded:

```sh
# File size (should be exactly 225,968,128 bytes)
wc -c firmware/v1.30/Firmware.img

# SHA-256 checksum (compare against value published on the My Arcade page, if provided)
shasum -a 256 firmware/v1.30/Firmware.img
```

## Partition table

From `make firmware-info` (GPT, 512-byte sectors):

| # | Name    | Start LBA | Sectors | Size    |
|---|---------|-----------|---------|---------|
| 1 | IDBlock | 64        | 896     | 448 KB  |
| 2 | uboot   | 1024      | 1024    | 512 KB  |
| 3 | boot    | 2048      | 9216    | 4.5 MB  |
| 4 | rootfs  | 11264     | 151552  | 74 MB   |
| 5 | data    | 162816    | 278528  | 136 MB  |

Run `make firmware-info` to inspect the partition table inside the dev container.

## Extracting partitions

```sh
# Extract and unsquash the root filesystem (partition 4)
make firmware-extract-rootfs

# Extract the boot partition (partition 3: kernel + initrd)
make firmware-extract-boot
```

## The data/ directory

The `data/` directory holds the content of partition 5 (ext2, UUID
`ca7a0f82-7739-42c1-b83e-238b500f576e`), which contains the built-in game library
and the `start_local_sd.sh` launch script.

Partition 5 was originally extracted using `tools/ext2_reader.py` (a pure-Python ext2
reader written for this project) because `7z` could not handle one file. See
`docs/firmware-findings.md` for the full extraction story.

To re-extract:

```sh
# 1. Extract the raw data partition image
docker compose run --rm dev sh -c \
  "dd if=/workspace/firmware/v1.30/Firmware.img bs=512 skip=162816 count=278528 \
       of=/workspace/firmware/v1.30/data.img status=progress"

# 2. Extract files with 7z (handles most files)
7z x firmware/v1.30/data.img -o firmware/v1.30/data/

# 3. For any files 7z skips, use the Python reader
python3 tools/ext2_reader.py firmware/v1.30/data.img firmware/v1.30/data/
```

## See also

- `docs/firmware-findings.md` — running notes from firmware analysis sessions
- `docs/modding-guide.md` — full hardware and software documentation
- `make firmware-info` — print partition table inside the dev container
- `make firmware-extract-rootfs` — extract and unsquash `rootfs` partition
- `make firmware-analyze-init` — locate the init injection point in the extracted rootfs
