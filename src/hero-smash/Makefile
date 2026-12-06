# ─────────────────────────────────────────────────────────────────────────────
# Hero Smash — Build Makefile
#
# Target device: Rockchip RK3032, ARMv7 hard-float, Linux 4.4.194
# Display res:   1280×720 (highest available on the AGSP HDMI output)
# Build env:     agsp-dev container (arm-linux-gnueabihf-gcc)
#
# Usage (from inside the dev container):
#   make                   # ARMv7 .so for the physical device
#   make display           # native arm64 .so for the display container
#   make clean
#   make deploy-display    # copy arm64 .so into RetroArch cores path
# ─────────────────────────────────────────────────────────────────────────────

SRC     := hero_smash_libretro.c
OUT_ARM := hero_smash_libretro.so
OUT_A64 := hero_smash_libretro_arm64.so

# ARM cross-compiler (installed in the dev container)
CC_ARM  := arm-linux-gnueabihf-gcc

# Native compiler for the display container.
# On Apple Silicon hosts the container runs arm64 Linux, so gcc → arm64.
# On x86_64 hosts install gcc-aarch64-linux-gnu and set CC_NATIVE below.
CC_NATIVE := gcc

INCFLAGS  := -I/usr/local/include
CFLAGS    := -std=c99 -O2 -Wall -Wextra -fPIC
LDFLAGS   := -shared -Wl,--no-undefined
LIBS      := -lm

# ARMv7: NEON+VFPv4 matches the Mali-400 / A7 FPU in the RK3032
ARM_ARCH  := -march=armv7-a -mfpu=neon-vfpv4 -mfloat-abi=hard

# arm64: conservative baseline
A64_ARCH  := -march=armv8-a

.PHONY: all device display clean deploy-display deploy-device

all: device

device: $(OUT_ARM)   ## Build ARMv7 .so for the physical AGSP

display: $(OUT_A64)  ## Build arm64 .so for the display container (testing)

$(OUT_ARM): $(SRC)
	$(CC_ARM) $(CFLAGS) $(ARM_ARCH) $(INCFLAGS) $(LDFLAGS) -o $@ $< $(LIBS)
	arm-linux-gnueabihf-strip --strip-unneeded $@
	@echo "Built: $@ ($$(du -sh $@ | cut -f1))"

$(OUT_A64): $(SRC)
	$(CC_NATIVE) $(CFLAGS) $(A64_ARCH) $(INCFLAGS) $(LDFLAGS) -o $@ $< $(LIBS)
	@echo "Built: $@ ($$(du -sh $@ | cut -f1))"

clean:
	rm -f $(OUT_ARM) $(OUT_A64)

# Copy the arm64 .so into RetroArch's cores path in the display container.
# Then launch RetroArch and select "Load Core" → hero_smash.
deploy-display: $(OUT_A64)
	cp $(OUT_A64) /usr/lib/aarch64-linux-gnu/libretro/hero_smash_libretro.so
	@echo "Deployed to /usr/lib/aarch64-linux-gnu/libretro/"
	@echo "In RetroArch: Main Menu -> Load Core -> hero_smash_libretro"

# Copy the ARMv7 .so to the SD card cores directory on the device.
# Run this from the device (or from a shell with the SD card mounted).
deploy-device: $(OUT_ARM)
	cp $(OUT_ARM) /sdcard/cores/
	@echo "Deployed to /sdcard/cores/"
	@echo "Add a games.ini entry pointing to this core (see docs/hero-smash-dev-notes.md)"
