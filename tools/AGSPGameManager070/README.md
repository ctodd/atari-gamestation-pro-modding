# tools/AGSPGameManager070 — GSP Games Manager v0.70

This directory holds the extracted files from `tools/AGSPGameManager070.exe`
(a self-extracting Windows installer).

**Not tracked in git** — closed-source Windows .NET application.

## How to populate

```sh
7z x tools/AGSPGameManager070.exe -otools/AGSPGameManager070
```

Download the original `.exe` from the AtariAge forum thread:
<https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/>

## Key executable

`_Install/1/GSPgames.exe` — the main GUI application.

**Requirements:** Windows + .NET 8 runtime.

## macOS / Linux alternative

On macOS or Linux you don't need the GUI app. Use the `sqlite3` CLI to read
and edit `games.db` directly — see `docs/windows-vs-macos.md` for the full
workflow including SQL snippets for common tasks.
