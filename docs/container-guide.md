# Container Guide

## Overview

The project has two Docker images, both based on Ubuntu 22.04 arm64.

### agsp-dev — headless build environment

All development tools, no display stack. Use this for everything that doesn't need a screen:

- Building Atari 2600/7800/5200 ROMs (batari Basic, 7800basic, dasm, cc65)
- Cross-compiling C, C++, Rust, and Zig for ARMv7 (AGSP-targeted binaries and libretro cores)
- Firmware analysis (partition table, squashfs extraction, device tree decompilation)
- Custom firmware builds (modify rootfs, repack Rockchip image)
- Shell scripting, games.db editing, games.ini management

### agsp-dev-display — graphical testing environment

Extends agsp-dev with Xvfb (virtual framebuffer), noVNC, Stella, and RetroArch. Use this when you need to see output:

- Running and visually testing ROMs (Stella for 2600, RetroArch for everything else)
- Testing libretro cores you've built before deploying to the device
- Checking game output, screen layout, and animation without the physical AGSP
- SDL2 and framebuffer app testing

### Firmware builds — no separate container

Both containers include squashfs-tools, dtc, afptool, and rkdeveloptool. Firmware build targets run via `make` in the dev container. There is no dedicated firmware-only image.

---

## ARM32 on arm64 — no QEMU needed

The Docker host is Apple Silicon (arm64). Docker Desktop runs an arm64 Linux kernel, and that kernel supports AArch32 compatibility mode — the same compatibility layer that lets 32-bit apps run on 64-bit Android. This means ARMv7 hard-float ELF binaries produced by the cross-compiler run directly in the container without QEMU instruction translation.

The dev container has `libc6:armhf` installed for dynamic linking of cross-compiled binaries. In practice, you build and immediately run your AGSP-targeted binary in the same shell:

```sh
arm-linux-gnueabihf-gcc -O2 -march=armv7-a -mfpu=vfpv3 -mfloat-abi=hard \
    -o hello hello.c && ./hello
```

This works for executables, shared libraries (`.so` libretro cores), and statically linked binaries. It won't catch every AGSP-specific runtime difference (Mali GPU driver, the AGSP's older glibc, 256 MB RAM ceiling), but it catches the vast majority of crashes and logic errors before you touch the device.

---

## Dev container usage

### Build and start

```sh
make build        # build the agsp-dev image (first time: ~8–12 min)
make shell        # interactive bash shell, workspace mounted at /workspace
```

### One-shot commands

```sh
make run CMD="dasm myfile.asm -o myfile.bin"
make run CMD="arm-linux-gnueabihf-gcc -O2 -o test test.c && ./test"
```

### Verify tools are installed

```sh
make test         # runs a quick smoke-test of every installed tool
```

### ROM development

```sh
make rom-2600     # assemble a 2600 ROM with batari Basic or dasm
make rom-7800     # assemble a 7800 ROM with 7800basic or dasm
```

### Cross-compilation

```sh
make cross-c      # cross-compile a C file for ARMv7
make cross-rust   # build a Rust project for armv7-unknown-linux-gnueabihf
```

### Firmware analysis

```sh
make firmware-info              # print the Rockchip partition table
make firmware-extract-rootfs    # dd + unsquashfs → firmware/v1.30/squashfs-root/
make firmware-extract-boot      # dd → firmware/v1.30/boot.img
make firmware-analyze-init      # find the init injection point
```

### Custom firmware build

```sh
make firmware-build-custom      # inject hook, rebuild squashfs, produce Firmware-custom.img
make firmware-flash-custom      # flash via rkdeveloptool (device must be in MaskROM)
```

---

## Display container usage

### Build and start

```sh
make build-display    # build the agsp-dev-display image (requires agsp-dev built first; ~3–5 min extra)
make display          # start the container and get a bash prompt
```

### Connect to the virtual display

| Method | URL / address |
|---|---|
| Browser (recommended) | http://localhost:6080/vnc.html |
| VNC client | localhost:5900 |

The browser noVNC client needs no extra software. Open it, click Connect, and you'll see the virtual desktop. The display is 1280×720; this can be changed in the `Xvfb` arguments in `Dockerfile.display`.

### Running GUI apps

`DISPLAY=:99` is set automatically when the container starts. Run any graphical app directly from the bash prompt:

```sh
stella game.a26
retroarch -L /path/to/core.so game.rom
./my_sdl2_app
```

The window appears in the noVNC browser tab.

### Opening extra terminals

From the bash prompt inside the container:

```sh
xterm &
```

The new terminal window appears in the VNC view. Use as many as you need.

---

## RetroArch core testing workflow

This is the recommended loop for developing a libretro core targeting the AGSP.

**1. Build an arm64 version of your core inside the display container**

```sh
gcc -shared -fPIC -O2 -o mycore_libretro.so mycore.c
```

**2. Test it in RetroArch on arm64**

```sh
retroarch -L mycore_libretro.so game.rom
```

Watch it run in the noVNC window. Fix bugs here — the edit/compile/run cycle is fast.

**3. Cross-compile for ARMv7 (AGSP target)**

```sh
arm-linux-gnueabihf-gcc -shared -fPIC -O2 -march=armv7-a -mfpu=vfpv3 \
    -mfloat-abi=hard -o mycore_libretro_armhf.so mycore.c
```

**4. Test the ARMv7 `.so` directly — it runs natively on the arm64 kernel**

```sh
retroarch -L mycore_libretro_armhf.so game.rom
```

If it loads and runs correctly here, it will almost certainly work on the physical AGSP.

**5. Deploy to the device**

Copy `mycore_libretro_armhf.so` to `/sdcard/cores/` on the SD card. Add a `game_type` route in `start_local_sd.sh` and a matching entry in `games.ini`.

---

## Container sizes and build times

| Image | Compressed content | On-disk size | First build |
|---|---|---|---|
| agsp-dev | ~727 MB | ~3 GB | ~8–12 min |
| agsp-dev-display | ~+ a few hundred MB | ~3.5 GB | ~3–5 min extra |

Both images are layer-cached aggressively. After the first build, rebuilding following a Dockerfile change only re-runs layers from the changed line downward. A change to the last `RUN` block in `Dockerfile.display` takes under a minute.

If a full rebuild is needed:

```sh
make build         # --no-cache rebuild of agsp-dev
make build-display # --no-cache rebuild of agsp-dev-display
```
