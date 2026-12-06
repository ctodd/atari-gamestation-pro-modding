#!/bin/sh
# ─────────────────────────────────────────────────────────────────────────────
# gen_games_ini.sh — generate /data/games.ini from the firmware games database
#
# Called by startup.sh when games.ini is missing.
# Can also be run standalone to rebuild from the database.
#
# Schema (confirmed from rootfs analysis — see docs/firmware-findings.md):
#   Database: /usr/local/share/minigui/res/db/games.db
#   Table:    tbl_game
#   Columns:  gameid, game, suffix, release_date, players, ko_id, video_id,
#             class_type, game_type, hard, save, timer, about, controls, Vertical
#   English titles: tbl_en (en_id = gameid join)
#   ROM path: {timer}/{game}{suffix}
#
# game_type → core mapping (from start_local_sd.sh):
#   1=fceumm(NES)  2=genesisplusgx  3=snes9x  4=mgba(GB/GBC/GBA)
#   5=stella2014(2600)  6=prosystem(7800)  9=Jungle2014  10=Jungle2003
#   11=Jungle2016  12=a5200  13=a5200_new  14=virtualjaguar  15=stella(paddle)
#   16=mednafen_pce_fast  17=vice_xpet
# ─────────────────────────────────────────────────────────────────────────────
set -e

DB=/usr/local/share/minigui/res/db/games.db
OUT=/data/games.ini

# Allow overrides via arguments
while [ $# -gt 0 ]; do
    case "$1" in
        --db)  DB="$2";  shift 2 ;;
        --out) OUT="$2"; shift 2 ;;
        *) echo "Usage: $0 [--db path] [--out path]" >&2; exit 1 ;;
    esac
done

if [ ! -f "$DB" ]; then
    echo "gen_games_ini: database not found: $DB" >&2
    exit 1
fi

printf "update_db=0\n\n" > "$OUT"

sqlite3 "$DB" \
"SELECT
    g.game,
    COALESCE(e.en_title, g.game),
    g.suffix,
    COALESCE(CAST(g.release_date AS TEXT), '0'),
    CAST(g.players AS TEXT),
    CAST(g.class_type AS TEXT),
    CAST(g.game_type AS TEXT),
    CAST(g.hard AS TEXT),
    CAST(g.save AS TEXT),
    g.timer,
    REPLACE(COALESCE(g.about, ''), '\"', ''''),
    REPLACE(COALESCE(g.controls, ''), '\"', ''''),
    CAST(g.Vertical AS TEXT)
FROM tbl_game g
LEFT JOIN tbl_en e ON e.en_id = g.gameid
ORDER BY g.game;" \
| awk -F'|' '{
    printf "[%s]\n",        $1
    printf "display_name=%s\n", $2
    printf "suffix=%s\n",   $3
    printf "release_date=%s\n", $4
    printf "players=%s\n",  $5
    printf "class_type=%s\n", $6
    printf "game_type=%s\n", $7
    printf "hard=%s\n",     $8
    printf "save=%s\n",     $9
    printf "timer=%s\n",    $10
    printf "about=\"%s\"\n", $11
    printf "controls=\"%s\"\n", $12
    printf "vertical=%s\n\n", $13
}' >> "$OUT"

ENTRIES=$(grep -c '^\[' "$OUT" 2>/dev/null || echo 0)
echo "gen_games_ini: wrote $ENTRIES entries to $OUT"
