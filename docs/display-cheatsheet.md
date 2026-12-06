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

> **Audio:** the container has no audio hardware. Games run silently. `SDL_AUDIODRIVER=dummy` and `audio_driver = "sdl2"` are set automatically — no ALSA errors, correct game speed (core's native rate).

> **RetroArch scanner:** do not use "Scan Directory" or "Scan File" in the RGUI menu. RetroArch 1.7.3 segfaults or hangs without error when scanning. Launch games directly instead.

```bash
# 2600 — Stella (opens in games directory by default)
stella

# Launch any game with the correct core auto-selected by extension
agsp-launch

# 2600 — RetroArch direct launch (bypasses scanner entirely)
retroarch -L /workspace/cores/arm64/stella2014_libretro.so \
  firmware/v1.30/data/Games/Atari_Games/Atari\ 2600/Adventure.a26

# 7800 — RetroArch direct launch
retroarch -L /workspace/cores/arm64/prosystem_libretro.so \
  firmware/v1.30/data/Games/Atari_Games/Atari\ 7800/Asteroids.a78

# Open RetroArch menu (use Load Content → navigate to ROM manually — do NOT use Scan)
retroarch
```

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

| AGSP action | RetroArch key | Stella key | Notes |
|---|---|---|---|
| Joystick up/down/left/right | Arrow keys | Arrow keys | |
| Fire / A button | X | Space | Main fire for most games |
| B button (7800 right fire) | Z | — | 7800 uses both fire buttons |
| Start (console button) | Enter | — | |
| Select / Game Select | Right Shift | F3 (cycle variations) | |
| Reset / Game Reset | — | F4 | |
| RetroArch overlay menu | F1 | — | Enter this to change cores, save states |
| **Exit RetroArch** | **Escape** | — | **Always works — use this if stuck** |

**Space bar** was previously bound to "fast-forward toggle" in RetroArch. It is now unbound — Space reaches the game core as button input.

### Atari 7800 controls (Asteroids, etc.)

The 7800 has two independent fire buttons on each joystick, plus console buttons (Pause, Reset). ProSystem core mapping:

| 7800 button | RetroArch key |
|---|---|
| Left fire (button 1) | X |
| Right fire (button 2) | Z |
| Joystick | Arrow keys |
| Pause (console) | Enter |
| Reset (console) | Right Shift |

For Asteroids 7800: fire = X (left fire), hyperspace = Z (right fire), thrust = Up arrow, rotate = Left/Right arrows. The game starts when you press a fire button, not the console Start.

### Atari 2600 controls

For Asteroids 2600: some versions require specific button presses to show the ship. If the ship is invisible, try pressing F3 (Game Select) to cycle to a different variation, then F4 (Reset). The stella2014 libretro core (from 2014) has known compatibility gaps; use the native Stella app (`stella game.a26` from the terminal) for the most accurate 2600 emulation.

### If agsp-launch or RetroArch appears frozen

Press **Escape** to exit RetroArch at any time. If the xterm running agsp-launch is unresponsive:
- Press `Ctrl+C` in the xterm to kill the process
- Or open a new terminal (right-click desktop → New Terminal) and run `pkill retroarch`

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

1. TigerVNC Preferences → Security (or Connection) → enable **"Accept clipboard from server"** and **"Send clipboard to server"**
2. Copy something on your Mac (`Cmd+C`) — TigerVNC sends it to the VNC server automatically
3. In xterm, paste with **`Cmd+V`** — TigerVNC intercepts this on macOS and injects the clipboard
4. To copy FROM xterm: select text with the mouse → immediately on your Mac clipboard

> Mac keyboards have no Insert key, so the X11 `Shift+Insert` shortcut does not apply here.  
> Right-click in xterm shows the xterm option menu (Scroll, Main, Ptr) — that is normal X11 behaviour, not a paste action.

**noVNC (browser)** — works in Chrome or Firefox; Safari blocks clipboard API on localhost:
1. Copy text on your Mac (`Cmd+C`)
2. Left sidebar → clipboard icon → paste into the textarea (`Cmd+V`) if not auto-filled
3. In xterm: Cmd+V via TigerVNC mapping

**Command-line clipboard inside the container:**
```bash
xclip -selection clipboard -o          # see what's currently on the clipboard
echo "text" | xclip -selection clipboard    # put text on the clipboard
xdotool type "text to inject into focused window"
```

---

## Window manager (Openbox)

The display container runs **Openbox**. It provides window titlebars, move/resize, and a right-click desktop menu.

**Right-click the desktop** for the menu: New Terminal, Stella, RetroArch, AGSP Game Launcher.

**Lost focus / beeping:** click any window's titlebar to give it focus. If nothing is visible, right-click the desktop → New Terminal.

Openbox has no taskbar — windows that scroll off screen are still there. Drag their titlebars back, or close and reopen via the right-click menu.

---

| Problem | Fix |
|---|---|
| Black VNC screen | An xterm should auto-launch; right-click for Openbox menu. If still black: `docker exec agsp-display bash -c "DISPLAY=:99 xterm &"` |
| `XDG_RUNTIME_DIR not set` | start-display.sh sets this; rebuild with `make build-display` to pick up the fix |
| `XFree86-VidModeExtension missing` | Harmless — Xvfb doesn't expose this deprecated extension; RetroArch still runs |
| `xdg-screensaver: not found` | Harmless — now suppressed by installing `xdg-utils` in the image |
| RetroArch can't find core | Copy core to `/workspace/cores/arm64/` or install via Online Updater |
| `Container already running` | `docker rm -f agsp-display` then `make display` |
| `x11vnc: unrecognized option -clipboard` | Old image. Run `make rebuild-display` then `make display`. |
| Games run too fast | `SDL_AUDIODRIVER` not set. Open a fresh terminal: `echo $SDL_AUDIODRIVER` should print `dummy`. If blank, run `make rebuild-display`. |
| RetroArch segfaults or hangs silently | Do not use Scan Directory / Scan File in the RGUI menu — RetroArch 1.7.3 segfaults on this path. Launch games with `retroarch -L core.so rom` or `agsp-launch` instead. |
| RetroArch appears frozen | Press **Escape** to exit. If unresponsive: open a new terminal and run `pkill retroarch`. |
| Pasting in xterm — bell sound | `Cmd+V` sends terminal escape `^V`. Enable TigerVNC bidirectional clipboard in Preferences first. |
| Typing produces beeps, nothing appears | Keyboard focus is on the openbox desktop. Right-click desktop → New Terminal. |
| xterm overflows display | Old geometry (190×50). Right-click desktop → New Terminal opens the correct size (150×38). |
| No right-click menu on desktop | Old image without openbox menu.xml. Run `make rebuild-display`. |
| Cores lost after restart | Use `/workspace/cores/arm64/` — host-persisted. Cores in `~/.config/retroarch/cores/` are lost on container removal. |
