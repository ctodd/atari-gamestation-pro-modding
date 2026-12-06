# Display Container — Command Cheatsheet

## Connect

| Method | Command / URL |
|---|---|
| Browser (noVNC, recommended) | http://localhost:6080/vnc.html — no password |
| macOS Screen Sharing | Finder → Go → Connect to Server → `vnc://localhost` → password: **agsp** |
| Any VNC client (TigerVNC, RealVNC) | `localhost:5900` → password: **agsp** |
| Second terminal in running container | `docker exec -it agsp-display bash` |

> **Password note:** `agsp` is a fixed local dev password — purely so macOS Screen Sharing works. It has no security value. Override with `VNC_PASSWORD=yourpass make display` if desired.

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

```bash
# 2600 — Stella file browser (pick any .a26)
stella

# 2600 — launch a specific ROM in Stella
stella firmware/v1.30/data/Games/Atari_Games/Atari\ 2600/Adventure.a26

# 2600 — via RetroArch + stella2014 core (matches AGSP device)
retroarch -L /usr/lib/aarch64-linux-gnu/libretro/stella2014_libretro.so \
  firmware/v1.30/data/Games/Atari_Games/Atari\ 2600/Adventure.a26

# 7800 — via RetroArch + prosystem core (matches AGSP device)
retroarch -L /usr/lib/aarch64-linux-gnu/libretro/prosystem_libretro.so \
  firmware/v1.30/data/Games/Atari_Games/Atari\ 7800/Asteroids.a78

# AGSP game selector (file picker → RetroArch, correct core auto-selected)
agsp-launch

# Launch RetroArch menu (browse content, download cores, manage playlists)
retroarch
```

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

**macOS Screen Sharing** handles clipboard transparently — copy/paste just works once connected.

**noVNC (browser)** — clipboard works but requires a compatible browser:
- **Chrome or Firefox on localhost**: works
- **Safari**: blocks clipboard API even on localhost — use Chrome instead

**To paste INTO the VNC session via noVNC:**
1. Copy text on your Mac (Cmd+C)
2. Click the **clipboard icon** in the noVNC left sidebar drawer
3. The textarea shows what's in your Mac clipboard
4. If not auto-synced: paste manually into the textarea (Cmd+V), then noVNC sends it
5. In xterm: right-click → Paste, or **Ctrl+Shift+V**

**To copy FROM the VNC session to your Mac via noVNC:**
1. Select text in xterm (highlight with mouse)
2. Open the clipboard panel — the selected text should appear there
3. Copy it from the textarea (Cmd+C)

**Easiest clipboard workflow:** use macOS Screen Sharing (`vnc://localhost`, password: `agsp`) — standard copy/paste works with no sidebar.

**Command-line clipboard inside the container:**
```bash
echo "some text" | xclip -selection clipboard   # copy to clipboard
xclip -selection clipboard -o                   # paste from clipboard
xdotool type "text to type into focused window"
```

---

| Problem | Fix |
|---|---|
| Black VNC screen | An xterm should auto-launch; right-click for Openbox menu. If still black: `docker exec agsp-display bash -c "DISPLAY=:99 xterm &"` |
| `XDG_RUNTIME_DIR not set` | start-display.sh sets this; rebuild with `make build-display` to pick up the fix |
| `XFree86-VidModeExtension missing` | Harmless — Xvfb doesn't expose this deprecated extension; RetroArch still runs |
| `xdg-screensaver: not found` | Harmless — now suppressed by installing `xdg-utils` in the image |
| RetroArch can't find core | Copy core to `/workspace/cores/` or install via Online Updater |
| `x11vnc: unrecognized option -clipboard` | Old image baked the wrong script. Run `make rebuild-display` (forces `--no-cache`) then `make display`. |
| Cores lost after restart | Use `/workspace/cores/` — host-persisted. Cores in `~/.config/retroarch/cores/` are lost. |
