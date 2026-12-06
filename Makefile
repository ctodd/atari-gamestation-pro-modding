# ─────────────────────────────────────────────────────────────────────────────
# Atari Gamestation Pro — Development Makefile
# Run `make` or `make help` to list available targets.
# ─────────────────────────────────────────────────────────────────────────────

IMAGE   := agsp-dev
COMPOSE := docker compose

# Firmware partition offsets (512 B sectors, from docs/firmware-findings.md)
FW_IMG          := firmware/v1.30/Firmware.img
BOOT_START      := 2048
BOOT_SECTORS    := 9216
ROOTFS_START    := 11264
ROOTFS_SECTORS  := 151552

# Safety: maximum allowed size for the custom rootfs squashfs image.
# Partition is EXACTLY 77,594,624 bytes (151552 × 512). We reserve 100 KB
# to stay clear of the boundary — squashfs blocks must not overflow into
# the data partition starting at LBA 162816.
ROOTFS_MAX_BYTES := 77491200

# Helpers — run a command inside the container with the workspace mounted
_run = $(COMPOSE) run --rm dev sh -c

.PHONY: build rebuild setup install-vnc shell shell-safe shell-analyze run test \
        build-display rebuild-display display display-stop display-safe display-shell \
        cores-populate play \
        firmware-info \
        firmware-extract-boot firmware-extract-rootfs \
        firmware-analyze-init firmware-build-custom firmware-flash-custom \
        rom-2600 rom-7800 cross-c cross-rust \
        terminal \
        test-armv7 \
        help

.DEFAULT_GOAL := help

# ── Docker ────────────────────────────────────────────────────────────────────

build: ## Build the dev container
	docker build -t $(IMAGE) .

rebuild: ## Rebuild without cache
	docker build --no-cache -t $(IMAGE) .

setup: ## Complete one-time developer setup (containers + host tools + checks)
	bash scripts/setup.sh

install-vnc: ## Install TigerVNC Viewer via Homebrew (best clipboard support on macOS)
	brew install --cask tigervnc
	@echo "Connect to: localhost:5900 — password shown in 'make display' output"
	@echo "In xterm: Shift+Insert pastes clipboard content"

shell: ## Open a dev shell (cross-compiler, firmware tools, Rust — no display)
	bash scripts/dev-shell.sh

shell-safe: ## Dev shell with firmware/ pcuae/ tools/ read-only
	bash scripts/dev-shell.sh --safe

shell-analyze: ## Dev shell with entire workspace read-only  (inspection only)
	bash scripts/dev-shell.sh --analyze

run: ## Run a command in the dev container  (CMD="..." required)
	$(_run) "$(CMD)"

test: ## Verify all tools are installed and working
	$(_run) "/workspace/scripts/docker-test.sh"

# ── Display (dev + visual testing) ────────────────────────────────────────────

build-display: build ## Build the display container (extends dev, adds VNC + emulators)
	docker build -t agsp-dev-display -f Dockerfile.display .

rebuild-display: ## Rebuild the display container from scratch (bypasses cache; use after script changes)
	bash scripts/display-rebuild.sh

display: ## Start the display container  →  http://localhost:6080/vnc.html
	bash scripts/display-start.sh

display-stop: ## Stop the display container
	bash scripts/display-stop.sh

display-safe: build-display ## Start display container with firmware/pcuae/tools read-only
	$(COMPOSE) run --rm -p 5900:5900 -p 6080:6080 display-safe

display-shell: ## Open a second terminal in the running display container
	bash scripts/display-shell.sh

cores-populate: ## Copy arm64 cores from display image + locally built games to cores/arm64/
	@mkdir -p cores/arm64 cores/arm64/Custom
	docker run --rm --entrypoint bash \
	  -v "$(PWD)/cores/arm64:/dest" \
	  agsp-dev-display \
	  -c "cp /usr/lib/aarch64-linux-gnu/libretro/*.so /dest/ && echo Copied \$$(ls /dest/*.so | wc -l) system cores to cores/arm64/"
	@echo "Collecting locally built game cores → cores/arm64/Custom/ ..."
	@n=0; \
	for f in $$(find src -name '*_libretro_arm64.so' 2>/dev/null | sort); do \
	  base=$$(basename "$$f" | sed 's/_arm64\.so$$/.so/'); \
	  cp "$$f" cores/arm64/Custom/"$$base"; \
	  echo "  $$base"; \
	  n=$$((n+1)); \
	done; \
	echo "Collected $$n custom core(s) → cores/arm64/Custom/"

# ── Firmware analysis ─────────────────────────────────────────────────────────

firmware-info: ## Print the firmware GPT partition table
	$(_run) "gdisk -l /workspace/$(FW_IMG)"

firmware/v1.30/boot.img: $(FW_IMG)
	$(_run) "dd if=/workspace/$(FW_IMG) bs=512 skip=$(BOOT_START) count=$(BOOT_SECTORS) \
	           of=/workspace/firmware/v1.30/boot.img status=progress"

firmware/v1.30/rootfs.img: $(FW_IMG)
	$(_run) "dd if=/workspace/$(FW_IMG) bs=512 skip=$(ROOTFS_START) count=$(ROOTFS_SECTORS) \
	           of=/workspace/firmware/v1.30/rootfs.img status=progress"

firmware/v1.30/squashfs-root: firmware/v1.30/rootfs.img
	$(_run) "unsquashfs -d /workspace/firmware/v1.30/squashfs-root \
	                    /workspace/firmware/v1.30/rootfs.img"

firmware-extract-boot:   firmware/v1.30/boot.img           ## Extract boot partition (kernel + initrd)
firmware-extract-rootfs: firmware/v1.30/squashfs-root      ## Extract + unsquash root filesystem

# ── Firmware — custom build ───────────────────────────────────────────────────

firmware-analyze-init: firmware/v1.30/squashfs-root ## Locate the init injection point in the extracted rootfs
	$(_run) "ls -la \
	  /workspace/firmware/v1.30/squashfs-root/etc/inittab \
	  /workspace/firmware/v1.30/squashfs-root/etc/init.d/ \
	  /workspace/firmware/v1.30/squashfs-root/etc/rc.local 2>/dev/null; \
	  echo '---'; \
	  cat /workspace/firmware/v1.30/squashfs-root/etc/inittab 2>/dev/null || echo 'no inittab'"

firmware/build/:
	mkdir -p firmware/build

firmware-build-custom: firmware/v1.30/squashfs-root firmware/build/ ## Inject SD-card hook and repack rootfs → firmware/build/Firmware-custom.img
	$(COMPOSE) run --rm dev sh -c 'set -e; \
	  cp /workspace/firmware/custom/scripts/mount_sd_hook.sh \
	     /workspace/firmware/v1.30/squashfs-root/etc/init.d/S48sdcard_hook; \
	  chmod 755 /workspace/firmware/v1.30/squashfs-root/etc/init.d/S48sdcard_hook; \
	  COMP=$$(unsquashfs -s /workspace/firmware/v1.30/rootfs.img 2>&1 \
	    | awk "/^Compression/{print \$$2; exit}"); \
	  COMP=$${COMP:-gzip}; \
	  echo "Repacking rootfs with $$COMP compression..."; \
	  rm -f /workspace/firmware/v1.30/rootfs-new.img; \
	  mksquashfs /workspace/firmware/v1.30/squashfs-root \
	             /workspace/firmware/v1.30/rootfs-new.img \
	             -comp $$COMP -noappend; \
	  NEWSIZE=$$(stat -c %s /workspace/firmware/v1.30/rootfs-new.img); \
	  MAXSIZE=$(ROOTFS_MAX_BYTES); \
	  echo "New rootfs size: $$NEWSIZE bytes ($$(( NEWSIZE / 1048576 )) MB)"; \
	  echo "Partition limit: $$MAXSIZE bytes ($$(( MAXSIZE / 1048576 )) MB)"; \
	  if [ $$NEWSIZE -gt $$MAXSIZE ]; then \
	    echo ""; \
	    echo "ERROR: rootfs is $$(( NEWSIZE - MAXSIZE )) bytes over the partition limit!"; \
	    echo "       The data partition would be corrupted if this were flashed."; \
	    echo "       Reduce the size of changes to the squashfs-root and try again."; \
	    echo "       Tip: check for large files added to squashfs-root/"; \
	    exit 1; \
	  fi; \
	  echo "Size check OK — $$NEWSIZE / $$MAXSIZE bytes ($$(( (MAXSIZE - NEWSIZE) / 1024 )) KB headroom)"; \
	  cp /workspace/$(FW_IMG) /workspace/firmware/build/Firmware-custom.img; \
	  echo "Splicing new rootfs at LBA $(ROOTFS_START) into Firmware-custom.img..."; \
	  dd if=/workspace/firmware/v1.30/rootfs-new.img \
	     of=/workspace/firmware/build/Firmware-custom.img \
	     bs=512 seek=$(ROOTFS_START) conv=notrunc status=progress; \
	  echo "Done: firmware/build/Firmware-custom.img"'

firmware-flash-custom: ## Flash firmware/build/Firmware-custom.img to device via rkdeveloptool (runs on HOST, not container)
	@echo "WARNING: This will OVERWRITE the device firmware. Have you backed up? [Ctrl-C to abort]"
	@sleep 5
	rkdeveloptool wl 0 firmware/build/Firmware-custom.img

# ── Hero Smash (libretro core) ───────────────────────────────────────────────

hero-smash: ## Cross-compile Hero Smash libretro core for ARMv7 device
	$(_run) "make -C /workspace/src/hero-smash"

hero-smash-display: ## Build Hero Smash libretro core for the display container (arm64)
	$(_run) "make -C /workspace/src/hero-smash display"

hero-smash-deploy: hero-smash-display ## Build arm64 core and copy into display container cores path
	$(_run) "make -C /workspace/src/hero-smash deploy-display"

hero-smash-clean: ## Clean Hero Smash build artifacts
	$(_run) "make -C /workspace/src/hero-smash clean"

# ── On-device terminal (yaft) ─────────────────────────────────────────────────
terminal: ## Cross-compile yaft (framebuffer terminal) for ARMv7
	$(_run) "make -C /workspace/src/terminal"
	@echo "Built: src/terminal/yaft (ARMv7 ELF, links only libc.so.6)"
	@echo "Deploy: make -C src/terminal deploy"
	@echo "On device: add game_type 99 → /sdcard/agsp/run_terminal.sh in start_local_sd.sh"

# ── 2600 development ──────────────────────────────────────────────────────────
# batari Basic project layout:
#   src/my-game/
#     game.bas
#     includes  -> symlink to /opt/batariBasic/includes
#     macro     -> symlink to /opt/batariBasic/macro
#     7800basic -> symlink to /opt/batariBasic/7800basic  (if needed)
#
# Usage: make rom-2600 SRC=src/my-game/game.bas
rom-2600: ## Build a 2600 ROM with batari Basic  (SRC=... required)
	$(_run) "cd /workspace/$$(dirname $(SRC)) && 2600basic.sh $$(basename $(SRC))"

# ── 7800 development ──────────────────────────────────────────────────────────
# Usage: make rom-7800 SRC=src/my-game/game.bas
rom-7800: ## Build a 7800 ROM with 7800basic  (SRC=... required)
	$(_run) "cd /workspace/$$(dirname $(SRC)) && 7800basic.sh $$(basename $(SRC))"

# ── Play a ROM in the display container ───────────────────────────────────────
# Usage: make play ROM=src/hello-2600/game.bas.bin
# Starts the display container if it isn't already running.
# The game appears in the VNC window (http://localhost:6080/vnc.html).
play: ## Play a ROM in the display container VNC window  (ROM=path/to/rom.bin required)
	@if ! docker ps -q --filter name=agsp-display | grep -q .; then \
	    echo "Display container not running — starting it..."; \
	    bash scripts/display-start.sh; \
	fi
	docker exec agsp-display bash -c "DISPLAY=:99 stella '/workspace/$(ROM)'"

# ── Cross-compilation ─────────────────────────────────────────────────────────
# Usage: make cross-c SRC=src/launcher/main.c OUT=firmware/v1.30/launcher.elf
cross-c: ## Cross-compile a C file for ARMv7  (SRC=..., OUT=... required)
	$(_run) "arm-linux-gnueabihf-gcc -O2 -march=armv7-a -mfpu=vfpv3 -mfloat-abi=hard \
	         -o /workspace/$(OUT) /workspace/$(SRC)"

# Rust: targets glibc 2.24 (conservative lower bound for the firmware).
# Requires a Cargo.toml inside src/.
cross-rust: ## Build Rust src/ for ARMv7 / glibc 2.24
	$(_run) "cd /workspace/src && \
	         cargo zigbuild --release --target armv7-unknown-linux-gnueabihf.2.24"

# ── ARM32 testing (runs directly on arm64 Linux — no QEMU needed) ─────────────

test-armv7: ## Run an ARMv7 binary directly in the dev container  (SRC=path/to/binary required)
	$(COMPOSE) run --rm dev sh -c "/workspace/$(SRC)"

# ── Help ──────────────────────────────────────────────────────────────────────

help: ## Show this help
	@awk 'BEGIN {FS = ":.*##"; printf "\nUsage:\n  make <target>\n"} \
	     /^[a-z]/ && /.*:.*##/ { printf "  %-28s %s\n", $$1, $$2 } \
	     /^# ──/ { printf "\n%s\n", substr($$0, 5) }' $(MAKEFILE_LIST)
