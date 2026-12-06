# ─────────────────────────────────────────────────────────────────────────────
# AGSP Terminal — builds yaft (framebuffer terminal) for ARMv7
#
# yaft: Yet Another Framebuffer Terminal
# Source: https://github.com/uobikiemukot/yaft
# License: MIT
#
# Run inside the dev container:
#   make shell            # enter dev container
#   cd src/terminal && make
#   # → produces ./yaft  (ARMv7 ELF, runs on the AGSP)
#
# Or from the workspace root:
#   make terminal
# ─────────────────────────────────────────────────────────────────────────────

YAFT_REPO    := https://github.com/uobikiemukot/yaft
YAFT_DIR     := yaft-src

CC           := arm-linux-gnueabihf-gcc
CFLAGS       := -O2 -march=armv7-a -mfpu=vfpv3 -mfloat-abi=hard -std=c99
LDFLAGS      := -lm

# yaft uses /dev/fb0 directly — no extra libs beyond libc required.

.PHONY: all clean fetch

all: yaft

# Step 1: clone source once
$(YAFT_DIR)/yaft.c:
	git clone --depth 1 $(YAFT_REPO) $(YAFT_DIR)

# Step 2: patch for AGSP
#   - Force Linux fb backend (not X11 or drm)
#   - Remove any Makefile CFLAGS that assume the host
fetch: $(YAFT_DIR)/yaft.c

# Step 3: cross-compile
#   glyph.h (embedded font) must be generated on the host first using mkfont_bdf
yaft: $(YAFT_DIR)/yaft.c
	# Build the font generator tool natively, generate glyph.h
	$(MAKE) -C $(YAFT_DIR) mkfont_bdf CC=gcc CFLAGS="-O2 -std=c99"
	$(MAKE) -C $(YAFT_DIR) glyph.h    CC=gcc
	# Cross-compile yaft itself
	$(CC) $(CFLAGS) \
	    -std=c99 -D_POSIX_C_SOURCE=200809L \
	    -I$(YAFT_DIR) \
	    -o $@ $(YAFT_DIR)/yaft.c $(LDFLAGS)

clean:
	rm -rf $(YAFT_DIR) yaft

# ── Deploy to SD card layout ──────────────────────────────────────────────────
# Copy yaft to the SD card template so it's available on the AGSP.
# Requires: make yaft first
SD_DIR := ../../firmware/custom/sdcard

deploy: yaft
	mkdir -p $(SD_DIR)/agsp/bin
	cp yaft $(SD_DIR)/agsp/bin/yaft
	chmod 755 $(SD_DIR)/agsp/bin/yaft
	@echo "Deployed yaft to $(SD_DIR)/agsp/bin/"
	@echo "On the AGSP, run: /sdcard/agsp/bin/yaft /bin/ash"
