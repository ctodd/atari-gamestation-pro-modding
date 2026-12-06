# Display Container — Command Cheatsheet

## Connect

| Method | Command / URL |
|---|---|
| Browser (noVNC, recommended) | http://localhost:6080/vnc.html — no password |
| macOS Screen Sharing | Finder → Go → Connect to Server → `vnc://localhost` → enter the password shown in `make display` output |
| TigerVNC Viewer (best clipboard) | `localhost:5900` → password shown in `make display` output |
| Second terminal in running container | `docker exec -it agsp-display bash` |

> **VNC password** is generated randomly at every container start and shown in the startup banner. It is never stored in the git repository. Override it: `VNC_PASSWORD=mypass make display`.

> **Best clipboard on macOS:** Install TigerVNC Viewer (`make install-vnc`). macOS Screen Sharing clipboard syncs inconsistently with x11vnc. TigerVNC handles bidirectional clipboard transparently.

---

## Start / stop

```bash
make display            # start (read-write, full workspace)
make display-safe       # start (firmware/ pcuae/ tools/ read-only)
docker stop agsp-display   # stop the container
docker rm agsp-display     # remove stopped container
```

After `docker stop` the container is gone. `make display` creates a fresh one. The `cores/` directory on your host persists between restarts.

---

## Run games in VNC

> **Audio:** the container has no audio hardware. Games run silently. `SDL_AUDIODRIVER=dummy` and `audio_driver = "null"` are set automatically — no ALSA errors, correct game speed (60 fps cap).

```bash
# 2600 — Stella file browser (pick any .a26)
stella

# 2600 — launch a specific ROM in Stella
stella firmware/v1.30/data/Games/Atari_Games/Atari\ 2600/Adventure.a26

# 2600 — via RetroArch + stella2014 core (matches AGSP device)
retroarch -L /workspace/cores/arm64/stella2014_libretro.so \
  firmware/v1.30/data/Games/Atari_Games/Atari\ 2600/Adventure.a26

# 7800 — via RetroArch + prosystem core (matches AGSP device)
retroarch -L /workspace/cores/arm64/prosystem_libretro.so \
  firmware/v1.30/data/Games/Atari_Games/Atari\ 7800/Asteroids.a78

# AGSP game selector (file picker → RetroArch, correct core auto-selected)
agsp-launch

# Launch RetroArch menu (browse content, download cores, manage playlists)
retroarch
```

---

## Controller keyboard mappings

The AGSP's physical joystick maps to these keys in RetroArch and Stella:

| AGSP action | RetroArch key | Stella key |
|---|---|---|
| Joystick up/down/left/right | Arrow keys | Arrow keys |
| Fire / A button | X | Space |
| B button | Z | — |
| Start | Enter | — |
| Select / Game Select | Right Shift | F3 (cycle game variations) |
| Reset / Game Reset | — | F4 |
| RetroArch overlay menu | F1 | — |
| Save state | F2 | — |
| Load state | F4 | — |

**Before a game starts on the AGSP:** the MiniGUI frontend shows a game info screen. You press a button to dismiss it and start. In the display container there is no frontend — games start immediately when you launch them via RetroArch or Stella.

**Selecting game variations (Atari 2600):** many 2600 games have multiple built-in variations. Use:
- **Stella**: F3 to cycle through game variations, F4 to reset/start
- **RetroArch**: Right Shift (Select) cycles games, Enter (Start) resets

---

## Cores

```bash
# List installed cores
ls /usr/lib/aarch64-linux-gnu/libretro/   # baked into image
ls /workspace/cores/                       # your extra cores (persisted on host)

# Add a core (persists across container restarts):
cp mycore_libretro.so /workspace/cores/

# Download from libretro buildbot (aarch64):
curl -L "https://buildbot.libretro.com/nightly/linux/aarch64/latest/CORENAME_libretro.so.zip" \
     | unzip -d /workspace/cores/ -

# Download via RetroArch Online Updater (GUI):
# retroarch → Online Updater → Core Downloader
# Note: RetroArch downloads to its own dir; copy to /workspace/cores/ to persist:
cp ~/.config/retroarch/cores/*.so /workspace/cores/

# Cores pre-installed in the image:
#   stella2014_libretro.so    — Atari 2600 (matches AGSP)
#   prosystem_libretro.so     — Atari 7800 (matches AGSP)
```

---

## Build and test cross-compiled binaries

```bash
# From the host (Makefile runs in container):
make cross-c SRC=src/main.c OUT=src/main.elf

# Then inside the display container (runs natively — no QEMU):
docker exec -it agsp-display bash
./src/main.elf

# Test a cross-compiled SDL2 app (uses virtual display):
DISPLAY=:99 ./src/main.elf

# Build a 2600 ROM and test immediately:
make rom-2600 SRC=src/hello/hello.bas
# → produces hello.bin; in the container:
stella /workspace/src/hello/hello.bin
```

---

## Open extra windows in VNC

```bash
# New terminal window (appears in VNC)
DISPLAY=:99 xterm &

# File manager
DISPLAY=:99 xterm -e "ls -la /workspace/firmware/v1.30/data/Games" &

# Desktop right-click → Openbox menu → Xterm
```

---

## RetroArch config

RetroArch writes its config to `~/.config/retroarch/retroarch.cfg` on first launch. The start-display script seeds a minimal config:

```
libretro_directory = "/workspace/cores:/usr/lib/aarch64-linux-gnu/libretro/"
content_directory  = "/workspace/firmware/v1.30/data/Games"
video_driver       = "sdl2"
menu_driver        = "rgui"
```

Edit `~/.config/retroarch/retroarch.cfg` inside the container to change settings. This resets on `docker rm` — copy the file to `/workspace/` if you want to preserve it.

---

## Workspace mount — what can be modified

| Path | Default mode | Explanation |
|---|---|---|
| `src/` | read-write | Your game/tool source code — freely editable |
| `firmware/build/` | read-write | Build outputs — written here by `make` targets |
| `docs/` | read-write | Documentation |
| `firmware/v1.30/` | read-write (`make display`) or **r/o** (`make display-safe`) | Contains the original firmware image — protect with `display-safe` |
| `pcuae/` | read-write or **r/o** | PCUAE extracted files — protect with `display-safe` |
| `cores/` | read-write | Extra RetroArch cores — always writable so you can add cores |

The container runs as root. `make display-safe` is the safer default for interactive VNC sessions where you're less likely to need write access to the firmware.

## Copy/paste with the VNC clipboard

**TigerVNC Viewer** (`make install-vnc`):
- Clipboard syncs automatically in both directions
- **Paste INTO xterm:** `Shift+Insert` — this is the standard X11 paste shortcut
- `Cmd+V` sends a literal `^V` to the terminal (you'll hear a bell, nothing pastes)
- Right-click anywhere in xterm → Paste also works
- **Copy FROM xterm:** select text with mouse → available on macOS clipboard immediately

**macOS Screen Sharing** (`Finder → Go → Connect to Server → vnc://localhost`):
- Password shown in `make display` output
- Clipboard sync is unreliable with x11vnc — TigerVNC is the better choice

**noVNC (browser)** — works in Chrome or Firefox; Safari blocks clipboard API on localhost:
1. Copy text on your Mac (`Cmd+C`)
2. Left sidebar → clipboard icon → the textarea shows your clipboard
3. If not auto-synced: paste into the textarea (`Cmd+V`)
4. In xterm: `Shift+Insert` or right-click → Paste

**Command-line clipboard inside the container:**
```bash
echo "some text" | xclip -selection clipboard   # copy to clipboard
xclip -selection clipboard -o                   # paste from clipboard
xdotool type "text to type into focused window" # type into focused window
```

---

| Problem | Fix |
|---|---|
| Black VNC screen | An xterm should auto-launch; right-click for Openbox menu. If still black: `docker exec agsp-display bash -c "DISPLAY=:99 xterm &"` |
| `XDG_RUNTIME_DIR not set` | start-display.sh sets this; rebuild with `make build-display` to pick up the fix |
| `XFree86-VidModeExtension missing` | Harmless — Xvfb doesn't expose this deprecated extension; RetroArch still runs |
| `xdg-screensaver: not found` | Harmless — now suppressed by installing `xdg-utils` in the image |
| RetroArch can't find core | Copy core to `/workspace/cores/` or install via Online Updater |
| `Container already running` | `docker rm -f agsp-display` then `make display` |
| `x11vnc: unrecognized option -clipboard` | Old image baked the wrong script. Run `make rebuild-display` (forces `--no-cache`) then `make display`. |
| Games run too fast | Caused by `audio_driver = "null"`. Use `audio_driver = "sdl2"` with `SDL_AUDIODRIVER=dummy` and `audio_sync = "true"`. Delete `~/.config/retroarch/retroarch.cfg` in the container to regenerate from start-display.sh defaults. |
| Pasting in xterm plays a bell sound | You pressed `Cmd+V` which sends `^V`. Use `Shift+Insert` or right-click → Paste instead. |
| Cores lost after restart | Use `/workspace/cores/` — host-persisted. Cores in `~/.config/retroarch/cores/` are lost. |
