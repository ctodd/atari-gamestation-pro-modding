# macOS vs Windows: What You Can Do Where

## Summary

Full game development and custom firmware work is possible entirely on macOS (Apple Silicon). Windows is only needed for three optional third-party content-management tools, and each has a practical workaround.

---

## macOS ✓

| Task | Where it runs |
|---|---|
| Firmware flashing | Native macOS — `rkdeveloptool` (arm64 binary, built from source) |
| Firmware analysis (partition table, squashfs, dtc) | Docker dev container |
| Custom firmware build (modify rootfs, repack, flash) | Docker dev container |
| 2600 development (batari Basic, dasm) | Docker dev container |
| 7800 development (7800basic, dasm) | Docker dev container |
| 5200 / Atari 8-bit development (cc65, atari800) | Docker dev container |
| Libretro core development (C, Rust, Zig) | Docker dev container |
| Native ARMv7 binary development (SDL2, framebuffer) | Docker dev container |
| ROM testing | Native macOS — Stella 7.0, RetroArch 1.22.2 |
| ROM testing in Docker | Display container — Stella + RetroArch via noVNC |
| UART / serial access | Native macOS — `picocom` (Apple Silicon Homebrew) |
| `games.db` editing | `sqlite3` CLI — Docker dev container or native macOS |
| Cross-compilation (C, C++, Rust) | Docker dev container |
| ext2 image analysis | Docker dev container + `ext2_reader.py` |

---

## Windows-only tools and macOS workarounds

### GSP Games Manager (`AGSPGameManager070.exe`)

**What it does:** GUI app to edit `games.db`, add games to the native menu, manage custom cores and `game_type` routing.

**Why Windows-only:** .NET 6+ Windows executable; no cross-platform release.

**macOS workaround A — `sqlite3` CLI directly:**

The underlying data store is a plain SQLite database. Add a game by inserting into `tbl_game`:

```sql
-- Open the database
sqlite3 /path/to/sdcard/data/games.db

-- Inspect the schema first (column names confirmed after rootfs analysis)
.schema tbl_game

-- Add a game entry
INSERT INTO tbl_game (
    game_name, display_name, game_path, suffix,
    game_type, class_type, players, save, vertical,
    about, controls
) VALUES (
    'mygame', 'My Game', '/sdcard/Games/mygame.a26', 'a26',
    5, 1, 1, 0, 0,
    'A homebrew 2600 game.', 'Joystick'
);
```

> Note: exact column names are TBD pending rootfs analysis. Run `.schema tbl_game` on a live database before writing insert statements.

**macOS workaround B — `games.ini` pipeline:**

Brad's `startup.sh` hook reads a plain-text `games.ini` on the SD card and imports it into `games.db` when `update_db=1` is set on the first line. This is easier to edit than SQL and works with any text editor:

```ini
update_db=1

[MyGame]
display_name=My Game
suffix=a26
class_type=1
game_type=5
timer=/sdcard/Games/mygame.a26
players=1
save=0
vertical=0
about=A homebrew 2600 game.
controls=Joystick
```

Write the file, set `update_db=1`, reboot — the database is updated automatically.

---

### PCUAE Installer (`.exe`)

**What it does:** Installs Project Carousel USB Adventure Edition (a multi-system boot environment) to a USB stick or SD card.

**Why Windows-only:** Packaged as an NSIS or InnoSetup `.exe` installer.

**macOS workaround A — extract with 7-Zip:**

The installer is an archive. Extract it and copy the files manually:

```sh
brew install sevenzip
7zz x pcuae-v*.exe -o./pcuae-extracted/
```

Then follow PCUAE's install guide to place the extracted files on the SD card and USB stick in the correct layout. PCUAE itself (the files the AGSP actually uses) is scripts and ARMv7 binaries — once extracted, no Windows is involved.

**macOS workaround B — use our custom firmware hook instead:**

`firmware/custom/` provides the same `startup.sh` hook and `mount_sd.ini` trigger that PCUAE relies on. If your goal is a customized boot environment rather than PCUAE specifically, our hook gives you the same entry point without the Windows installer.

**macOS workaround C — Windows VM (once):**

Run the PCUAE installer once in a Windows VM (Parallels, UTM, or a free Windows 11 ARM preview image). After installation the SD card contents are just files; no further Windows access is needed.

---

### AGSP Scraper (`ags.wisestwaffle.dev`)

**What it does:** Fetches box art, screenshots, title banners, and menu art from ScreenScraper and SteamGridDB; resizes and renames them to the exact pixel dimensions and filenames the AGSP's frontend expects.

**Why "Windows-only":** The distributed binary targets Windows 10/11. The source is open.

**macOS workaround A — build from source:**

It's an open-source Rust + Tauri app. Building it on macOS is straightforward:

```sh
# Prerequisites: Rust toolchain + Tauri CLI
cargo install tauri-cli

# Clone and build
git clone https://github.com/devintyler/ags-scraper
cd ags-scraper
cargo tauri build
```

The resulting macOS `.app` will be in `src-tauri/target/release/bundle/`.

**macOS workaround B — ScreenScraper API directly:**

ScreenScraper has a documented REST API. Fetch art manually with curl and resize with ImageMagick to the AGSP's required dimensions:

```sh
# Example: fetch box art for a game by MD5 hash
curl "https://www.screenscraper.fr/api2/jeuInfos.php?devid=...&softname=...&md5=ROMHASH&output=json" \
    -o game_info.json

# Resize to AGSP box art dimensions (confirm exact size from firmware analysis)
magick input.png -resize 160x224! box.png
```

---

### Official My Arcade Firmware Flasher (Windows GUI)

**What it does:** RKDevTool-style GUI for flashing `Firmware.img` to the AGSP.

**macOS workaround:** `rkdeveloptool` is a complete equivalent and is already installed in this project. It runs natively on macOS Apple Silicon (arm64 binary built from source).

```sh
# Put device in MaskROM: hold rear button while connecting USB-C
rkdeveloptool ld                             # confirm device is detected
rkdeveloptool db Loader.bin                  # load the DDR init + USB boot blob
rkdeveloptool wl 0 Firmware.img              # flash the full image
```

This is fully equivalent to the Windows GUI tool. No Windows needed.

---

## Decision tree

```
Doing game development or custom firmware only?
  → No Windows needed.

Want PCUAE?
  → Extract the installer with 7-Zip (macOS), copy files to SD card.
  → Or use a Windows VM once for the installer step.

Want GSP Games Manager?
  → Edit games.db with sqlite3 CLI, or use the games.ini pipeline.

Want AGSP Scraper?
  → Build from source with cargo tauri build.
  → Or query ScreenScraper API directly with curl + ImageMagick.

Want to flash firmware?
  → Use rkdeveloptool (already installed). No Windows needed.
```
