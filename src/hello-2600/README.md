# hello-2600

Minimal batari Basic demo for the Atari Gamestation Pro.

Cycles the background colour on every frame — simple enough to prove the toolchain works, visual enough to verify it's running.

## Build

```bash
make rom-2600 SRC=src/hello-2600/game.bas
```

Output: `src/hello-2600/game.bas.bin` (4 KB standard 2600 ROM image)

## Test

```bash
# On macOS (native Stella):
open -a Stella src/hello-2600/game.bas.bin

# Inside the display container:
stella /workspace/src/hello-2600/game.bas.bin
```

## Notes

- No local `includes/` or `macro/` directories needed. The WASM build of batari Basic reads includes from `$bB/includes/` (`/opt/batariBasic/includes/` in the container).
- Rename `.bin` to `.a26` if Stella requires the extension (most versions accept either).
- To deploy to the AGSP device: copy to the SD card's `Games/Atari_Games/Atari 2600/` folder and add an entry to `games.ini` with `game_type=5`.
