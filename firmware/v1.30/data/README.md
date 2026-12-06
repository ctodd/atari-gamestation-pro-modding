# firmware/v1.30/data — Extracted Data Partition

This directory contains the extracted **data partition** from `Firmware.img`
(ext2 filesystem, UUID `ca7a0f82-…`, 819 files, ~101 MB).

**Contents:**
- `Games/Atari_Games/` — licensed Atari ROM files + box art
- `Games/Bonus_Games/` — bonus game ROMs + box art
- `start_local_sd.sh` — script invoked when an SD card is present at boot
- `database.sqlite3` — game metadata database (copy of the one in squashfs-root)
- `asound.conf` — ALSA audio configuration

**Not tracked in git** — licensed game content cannot be redistributed.

## How to reproduce

Extract partition 5 (the data partition) from `Firmware.img` using the
`ext2_reader.py` tool:

```sh
docker compose run --rm dev sh -c \
  "mkdir -p /workspace/firmware/v1.30/data && \
   python3 /workspace/tools/ext2_reader.py \
     /workspace/firmware/v1.30/Firmware.img \
     162816 278528 \
     /workspace/firmware/v1.30/data/"
```

Or via the Makefile shortcut (once wired up):

```sh
make firmware-extract-data
```

**Partition geometry:** LBA start 162816, 278528 sectors (ext2).
