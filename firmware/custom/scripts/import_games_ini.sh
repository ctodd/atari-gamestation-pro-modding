#!/bin/sh
# ─────────────────────────────────────────────────────────────────────────────
# import_games_ini.sh — import /data/games.ini back into /data/games.db
#
# Called by startup.sh when games.ini contains update_db=1.
# Can also be run standalone to push manual ini edits into the database.
#
# Usage:
#   import_games_ini.sh [--db <path>] [--ini <path>]
#
# Defaults:
#   --db   /data/games.db
#   --ini  /data/games.ini
#
# ─────────────────────────────────────────────────────────────────────────────
# SCHEMA STATUS: PLACEHOLDER — requires rootfs analysis
# ─────────────────────────────────────────────────────────────────────────────
#
# The exact table and column names in games.db are unknown until `make
# firmware-extract-rootfs` is run and the SQLite schema is inspected.
# See gen_games_ini.sh for the full TODO checklist and column mapping table.
#
# Until the schema is confirmed this script will exit with a "table not found"
# error (line marked TODO below), which is intentional and safe — it will not
# corrupt the database.
#
# Import strategy:
#   1. Begin a transaction.
#   2. Truncate the main game table (DELETE FROM tbl_game).
#   3. For each [Section] in games.ini, INSERT one row.
#   4. Commit. On any error: ROLLBACK.
#
# The runtime-only tables (GameInfo, History, History_BG) are NOT touched.
# Those track favorites and play history and must be preserved.
# ─────────────────────────────────────────────────────────────────────────────

set -e

GAMES_DB="/data/games.db"
GAMES_INI="/data/games.ini"

while [ "$#" -gt 0 ]; do
    case "$1" in
        --db)  GAMES_DB="$2";  shift 2 ;;
        --ini) GAMES_INI="$2"; shift 2 ;;
        *)     printf 'unknown argument: %s\n' "$1" >&2; exit 1 ;;
    esac
done

if [ ! -f "$GAMES_DB" ]; then
    printf 'import_games_ini: %s not found\n' "$GAMES_DB" >&2
    exit 1
fi

if [ ! -f "$GAMES_INI" ]; then
    printf 'import_games_ini: %s not found\n' "$GAMES_INI" >&2
    exit 1
fi

if ! command -v sqlite3 > /dev/null 2>&1; then
    printf 'import_games_ini: sqlite3 not found\n' >&2
    exit 1
fi

# ── TODO: replace the table name and INSERT columns below ────────────────────
#
# Step 1: extract rootfs
#   make firmware-extract-rootfs
#
# Step 2: inspect schema
#   sqlite3 firmware/v1.30/squashfs-root/data/games.db .schema
#
# Step 3: update GAME_TABLE and the INSERT statement in the awk script below.

GAME_TABLE="tbl_game"   # TODO: verify after rootfs analysis

_tables=$(sqlite3 "$GAMES_DB" ".tables" 2>/dev/null) || {
    printf 'import_games_ini: cannot open %s\n' "$GAMES_DB" >&2
    exit 1
}

case "$_tables" in
    *"$GAME_TABLE"*)
        : # table found, proceed
        ;;
    *)
        printf 'import_games_ini: table "%s" not found in %s\n' \
            "$GAME_TABLE" "$GAMES_DB" >&2
        printf '  Tables present: %s\n' "$_tables" >&2
        printf '  TODO: update GAME_TABLE in %s after rootfs analysis\n' \
            "$0" >&2
        exit 1
        ;;
esac
unset _tables

# ── Back up the database before making any changes ───────────────────────────

BACKUP="${GAMES_DB}.bak"
cp "$GAMES_DB" "$BACKUP" || {
    printf 'import_games_ini: cannot write backup %s\n' "$BACKUP" >&2
    exit 1
}
printf 'import_games_ini: backup written to %s\n' "$BACKUP"

# ── Parse games.ini and build a SQL transaction with awk ──────────────────────
#
# The awk script reads INI sections line by line:
#   - Lines starting with '[' open a new section and flush the previous one.
#   - key=value lines inside a section are accumulated.
#   - At EOF, the last section is flushed.
#
# Output is a single SQL file: BEGIN, DELETE, N× INSERT, COMMIT.
#
# Field order in the INSERT must match the SELECT in gen_games_ini.sh.
# TODO: once the real column names are known, update both scripts together.

SQL_TMP="/tmp/import_games_$$.sql"

awk -F'=' '
    # Escape single quotes for SQL safety.
    function sq(s,   r) {
        r = s
        gsub(/'"'"'/, "'"'"''"'"'", r)
        return r
    }

    # Flush the current section as an INSERT statement.
    function flush(   cols, vals) {
        if (section == "") return
        if (section ~ /^\[/) return   # skip the preamble pseudo-section

        # TODO: replace column names and INSERT structure once schema is known.
        # Current column order matches the assumed tbl_game schema.
        printf "INSERT INTO %s\n", table
        printf "    (Name, display_name, suffix, class_type, game_type,\n"
        printf "     timer, about, controls, players, save, vertical)\n"
        printf "VALUES\n"
        printf "    ('"'"'%s'"'"', '"'"'%s'"'"', '"'"'%s'"'"', %s, %s,\n",
            sq(section), sq(fields["display_name"]),
            sq(fields["suffix"]),
            (fields["class_type"] ~ /^[0-9]+$/ ? fields["class_type"] : "1"),
            (fields["game_type"]  ~ /^[0-9]+$/ ? fields["game_type"]  : "0")
        printf "     '"'"'%s'"'"', '"'"'%s'"'"', '"'"'%s'"'"', %s, %s, %s);\n",
            sq(fields["timer"]),    sq(fields["about"]),
            sq(fields["controls"]),
            (fields["players"]  ~ /^[0-9]+$/ ? fields["players"]  : "1"),
            (fields["save"]     ~ /^[0-9]+$/ ? fields["save"]     : "0"),
            (fields["vertical"] ~ /^[0-9]+$/ ? fields["vertical"] : "0")

        # Clear fields for the next section.
        delete fields
    }

    BEGIN {
        table   = ENVIRON["GAME_TABLE"]
        section = ""
        # Emit the transaction header.
        print "BEGIN TRANSACTION;"
        print ""
        # Truncate the game table. Runtime tables are intentionally untouched.
        printf "DELETE FROM %s;\n\n", table
    }

    # Skip blank lines and comments.
    /^[[:space:]]*$/ { next }
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*;/ { next }

    # Skip the preamble (update_db key before any section header).
    /^[Uu]pdate_db/ { next }

    # Section header.
    /^\[/ {
        flush()
        # Strip surrounding brackets.
        section = $0
        gsub(/^\[|\].*$/, "", section)
        next
    }

    # key=value pair inside a section.
    section != "" && /=/ {
        key = $1
        # Value is everything after the first '=', re-joining with the
        # original separator in case the value itself contains '='.
        val = substr($0, index($0, "=") + 1)
        # Trim leading/trailing whitespace from both.
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", key)
        gsub(/^[[:space:]]+|[[:space:]]+$/, "", val)
        fields[key] = val
        next
    }

    END {
        flush()
        print ""
        print "COMMIT;"
    }
' "$GAMES_INI" > "$SQL_TMP"

# ── Run the transaction ───────────────────────────────────────────────────────

printf 'import_games_ini: running import (%d SQL bytes)\n' \
    "$(wc -c < "$SQL_TMP")"

if sqlite3 "$GAMES_DB" < "$SQL_TMP"; then
    printf 'import_games_ini: import complete\n'
    rm -f "$SQL_TMP"
else
    _rc=$?
    printf 'import_games_ini: ERROR — sqlite3 failed (exit %d)\n' "$_rc" >&2
    printf '  Restoring backup from %s\n' "$BACKUP" >&2
    cp "$BACKUP" "$GAMES_DB"
    rm -f "$SQL_TMP"
    exit "$_rc"
fi

# Keep the backup for one cycle; it will be overwritten on the next import.
printf 'import_games_ini: backup preserved at %s\n' "$BACKUP"
