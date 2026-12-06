#!/bin/sh
# ─────────────────────────────────────────────────────────────────────────────
# gen_games_ini.sh — generate /data/games.ini from /data/games.db
#
# Called by startup.sh when games.ini is missing.
# Can also be run standalone to rebuild the ini from the database.
#
# Usage:
#   gen_games_ini.sh [--db <path>] [--out <path>]
#
# Defaults:
#   --db   /data/games.db
#   --out  /data/games.ini
#
# ─────────────────────────────────────────────────────────────────────────────
# SCHEMA STATUS: PLACEHOLDER — requires rootfs analysis
# ─────────────────────────────────────────────────────────────────────────────
#
# The exact table and column names in games.db are unknown until we run
# `make firmware-extract-rootfs` and inspect the SQLite schema:
#
#   sqlite3 firmware/v1.30/squashfs-root/data/games.db .schema
#
# From the extracted data partition (firmware-findings.md), database.sqlite3
# contains tables: GameInfo, History, History_BG — each with (ID, GameID,
# STATUS). These appear to be runtime-only (favorites / play history) and are
# empty in the firmware image.
#
# The main game library table is assumed to be named tbl_game based on Brad's
# firmware distribution (which included a CSV file called tbl_game). Its
# columns are expected to map 1:1 with the games.ini keys:
#
#   TODO: verify table name  →  tbl_game  (or GameInfo? or games?)
#   TODO: verify column list →  see expected mapping below
#
# Expected column → ini key mapping:
# ┌─────────────────────┬──────────────────┬──────────────────────────────────┐
# │ SQLite column (TODO) │ games.ini key    │ Notes                            │
# ├─────────────────────┼──────────────────┼──────────────────────────────────┤
# │ ID or Name          │ [section header] │ ROM base name used as INI key    │
# │ display_name / Title│ display_name     │ Human-readable title             │
# │ suffix / Ext        │ suffix           │ File extension, e.g. .a26        │
# │ class_type          │ class_type       │ 1=Atari tab, 2=Bonus tab         │
# │ game_type           │ game_type        │ Maps to libretro core (see below)│
# │ timer / RomPath     │ timer            │ Full path to ROM file            │
# │ about / Description │ about            │ Short description text           │
# │ controls / Controls │ controls         │ Control scheme description       │
# │ players / Players   │ players          │ 1 or 2                           │
# │ save / SaveState    │ save             │ 0=no save states, 1=yes          │
# │ vertical / Vertical │ vertical         │ 0=landscape, 1=portrait (arcade) │
# └─────────────────────┴──────────────────┴──────────────────────────────────┘
#
# game_type reference:
#   1=NES  2=Genesis  3=SNES  4=GB/GBC/GBA  5=Atari2600  6=Atari7800
#   9/10/11=Arcade  12=Atari5200  13=Jaguar  15=2600Paddle  16=PCEngine
#
# Example output format for a single game:
# ─────────────────────────────────────────────────────────────────────────────
# update_db=0
#
# [Adventure]
# display_name=Adventure
# suffix=.a26
# class_type=1
# game_type=5
# timer=/data/Games/Atari_Games/Atari 2600/Adventure.a26
# about=Guide your hero through dungeons to recover the enchanted chalice.
# controls=Joystick
# players=1
# save=0
# vertical=0
#
# [Centipede]
# display_name=Centipede
# suffix=.a26
# class_type=1
# game_type=5
# timer=/data/Games/Atari_Games/Atari 2600/Centipede.a26
# about=Shoot the centipede as it winds through the mushroom patch.
# controls=Joystick
# players=1
# save=0
# vertical=1
# ─────────────────────────────────────────────────────────────────────────────

set -e

GAMES_DB="/data/games.db"
GAMES_INI="/data/games.ini"

# Parse optional arguments.
while [ "$#" -gt 0 ]; do
    case "$1" in
        --db)  GAMES_DB="$2";  shift 2 ;;
        --out) GAMES_INI="$2"; shift 2 ;;
        *)     printf 'unknown argument: %s\n' "$1" >&2; exit 1 ;;
    esac
done

if [ ! -f "$GAMES_DB" ]; then
    printf 'gen_games_ini: %s not found\n' "$GAMES_DB" >&2
    exit 1
fi

if ! command -v sqlite3 > /dev/null 2>&1; then
    printf 'gen_games_ini: sqlite3 not found\n' >&2
    exit 1
fi

# ── TODO: replace the query below with the real table and column names ────────
#
# Until rootfs analysis is complete, the query below is a stub that uses the
# assumed table name (tbl_game) and assumed column names. It will fail with
# a schema error until updated.
#
# Step 1: extract rootfs
#   make firmware-extract-rootfs
#
# Step 2: check schema
#   sqlite3 firmware/v1.30/squashfs-root/data/games.db .schema
#   # or, if the DB lives only at runtime:
#   sqlite3 firmware/v1.30/data/database.sqlite3 .schema
#
# Step 3: replace GAME_TABLE and the SELECT column list below.

GAME_TABLE="tbl_game"   # TODO: verify after rootfs analysis

# Verify the table exists before trying to query it.
_tables=$(sqlite3 "$GAMES_DB" ".tables" 2>/dev/null) || {
    printf 'gen_games_ini: cannot open %s\n' "$GAMES_DB" >&2
    exit 1
}

case "$_tables" in
    *"$GAME_TABLE"*)
        : # table found, proceed
        ;;
    *)
        printf 'gen_games_ini: table "%s" not found in %s\n' \
            "$GAME_TABLE" "$GAMES_DB" >&2
        printf '  Tables present: %s\n' "$_tables" >&2
        printf '  TODO: update GAME_TABLE in %s after rootfs analysis\n' \
            "$0" >&2
        exit 1
        ;;
esac
unset _tables

# ── Generate games.ini via sqlite3 + awk ─────────────────────────────────────
#
# sqlite3 outputs one pipe-delimited row per game; awk formats it as INI.
#
# Column order in the SELECT must match the awk field numbers ($1..$11):
#   $1  section_key   (INI section header — ROM base name, no spaces preferred)
#   $2  display_name
#   $3  suffix
#   $4  class_type
#   $5  game_type
#   $6  timer         (ROM path)
#   $7  about
#   $8  controls
#   $9  players
#   $10 save
#   $11 vertical
#
# TODO: replace column names below with the real ones from the schema.

TMPINI="${GAMES_INI}.gen.tmp"

{
    # Write the preamble. update_db=0 means "no reimport needed on next boot".
    printf 'update_db=0\n\n'

    # TODO: replace column names (currently guessed from Brad's CSV headers).
    sqlite3 -separator '|' "$GAMES_DB" \
        "SELECT
            Name,
            display_name,
            suffix,
            class_type,
            game_type,
            timer,
            about,
            controls,
            players,
            save,
            vertical
         FROM $GAME_TABLE
         ORDER BY class_type, display_name;" \
    | awk -F'|' '
        NF < 11 { next }   # skip malformed rows
        {
            # Sanitise the section key: replace spaces and special chars.
            key = $1
            gsub(/[^A-Za-z0-9_.-]/, "_", key)

            printf "[%s]\n",           key
            printf "display_name=%s\n", $2
            printf "suffix=%s\n",       $3
            printf "class_type=%s\n",   $4
            printf "game_type=%s\n",    $5
            printf "timer=%s\n",        $6
            printf "about=%s\n",        $7
            printf "controls=%s\n",     $8
            printf "players=%s\n",      $9
            printf "save=%s\n",         $10
            printf "vertical=%s\n",     $11
            printf "\n"
        }
    '
} > "$TMPINI"

mv "$TMPINI" "$GAMES_INI"
printf 'gen_games_ini: wrote %s\n' "$GAMES_INI"
