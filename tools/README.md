# tools/

This directory contains tools for working with the Atari Gamestation Pro firmware and game library.

## ext2_reader.py (committed)

A small pure-Python ext2 filesystem reader written for this project. Used to extract the
`data` partition (partition 5) from `Firmware.img` when `7z` fails on certain files —
specifically `Games/Bonus_Games/16-Bit/Mega 3D Noah's Ark.bin`, which uses a compression
method `7z` does not support.

```sh
# Extract all files from the data partition image into firmware/v1.30/data/
python3 tools/ext2_reader.py firmware/v1.30/data.img firmware/v1.30/data/

# Extract a single file
python3 tools/ext2_reader.py firmware/v1.30/data.img \
  "Games/Bonus_Games/16-Bit/Mega 3D Noah's Ark.bin" \
  --out firmware/v1.30/data/Games/Bonus_Games/16-Bit/
```

See `docs/firmware-findings.md` for the full extraction story (Session 2).

## AGSPGameManager (not committed)

A Windows .NET GUI application for editing `games.db` — the SQLite database that drives
the AGSP's native game menu. Required for adding custom games through a graphical interface.

**Download from AtariAge:**
https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/

Available versions: 0.53 – 0.70. Requires Windows.

After downloading, place the executable here as `tools/AGSPGameManager<version>.exe`
(it will be ignored by git).

### macOS alternative: sqlite3 CLI

The `games.db` database (at `firmware/v1.30/data/games.db` once extracted) can be edited
directly with the `sqlite3` CLI. See `docs/windows-vs-macos.md` for SQL examples, or use
it directly:

```sh
# Open the database
sqlite3 firmware/v1.30/data/games.db

# List all tables
.tables

# Show schema
.schema tbl_game

# List all games
SELECT id, name, game_type, class_type FROM tbl_game ORDER BY name;

# Add a custom game entry (game_type 42 = custom core/binary via start_local_sd.sh)
INSERT INTO tbl_game (name, game_type, class_type, timer, players, save)
  VALUES ('My Game', 42, 1, '/sdcard/games/mygame/level1.dat', 1, 0);
```

Refer to `docs/modding-guide.md` (Brad 1.30c section) for the full `games.ini` / `games.db`
field reference.
