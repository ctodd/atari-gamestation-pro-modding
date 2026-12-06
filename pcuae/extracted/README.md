# pcuae/extracted — PCUAE Extracted Content

This directory holds the files extracted from the PCUAE archive(s).

**Not tracked in git** — PCUAE license: *"free for non-commercial use, NOT to SELL"*;
binary redistribution is not permitted.

## How to populate

Run the `unrar` commands documented in `pcuae/README.md`. The general form is:

```sh
unrar x -y pcuae/<archive>.exe pcuae/extracted/
```

See `pcuae/README.md` for the exact filenames and any multi-part extraction steps.

## Key subdirectories once extracted

| Directory | Description |
|-----------|-------------|
| `boot-files/` | `yaft` terminal binary + supporting scripts |
| `pcuae-main/` | AGSP libretro cores, kernel modules (note: built for a different kernel version — may not load) |
| `pcuae-part2/` | Additional RetroArch cores |

## Notes

The kernel modules in `pcuae-main/` target a different kernel version than the
one shipped with the AGSP firmware. Build custom modules from source instead —
see `firmware/kernel-src/README.md` and `docs/usb-and-networking.md`.
