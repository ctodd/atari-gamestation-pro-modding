# AGSP Game Development Guide

This guide covers building, testing, and deploying games for the Atari Gamestation Pro. Two distinct paths exist: libretro core development (C, the approach used for Hero Smash) and classic ROM development (batari Basic / 7800basic). Both toolchains are pre-installed in the dev container.

For rendering, flicker, and audio specifics relevant to libretro cores at 1280×720, see `docs/hero-smash-dev-notes.md`. For the working example implementation see `src/hero-smash/`.

---

## Hardware constraints

Every decision flows from these numbers:

| Constraint | Value |
|---|---|
| CPU | 2× Cortex-A7 @ 1.0 GHz — no hardware sprites, no 2D blitter |
| GPU | Mali-400 MP1 — present, but the libretro pipeline does not use it |
| RAM | 256 MB DDR3 — RetroArch + your core combined |
| Display | 1280×720 (720p), DRM/KMS direct, no X11 |
| SDL version | SDL2 2.0.7 — present on device for standalone apps |
| libc | glibc ~2.23 — link against ≤ 2.24 for compatibility |
| Audio | ALSA via SDL2 2.0.7 |
| Input | Two USB HID joypads (2.4 GHz wireless, presented as `/dev/input/js*`) |

The CPU is the binding constraint. Rendering is software-only. At 1280×720×16 bpp, writing every pixel once per frame consumes ~105 MB/s of memory bandwidth — roughly one quarter of the A7's practical memory throughput. Leave headroom.

---

## Known bugs and fixes

This section records bugs caught during development that every new core should avoid.

### Bug 1 — Wrong symbol name: `retro_get_av_info` vs `retro_get_system_av_info`

RetroArch calls `dlsym()` for every required libretro symbol by exact name. The function that declares your resolution and frame rate is `retro_get_system_av_info`, not `retro_get_av_info`. Getting this wrong produces:

```
[ERROR] Failed to load symbol: "retro_get_system_av_info"
[ERROR] Fatal error received in: "init_libretro_sym()"
```

Always check `/usr/local/include/libretro.h` for exact names rather than guessing. Use `nm -D yourcore.so | grep retro_` to audit all exported symbols before testing.

### Bug 2 — Missing `retro_set_controller_port_device`

This symbol is required even if your game doesn't support controller type switching. RetroArch will fail to load the core without it. The minimal stub:

```c
void retro_set_controller_port_device(unsigned port, unsigned device)
    { (void)port; (void)device; }
```

The full required symbol list (25 exports) is in `/usr/local/include/libretro.h`. Grep for `RETRO_API` and implement every one.

### Bug 3 — Wrong architecture in `cores/arm64/`

The display container's RetroArch is an aarch64 binary. It cannot `dlopen` an ARMv7 32-bit `.so`. A 64-bit process can exec 32-bit ARM programs (Linux AArch32 compat) but cannot dlopen a mismatched shared library — that is a linker-level restriction, not an emulation boundary.

Build the arm64 core with `make hero-smash-display` (or `make display` inside `src/hero-smash/`). Copy `hero_smash_libretro_arm64.so`, not `hero_smash_libretro.so`, to `cores/arm64/`.

Confirm the architecture before copying:

```bash
file src/hero-smash/hero_smash_libretro_arm64.so
# → ELF 64-bit LSB shared object, ARM aarch64 ...  ✓

file src/hero-smash/hero_smash_libretro.so
# → ELF 32-bit LSB shared object, ARM ...          ← device only
```

### Bug 4 — Title screen bypassed: `game_init()` in `retro_load_game()`

RetroArch calls `retro_init()` then `retro_load_game()`. If `retro_load_game()` calls your game initialization function (which sets game state to PLAY), the title screen is completely skipped — the user lands directly in the game with no instructions or controls shown.

The correct init sequence:

| Function | Responsibility |
|---|---|
| `retro_init()` | Initialize the framebuffer, set `gstate = GSTATE_TITLE`, call `map_init()` |
| `retro_load_game()` | Declare pixel format only — `RETRO_ENVIRONMENT_SET_PIXEL_FORMAT` |
| `retro_run()` title handler | Call `game_init()` when the player presses start |

```c
bool retro_load_game(const struct retro_game_info *info) {
    (void)info;
    enum retro_pixel_format fmt = RETRO_PIXEL_FORMAT_RGB565;
    if (!environ_cb(RETRO_ENVIRONMENT_SET_PIXEL_FORMAT, &fmt)) return false;
    /* DO NOT call game_init() here. retro_init() already set GSTATE_TITLE.
     * Calling game_init() sets GSTATE_PLAY, skipping the title screen. */
    return true;
}
```

### Bug 5 — Sprites invisible at 1280×720

A 20×28 pixel sprite is 1.5% of screen width at 1280×720. It is effectively invisible at normal viewing distance. Minimum recommended sizes:

| Element | Minimum size |
|---|---|
| Player character | 36×52 px |
| Projectile / drink | 16×18 px |
| HUD text | scale=2 (16×16 px per character) |
| Title text | scale=4 (32×32 px per character) |

Add a team-colour solid background rectangle behind each character sprite. It is drawn first so character detail layers on top — the team colour shows through visual gaps, and guarantees the player is a large readable block at any display scale:

```c
/* Drawn FIRST — all character rectangles layer on top */
fb_rect(x, y, PLAYER_W, PLAYER_H, body_color);
/* ... then head, eyes, arms, legs ... */
```

### Bug 6 — Content cropped: RetroArch opens in windowed mode

RetroArch 1.7.3 defaults to windowed mode. The Openbox window manager adds a titlebar (~25 px) which shifts and clips the framebuffer content. Title text near the top (y < 200) or bottom (y > 650) may be hidden.

**Fix: always launch with `--fullscreen`**

```bash
retroarch --fullscreen -L /workspace/cores/arm64/hero_smash_libretro.so
```

Fullscreen fills the entire Xvfb display at 1:1 pixel mapping, with no titlebar. Without `--fullscreen`, expect ~25–200 px cropped from the top.

**Safe zone for content**: keep all text, sprites, and indicators between y=200 and y=620 to survive overscan, windowed titlebar, and TV edge clipping. The title screen "HERO SMASH" text is placed at y=250 and y=322 to stay inside this zone.

### Bug 7 — Players at screen edges hidden by aspect-ratio padding

When RetroArch applies aspect-ratio correction or when a TV applies overscan, the leftmost and rightmost ~100–130 px of the framebuffer may be black or clipped. Players starting at x=100 or x=1150 (close to the edges of a 1280px-wide frame) fall into this region.

**Fix: start players at x=220 (P1) and x=1024 (P2)** — well inside the safe centre zone.

For the same reason, avoid placing any critical gameplay element within 100 px of any screen edge. The TV safe area for 1280×720 is approximately x=128–1152, y=72–648 (10% margin all around).

### Single-player AI: difficulty tiers

Hero Smash supports 1P vs CPU mode. The AI is selected after choosing "1 PLAYER" on the mode select screen.

| Screen label | Enum | Behaviour |
|---|---|---|
| Casual Sipper | SKILL_UGL | Thinks every 14 frames, 22% throw chance, wanders 39% of the time |
| Community Builder | SKILL_CB | Thinks every 7 frames, 55% throw chance, wanders 20% |
| Hero | SKILL_HERO | Thinks every 2 frames, 82% throw chance, wanders 6% |

The AI re-evaluates direction every `think_rate` frames. Between decisions it continues the last direction — this gives it natural movement commitment rather than pixel-perfect tracking. Drunk perturbation (`apply_drunk_to_input`) applies to the AI exactly as it does to a human player; a highly drunk CPU is just as chaotic.

The AI is controlled via `ai_update()`, called in `retro_run()` after `process_input()`. It calls `try_throw()` — the same shared function used by the human player — so throw physics are identical.

### Celebration dance and position reset

When a player is smashed (drunk reaches 100%), the game enters `GSTATE_CELEBRATE` for `CELEBRATE_DURATION` (150) frames instead of going directly back to play. During this:
- The scoring player dances in place (`draw_player_dance()`).
- The fallen player stays fallen.
- A "PLAYER X SCORES!" banner appears in the centre.
- After 150 frames, positions reset to starting coordinates and play resumes.
- If the scorer has reached `WIN_SCORE`, the game transitions to `GSTATE_WIN` instead.

This means you should **not** check for a win inside `update_drinks()`. The win check lives in the `GSTATE_CELEBRATE` countdown so it always fires after the full dance.

---

## Approach 1 — libretro core (C)

A libretro core is a shared library (`.so`) that the AGSP's RetroArch instance loads at runtime. RetroArch handles the DRM/KMS video output, ALSA audio, and USB joypad input, calling into your core once per frame via `retro_run()`. This is the most flexible approach and matches how all other AGSP games run.

### File layout

```
src/my-game/
    my_game_libretro.c   # all game code
    Makefile
```

A single-file layout is practical for a simple game. RetroArch requires the shared library filename to match the pattern `name_libretro.so`.

### Minimal API surface

```c
#include <libretro.h>

// Called once at startup
void retro_init(void) { /* initialise game state */ }

// Called once per frame — your game loop
void retro_run(void) {
    input_poll_cb();         // must call this before reading input
    // ... update logic ...
    // ... render into fb[] ...
    video_cb(fb, FB_W, FB_H, FB_W * sizeof(uint16_t));  // exactly once
    audio_batch_cb(audio_buf, SPF);                      // exactly once
}

// Declare resolution, fps, sample rate
void retro_get_av_info(struct retro_system_av_info *info) {
    info->geometry.base_width   = 1280;
    info->geometry.base_height  = 720;
    info->geometry.aspect_ratio = 1280.0f / 720.0f;
    info->timing.fps            = 60.0;
    info->timing.sample_rate    = 44100.0;
}

// If your game needs no ROM file:
void retro_set_environment(retro_environment_t cb) {
    environ_cb = cb;
    bool no_game = true;
    cb(RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME, &no_game);
}
```

The full required API surface (including `retro_serialize`, `retro_cheat_*`, `retro_get_memory_data`, etc.) is documented in `/usr/local/include/libretro.h`. Hero Smash implements them all as stubs — copy that pattern.

### Resolution

**1280×720** is the AGSP's native HDMI output resolution. Declaring it as your core's `base_width`/`base_height` tells RetroArch to use a 1:1 pixel scanout — no scaling, no bilinear filter pass. This is the highest possible fidelity.

If your rendering budget is too tight at 1280×720, declare a lower internal resolution (e.g., 640×360 or 320×240) and RetroArch will scale it up. Integer scaling multiples (2×, 4×) avoid sampling artifacts.

### Pixel format

Prefer `RETRO_PIXEL_FORMAT_RGB565`. Declare it in `retro_load_game()`:

```c
bool retro_load_game(const struct retro_game_info *info) {
    (void)info;
    enum retro_pixel_format fmt = RETRO_PIXEL_FORMAT_RGB565;
    if (!environ_cb(RETRO_ENVIRONMENT_SET_PIXEL_FORMAT, &fmt)) return false;
    game_init();
    return true;
}
```

RGB565 uses 2 bytes per pixel (1.76 MB at 1280×720) versus 4 bytes for XRGB8888 (3.52 MB). The halved bandwidth matters on the A7's shared DDR3 bus.

### Framebuffer

Declare a static global:

```c
static uint16_t fb[1280 * 720];
```

Static means it lives in BSS — zero-initialised at load, no stack pressure, predictable cache behaviour. Never put a multi-megabyte buffer on the stack in a shared library.

Call `video_cb(fb, width, height, pitch)` exactly once per `retro_run()`, after the frame is fully rendered. `pitch` is `width * sizeof(uint16_t)`. See `docs/hero-smash-dev-notes.md` for the full flicker explanation.

### Input

```c
// Poll first
input_poll_cb();

// Read digital joypad for port 0 (Player 1)
int right = input_cb(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_RIGHT);
int fire  = input_cb(0, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_A);

// Port 1 for Player 2
int p2_up = input_cb(1, RETRO_DEVICE_JOYPAD, 0, RETRO_DEVICE_ID_JOYPAD_UP);
```

The AGSP joystick exposes an analog axis via `RETRO_DEVICE_ANALOG` as well (useful for paddle-style input), but digital D-pad is more reliable for all players.

### Audio

RetroArch expects `ceil(sample_rate / fps)` stereo 16-bit sample pairs per `retro_run()` call. At 44100 Hz / 60 fps that is 735 pairs:

```c
#define SPF 735
static int16_t audio_buf[SPF * 2]; // stereo interleaved: L,R,L,R,...

// At the end of retro_run():
audio_batch_cb(audio_buf, SPF);
```

On the display container, `SDL_AUDIODRIVER=dummy` is set as a Docker `ENV`. The audio callback still fires and timing is maintained — games run at the correct frame rate. Fill the buffer with silence or synthesised audio; never skip the call.

### Makefile template

```makefile
SRC     := my_game_libretro.c
OUT_ARM := my_game_libretro.so
OUT_A64 := my_game_libretro_arm64.so

CC_ARM    := arm-linux-gnueabihf-gcc
CC_NATIVE := gcc

CFLAGS    := -std=c99 -O2 -Wall -Wextra -fPIC
ARM_ARCH  := -march=armv7-a -mfpu=neon-vfpv4 -mfloat-abi=hard
A64_ARCH  := -march=armv8-a
INCFLAGS  := -I/usr/local/include
LDFLAGS   := -shared -Wl,--no-undefined
LIBS      := -lm

all: $(OUT_ARM)

$(OUT_ARM): $(SRC)
	$(CC_ARM) $(CFLAGS) $(ARM_ARCH) $(INCFLAGS) $(LDFLAGS) -o $@ $< $(LIBS)
	arm-linux-gnueabihf-strip --strip-unneeded $@

display: $(OUT_A64)

$(OUT_A64): $(SRC)
	$(CC_NATIVE) $(CFLAGS) $(A64_ARCH) $(INCFLAGS) $(LDFLAGS) -o $@ $< $(LIBS)

clean:
	rm -f $(OUT_ARM) $(OUT_A64)
```

Note: `-lm` must come after the source file, not before. The GNU linker is single-pass left-to-right; symbols from `libm` are only pulled in if they were referenced before the library appears on the command line.

---

## Approach 2 — ROM development (batari Basic / 7800basic)

For Atari 2600 and 7800 games targeting the AGSP's stock Stella2014 and ProSystem cores.

### batari Basic (Atari 2600)

batari Basic (bB) is a BASIC-like language that compiles to 6502 assembly via dasm. The WASM-based compiler is pre-installed in the dev container.

```bash
# From the dev container shell:
make rom-2600 SRC=src/my-game/game.bas
# Output: src/my-game/game.bin
```

Project layout expected by the Makefile:

```
src/my-game/
    game.bas
    includes  ->  symlink to /opt/batariBasic/includes
    macro     ->  symlink to /opt/batariBasic/macro
```

Create symlinks once:

```bash
cd src/my-game
ln -s /opt/batariBasic/includes includes
ln -s /opt/batariBasic/macro macro
```

batari Basic resources: randomterrain.com/atari-2600-memories-batari-basic-commands.html

### 7800basic (Atari 7800)

Same pattern, different compiler:

```bash
make rom-7800 SRC=src/my-game/game.bas
# Output: src/my-game/game.a78
```

The `.a78` file needs a valid A78 header for ProSystem to pick the correct mapper. 7800basic generates this automatically for most configurations.

### Compatibility notes

The AGSP runs **stella2014** (not current Stella) and a similarly dated ProSystem build. Some modern bankswitch schemes (DPC+/CDFJ for 2600, POKEY-enhanced 7800 games) may not work. Test in the display container with the same cores the AGSP uses:

```bash
# 2600
retroarch -L /workspace/cores/arm64/stella2014_libretro.so my-game.bin

# 7800
retroarch -L /workspace/cores/arm64/prosystem_libretro.so my-game.a78
```

---

## Build workflow

All `make` commands run in the dev container. The root Makefile forwards to the game's own Makefile.

```bash
# Build ARMv7 libretro core (.so for the physical device)
make hero-smash

# Build arm64 libretro core (.so for the display container)
make hero-smash-display

# Build 2600 ROM
make rom-2600 SRC=src/my-game/game.bas

# Build 7800 ROM
make rom-7800 SRC=src/my-game/game.bas
```

For your own game, add targets to the root Makefile following the same pattern used for `hero-smash`.

---

## Testing in the display container

The display container runs arm64 Linux. It has RetroArch installed with `stella2014` and `prosystem` cores. The workspace is mounted read-write at `/workspace/`.

The RetroArch config in the container searches two core directories:

```
/workspace/cores/arm64/           ← persisted on your host; add cores here
/usr/lib/aarch64-linux-gnu/libretro/   ← baked into the image
```

### Copying your libretro core to the display container

This is a two-step process: build the arm64 binary, then drop it into the host-persisted cores directory.

**Step 1 — build the arm64 core (from the host, runs in dev container)**

```bash
make hero-smash-display
# produces: src/hero-smash/hero_smash_libretro_arm64.so
```

**Step 2 — copy to the cores directory (on the host)**

```bash
cp src/hero-smash/hero_smash_libretro_arm64.so \
   cores/arm64/hero_smash_libretro.so
```

That's it. The file is immediately visible in the display container at `/workspace/cores/arm64/hero_smash_libretro.so`. No container restart needed — the directory is a bind-mounted volume.

**Step 3 — launch the display container (if not already running)**

```bash
make display
```

**Step 4 — run your core in the VNC xterm**

```bash
# --fullscreen fills the full Xvfb display — no titlebar, no content cropping
retroarch --fullscreen -L /workspace/cores/arm64/hero_smash_libretro.so
```

Always use `--fullscreen` when testing at 1280×720. Without it RetroArch opens in a window; the Openbox titlebar (~25 px) eats the top of the display and content above y≈200 is not visible.

### If the display container is already running

You can copy from the host and run from an exec session without stopping anything:

```bash
# On the host — copy the new build
cp src/hero-smash/hero_smash_libretro_arm64.so cores/arm64/hero_smash_libretro.so

# Open a shell in the running container
docker exec -it agsp-display bash

# Inside that shell — launch with correct DISPLAY
retroarch -L /workspace/cores/arm64/hero_smash_libretro.so
```

Or launch directly without attaching a shell:

```bash
docker exec agsp-display bash -c \
  "DISPLAY=:99 retroarch -L /workspace/cores/arm64/hero_smash_libretro.so"
```

The result appears in your VNC window.

### Testing a ROM (2600 / 7800)

```bash
# 2600 — via stella (most accurate for 2600)
stella /workspace/src/my-game/game.bin

# 2600 — via stella2014 core (matches AGSP device exactly)
retroarch -L /workspace/cores/arm64/stella2014_libretro.so \
           /workspace/src/my-game/game.bin

# 7800 — via prosystem core (matches AGSP device)
retroarch -L /workspace/cores/arm64/prosystem_libretro.so \
           /workspace/src/my-game/game.a78
```

### Keyboard controller mappings in the display container

RetroArch maps physical controller buttons to keyboard keys. For Hero Smash (and any other AGSP libretro core) the relevant bindings are:

| Action | Keyboard key | libretro ID | Notes |
|---|---|---|---|
| Move up / down / left / right | Arrow keys | JOYPAD_UP/DOWN/LEFT/RIGHT | |
| Throw drink (button A) | X | RETRO_DEVICE_ID_JOYPAD_A | Primary fire |
| Throw drink (button B) | Z | RETRO_DEVICE_ID_JOYPAD_B | Hero Smash maps throw to both A and B |
| Start / confirm | Enter | JOYPAD_START | Start game from title screen |
| Select | Right Shift | JOYPAD_SELECT | |
| RetroArch overlay menu | F1 | — | Pause, save state, settings |
| Exit RetroArch | Escape | — | Always works |

**"A button" in the game instructions means the AGSP controller's A button, which is the X key on a keyboard.** The title screen shows a keyboard reminder: `KEYBOARD: ARROWS=MOVE  X OR Z=THROW`.

For Player 2 (second controller, port 1), RetroArch needs a second set of bindings. By default RetroArch only reads one keyboard-mapped controller. For single-keyboard two-player testing, either:
- Use a second USB gamepad for Player 2
- Or configure `input_player2_*` bindings in `~/.config/retroarch/retroarch.cfg`

```
# Example P2 WASD bindings — add to retroarch.cfg inside the container
input_player2_up = "w"
input_player2_down = "s"
input_player2_left = "a"
input_player2_right = "d"
input_player2_a = "g"
input_player2_b = "h"
input_player2_start = "t"
```

This config is written to the container at runtime; it resets on `docker rm`. Copy it to `/workspace/` to persist it across container restarts.

---

## Deploying to the physical device

Deployment requires Brad's 1.30c firmware (or your own equivalent hook) and a MicroSD card formatted exFAT.

### Libretro core

```bash
# Copy the ARMv7 .so to the SD card cores directory
cp src/hero-smash/hero_smash_libretro.so /sdcard/cores/
```

Add a `game_type` handler in `/sdcard/start_local_sd.sh`. Pick an unused ID above 42 — IDs 1–17 are occupied by the stock firmware:

```sh
elif [ "$game_type" = "42" ]; then
    retroarch --libretro /sdcard/cores/hero_smash_libretro.so \
              --config /sdcard/racfg/hero_smash.cfg
fi
```

Add a minimal RetroArch config at `/sdcard/racfg/hero_smash.cfg`:

```
video_fullscreen = "true"
video_vsync = "true"
audio_driver = "sdl2"
```

### games.ini entry (shows the game in the AGSP native menu)

```ini
[HeroSmash]
display_name=Hero Smash
game=hero_smash
suffix=.none
class_type=1
game_type=42
timer=/sdcard/games/hero-smash
about=Two-player casino brawler. Chase your opponent and throw drinks.
controls=DPAD: Move | A/B: Throw drink (must be close to your opponent!)
players=2
save=0
```

The `timer` value is used as the ROM directory path. For a no-ROM core, point it at any existing directory (like `/sdcard/games/hero-smash`) and create that directory:

```bash
mkdir -p /sdcard/games/hero-smash
```

### ROM files (2600 / 7800)

Copy the `.bin` or `.a78` to the appropriate SD card folder:

```bash
cp my-game.bin  /sdcard/Games/Atari\ 2600/
cp my-game.a78  /sdcard/Games/Atari\ 7800/
```

Stock 1.30 SD folder loading picks these up automatically without a `games.ini` entry.

---

## Performance checklist

Before adding features, verify the frame budget:

- `retro_run()` has 16.67 ms at 60 fps. On the A7, that is roughly 16 million simple integer ops.
- Clearing 1280×720 pixels once: ~4.6 ms (memset). Don't clear — use the painter's algorithm to overdraw in Z order instead.
- Each `fb_rect()` for a 40×40 tile at the floor layer: ~0.04 ms. 96 tiles = ~3.8 ms.
- `sqrtf()` with hardware VFP: ~10–20 ns. Safe to call a few hundred times per frame.
- `sinf()` / `cosf()`: ~20–40 ns each. Fine for a handful of calls; avoid per-pixel.

If frame drops appear as stuttering during gameplay:
1. Remove calls to `sinf`/`cosf`/`sqrtf` in tight loops — precompute lookup tables.
2. Replace per-pixel alpha blending with solid rectangles.
3. Reduce internal resolution and let RetroArch scale.
4. Remove the full-screen background redraw and only repaint dirty regions.

Avoid `printf()` / `snprintf()` in `retro_run()` — format string parsing is slow. Use the `retro_log_printf_t` callback for debug output and only during initialisation.
