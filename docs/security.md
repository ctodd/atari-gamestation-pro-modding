# Security Considerations

This document explains the security model of this development environment so contributors can make informed decisions about how to run it.

---

## Containers run as root

Both `agsp-dev` and `agsp-dev-display` run all processes as the `root` user inside the container. This is consistent with how most embedded development containers work, but it means:

- Any command you run inside the container has unrestricted access to everything mounted into it
- A mistake (e.g., `rm -rf /workspace/firmware`) deletes the file from your host
- If you run untrusted code inside the container (a downloaded binary, a Makefile from a fork), it can read and modify all mounted files

**Mitigation:** Use `make shell-safe` or `make shell-analyze` for work that doesn't require write access to the firmware, PCUAE, or tools directories. See [Mount options](#mount-options) below.

A proper fix — running as a non-root user inside the container — has not been implemented because the ARM cross-compilation toolchain and squashfs tools work most reliably as root in this environment. It is a future improvement.

---

## What the workspace mount exposes

The default mount (`-v .:/workspace`) makes the entire project directory available read-write inside the container. This includes:

| Path | Sensitivity | Notes |
|---|---|---|
| `src/` | Low | Your own source code |
| `firmware/v1.30/Firmware.img` | Medium | Official firmware — not in git; would need re-downloading if deleted |
| `firmware/v1.30/data/` | Medium | 815 licensed game ROMs extracted from the firmware |
| `firmware/v1.30/squashfs-root/` | High | Full device root filesystem including binaries and scripts |
| `pcuae/` | Medium | PCUAE extracted files |
| `.git/` | High | Git history and config — writable by root in the container |

The `.git/` directory is especially worth noting: a compromised or malicious process inside the container could rewrite git history, inject commits, or modify `.git/config`.

---

## Mount options

Three Makefile targets give you progressively safer access:

| Target | Write access | Use when |
|---|---|---|
| `make shell` | Full r/w | Active dev: editing source, building firmware, writing outputs |
| `make shell-safe` | `src/` and `docs/` r/w; `firmware/`, `pcuae/`, `tools/` r/o | Most day-to-day work once firmware is set up |
| `make shell-analyze` | Entire workspace r/o | Reading code, inspecting the squashfs, checking configs |

The display container equivalents are `make display` and `make display-safe`. `display-safe` is the safer default for interactive VNC sessions where you're less likely to need write access to the firmware or PCUAE files.

---

## Network access

The containers have outbound internet access (required for downloading cores, Rust crates, etc.). They do **not** automatically transmit project data, firmware images, or ROM files to external services. The specific operations that make outbound requests are:

| Operation | What is transmitted | To where |
|---|---|---|
| `make build` / `make build-display` | APT package metadata and binaries | Ubuntu mirrors, GitHub (rkdeveloptool, dasm, Atari Dev Studio) |
| Rust cross-compilation | Crate metadata and source | crates.io, GitHub |
| Core download in RetroArch or via `make` | Core binary downloads | buildbot.libretro.com |
| `cargo zigbuild` | Zig toolchain download | ziglang.org |

None of these transmit your source code, firmware, or ROMs.

---

## Firmware images and game ROMs

The firmware image (`Firmware.img`) and extracted ROMs contain licensed content from My Arcade and Atari. They are excluded from git via `.gitignore`. Be aware:

- Do not commit them accidentally (the gitignore is set up to prevent this)
- Do not host them on public servers or include them in Docker images pushed to registries
- If you rebuild the display image and push it, verify no ROM or firmware data is copied in (`COPY` instructions in the Dockerfile do not include these paths, but verify before pushing)

---

## PCUAE files

PCUAE is licensed "free for non-commercial use, NOT to SELL." The `.exe` files and their extracted contents (`pcuae/extracted/`) are excluded from git. The same considerations apply as for firmware ROMs.

---

## Third-party binaries

Several tools are downloaded during setup or build:

| Binary | Source | Verification |
|---|---|---|
| rkdeveloptool | github.com/rockchip-linux/rkdeveloptool | Built from source — inspect before building |
| unrar (RARLAB) | rarlab.com | Download from RARLAB's official site; verify domain |
| Linaro GCC (if using x86_64 host) | releases.linaro.org | Known publisher; HTTPS download |
| RetroArch cores | buildbot.libretro.com | HTTPS; libretro is the official upstream |
| Rust toolchain | rustup.rs / sh.rustup.rs | Standard Rust install; pipe-to-shell pattern — review before running |
| Zig | ziglang.org | Official site; HTTPS download |

The Rust install uses the `curl | sh` pattern, which should be reviewed before running in security-sensitive environments. The setup script (`scripts/setup-local.sh`) handles this install.

---

## USB access

`rkdeveloptool` on macOS requires USB access to communicate with the device in MaskROM mode. The tool only interacts with the AGSP when explicitly invoked — it does not run as a background service.

USB passthrough from Docker on macOS is not configured and not supported by Docker Desktop. All USB operations run on the macOS host, not inside a container.

---

## Recommended practices

1. **Use `make shell-safe` for most work** — it protects the firmware image and PCUAE files from accidental modification while still allowing source editing
2. **Keep containers stopped when not actively developing** — `docker stop agsp-display` and `docker stop agsp-dev` when done
3. **Run `make test` after any container change** to verify tools are intact
4. **Never push Docker images to public registries without first verifying** no ROM/firmware data is included
5. **Treat the squashfs-root as untrusted code** — it's extracted from a third-party binary; don't execute its binaries on your host
6. **Review PRs before `make shell` in a fork** — the Makefile runs as root in the container
7. **Back up the device flash before flashing custom firmware** — `make firmware-flash-custom` without a backup risks bricking the device
