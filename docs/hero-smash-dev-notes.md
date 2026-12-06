# Hero Smash — Developer Notes

AGSP homebrew game: `src/hero-smash/hero_smash_libretro.c`

---

## Overview

Hero Smash is a two-player top-down brawler written as a libretro core (.so) in C99. It runs at 1280×720 (720p) — the highest resolution available on the AGSP's HDMI output — using a software-rendered RGB565 framebuffer. RetroArch loads the core and handles video output via DRM/KMS, audio via SDL2/ALSA, and input via the AGSP's USB HID joypad driver.

---

## 1. Display pipeline on the AGSP

```
hero_smash_libretro.so
  └─ retro_run() fills uint16_t fb[1280×720] in RGB565
       └─ video_cb(fb, 1280, 720, pitch) called once per frame
            └─ RetroArch DRM/KMS video driver
                 └─ drmModePageFlip (waits for vblank)
                      └─ HDMI-A-1 → TV
```

The key facts:
- There is no X11, no Wayland, no framebuffer device `/dev/fb0` involved. RetroArch talks directly to the DRM/KMS stack using `libdrm.so.2`.
- `drmModePageFlip` with the `DRM_MODE_PAGE_FLIP_EVENT` flag waits for the vertical blank before swapping scanout buffers. This is what prevents tearing.
- The AGSP boots at 1280×720. The firmware's S49launcher confirms this: `ffplay -x 1280 -y 720`. Declaring `base_width=1280, base_height=720` in `retro_get_av_info()` tells RetroArch to use a 1:1 pixel mapping without any scaling pass.

---

## 2. Flicker: causes and how Hero Smash prevents it

### 2a. The fundamental rule

`video_cb()` must be called **exactly once** per `retro_run()`, and only after the entire frame has been rendered. RetroArch uses the call as the trigger to schedule a DRM page flip. If you call it on a half-rendered buffer, the DRM scanout reads the half-finished frame before the flip happens, producing a visible horizontal tear or partial-frame flicker.

Hero Smash follows this strictly: `retro_run()` calls `render_frame()` to completion, then calls `video_cb()`.

### 2b. Painter's algorithm (no erase-then-redraw)

Every frame is rendered from scratch in Z order:
1. Floor tiles
2. Border stripe
3. Obstacles (slot machines, tables, bar)
4. Drink projectiles
5. Player sprites
6. HUD

There is no "erase the old sprite and redraw the new one." The entire background is repainted before sprites. This eliminates the classic ghost/flicker you get when you erase a sprite by overwriting it with background color — which exposes the background momentarily if RetroArch happens to flip between the erase and the redraw.

If you ever switch to dirty-rect optimization (only repaint changed areas), you must still repaint any background tile that a sprite previously occupied before painting the sprite at its new position.

### 2c. Single static framebuffer

Hero Smash uses one static `uint16_t fb[1280 * 720]` in the core's BSS. RetroArch maintains its own double-buffer (two DRM framebuffer objects) at the driver level. The core never needs to manage double-buffering itself. The rule is: render once, call `video_cb()` once, done.

Do not allocate a second framebuffer and try to implement your own double-buffering inside the core. RetroArch's DRM driver already handles this, and double-buffering inside the core just doubles memory bandwidth for no benefit.

### 2d. Drunk movement and sprite jitter

The drunk perturbation randomizes the player's movement direction, not their pixel position. If you applied `rand() % 3 - 1` directly to `p->x` or `p->y` each frame, the sprite would jitter 1–2 pixels every frame, which looks exactly like hardware flicker even though it isn't. The LCG corruption is applied to the input vector (`dx`, `dy`) so the sprite moves in the wrong direction but still moves smoothly.

The visual lean (`drunk_wave`) uses a sine oscillator to smoothly rock the top of the sprite left and right. This is cosmetic — it doesn't affect the collision box — and produces no flicker because it's a continuous, low-frequency wave.

### 2e. Frame drops

If `retro_run()` takes longer than 16.67 ms (at 60 fps), RetroArch drops the frame or duplicates the previous one. The result looks like stuttering rather than flicker, but it's related. On the RK3032 at 1280×720:

- `fb_rect()` for the floor tiles: ~96 rects at 40×40px = 153,600 pixels cleared and colored. At the A7's ~400 MB/s practical memory write bandwidth, this takes ~0.4 ms.
- Full-frame memset (1,843,200 bytes): ~4.6 ms. We don't do a full clear — we repaint in tiles.
- Total rendering budget: 16.67 ms. The game comfortably fits within this at the current draw count. If you add particle effects, screen-space gradients, or transparency compositing, profile first.

---

## 3. Resolution choice: 1280×720

1280×720 is the AGSP's native HDMI output mode (confirmed by the S49launcher `ffplay -x 1280 -y 720` invocation and the DRM modesetting at boot). Declaring this as the core's base geometry lets RetroArch use a direct 1:1 scanout — no scaling pass, no bilinear filter overhead.

The tradeoff vs a lower internal resolution (e.g., 320×240 × 4):
- **1280×720**: pixel-perfect at native res; uses 1.76 MB/frame (RGB565). The higher draw call count (more pixels per rectangle) is the CPU cost.
- **320×240 scaled**: lower CPU cost per frame, but RetroArch runs a scaling pass that itself costs cycles, and the output looks chunky.

For a game with simple rectangle-based sprites, 1280×720 is worthwhile. If you add per-pixel effects (like a warp/wobble for the drunk effect), benchmark carefully — that could push you over budget.

---

## 4. Memory

```
fb[1280 * 720]       uint16_t  → 1,843,200 bytes (~1.76 MB, in BSS)
audio_buf[735 * 2]  int16_t   →     2,940 bytes (stack-local in retro_run)
Player[2]                      →       ~200 bytes
Drink[2][4]                    →       ~100 bytes
Obstacle[20]                   →       ~300 bytes
```

Total: ~1.77 MB. RetroArch itself uses ~20–30 MB on the AGSP. Well within the 256 MB DDR3.

The framebuffer is in BSS, not the stack. Never put a 1.76 MB array on the stack in a libretro core — the default thread stack on Linux is 8 MB but RetroArch runs cores on the main thread, and stack overflows here will crash RetroArch silently.

---

## 5. RGB565 pixel format

RGB565 packs a pixel into 16 bits: 5 bits red, 6 bits green, 5 bits blue.

```c
#define C(r,g,b) ((uint16_t)((((uint16_t)(r) & 0xF8u) << 8) | \
                              (((uint16_t)(g) & 0xFCu) << 3) | \
                               ((uint16_t)(b) >> 3)))
```

Visible consequences:
- **Color banding**: gradients over more than ~32 steps show banding. Avoid smooth gradients in the background. The checkerboard floor tile avoids this.
- **Dithering**: not implemented. If you add a gradient sky or glow effect, consider 2×2 ordered dithering to reduce banding.
- **Green has 6 bits** (64 levels) vs red/blue's 32 levels. The human eye is more sensitive to green, so this is intentional in the RGB565 spec.

Using `RETRO_PIXEL_FORMAT_XRGB8888` instead would eliminate banding but doubles the framebuffer to 3.5 MB and halves available memory bandwidth. For a game with flat-shaded polygon-style graphics, RGB565 is the right choice.

---

## 6. Font rendering at 1280×720

The embedded 8×8 bitmap font is rendered at scale=2 for most HUD text (16×16 px per character). At 1280×720 this is clearly readable. Scale=1 (8×8 px) is used for small labels; scale=4 is used for the title screen.

The font covers ASCII 0x20–0x5F (space to `_`). Characters outside this range render as space. If you need lowercase or symbols, extend the `FONT8[64][8]` table.

---

## 7. Audio

The synthesiser generates a triangle wave at a frequency determined by the active sound event. Triangle waves are used rather than square waves because:
- Square waves click at their start and end (the vertical edge is infinite bandwidth)
- Triangle waves start and end at zero amplitude with their zero crossings, producing no click artifacts
- Triangle waves cost the same CPU as square waves

The AGSP's SDL2 2.0.7 uses ALSA as its backend. RetroArch's audio driver feeds the samples from `audio_batch_cb()` to SDL2. In the display container, `SDL_AUDIODRIVER=dummy` is set as a Docker `ENV`, meaning SDL2's dummy backend is used — no actual audio output, but the callback still runs and timing is maintained correctly.

The `static int16_t audio_buf[SPF * 2]` in `retro_run()` is 2,940 bytes on the stack. This is fine. Do not make it a global if you can avoid it, to keep the core's data footprint predictable.

---

## 8. Input and the AGSP controllers

The AGSP ships with two 2.4 GHz wireless joysticks. Each presents as a USB HID joypad via RetroArch's input driver. Hero Smash uses the digital joypad API (`RETRO_DEVICE_JOYPAD`) for reliability.

Ports:
- Port 0 (index 0): Player 1 controller
- Port 1 (index 1): Player 2 controller

Buttons used:
- `RETRO_DEVICE_ID_JOYPAD_UP/DOWN/LEFT/RIGHT`: movement
- `RETRO_DEVICE_ID_JOYPAD_A` or `_B`: throw

The AGSP joystick also has paddle wheels. These are exposed as analog axes (`RETRO_DEVICE_ANALOG`). Hero Smash doesn't use them, but you could bind them to look direction or drink selection in a future revision.

RetroArch polls input before `retro_run()` is called, but the libretro spec requires the core to call `input_poll_cb()` itself inside `retro_run()` before reading any inputs. Hero Smash calls it at the top of `process_input()`.

---

## 9. games.ini entry for the AGSP

To run Hero Smash from the AGSP's native menu (requires Brad's 1.30c firmware and a custom `game_type` ID):

```ini
[HeroSmash]
display_name=Hero Smash
game=hero_smash
suffix=.none
class_type=1
game_type=42
timer=/sdcard/games/hero-smash
about=A two-player casino brawler. Chase your opponent and throw drinks to get them smashed!
controls=DPAD: Move | A/B: Throw drink (must be close!)
players=2
save=0
```

In `/sdcard/start_local_sd.sh`, add a handler for `game_type=42`:

```sh
elif [ "$game_type" = "42" ]; then
    retroarch --libretro /sdcard/cores/hero_smash_libretro.so \
              --config /sdcard/racfg/hero_smash.cfg
```

No ROM file is needed — the core uses `RETRO_ENVIRONMENT_SET_SUPPORT_NO_GAME`. The `timer` path in `games.ini` just needs to point somewhere that exists (a directory is fine).

---

## 10. Build and test workflow

### Inside the dev container

```sh
# Build for the physical device (ARMv7)
make -C src/hero-smash

# Build for the display container (arm64, Apple Silicon host)
make -C src/hero-smash display
```

### Testing in the display container

```sh
# Start the display container
make display

# In the VNC terminal, copy the arm64 .so into RetroArch's cores path
make -C /workspace/src/hero-smash deploy-display

# Launch RetroArch
retroarch &

# In RetroArch UI:
#   Main Menu → Load Core → hero_smash_libretro
#   Main Menu → Start Core  (no ROM needed)
```

Connect two gamepads or use keyboard input (RetroArch default bindings: arrow keys + Z/X for buttons on player 1).

### On the physical device

```sh
# From a shell with the SD card mounted, or via SSH once networking is up
cp hero_smash_libretro.so /sdcard/cores/
# Then add the games.ini entry and reboot
```

---

## 11. Known limitations and future work

**Sprite art**: the heroes are drawn entirely from `fb_rect()` calls — colored rectangles. A sprite sheet loaded from a `.bin` file on the SD card would allow pixel-art characters. The libretro API doesn't have a filesystem API, but the core can open files directly with `fopen()` using a path prefix from `RETRO_ENVIRONMENT_GET_SYSTEM_DIRECTORY`.

**No save state**: `retro_serialize_size()` returns 0. To add save states, serialize the full `Player[2]`, `Drink[2][4]`, scores, and `GameState` struct — roughly 500 bytes.

**No sound effects variety**: a single triangle wave synthesiser covers all events. Sample playback (loading a `.wav` from the SD card) would greatly improve game feel, but requires mixing logic and careful memory management given the 256 MB RAM constraint.

**Obstacle collision is AABB only**: the roulette wheel is rendered as a circle but its collision box is rectangular (the obstacle struct uses x/y/w/h). This means a player can't walk into the circle's corners even though they're visually open space. Circular collision for the wheel would require a point-in-circle test per player step.

**Single screen, no camera**: the arena fits in 1280×720. If you extend the map, add a viewport/camera offset and adjust all rendering coordinates by `camera_x, camera_y`.

**Drunk effect visual**: the lean is a simple sine offset on the top of the character rectangles. A proper rotation (transform each rectangle vertex) would look better but requires more floating-point math per draw call. Profile first.
