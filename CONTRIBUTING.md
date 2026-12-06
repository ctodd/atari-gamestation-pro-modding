# Contributing

This is a hobby project for learning and fun. Contributions are welcome.

## Ground rules

1. **No licensed content in PRs.** Do not commit firmware images, game ROMs, PCUAE binaries, or any other content you don't own or don't have redistribution rights to. The `.gitignore` is set up to prevent accidental inclusion — if you're overriding it, stop and reconsider.

2. **No warranty, no support.** This project is provided as-is. If something breaks your device, that's on you. The same goes for contributions you make — submit them because they're useful, not because you expect anyone to maintain them.

3. **Keep it legal.** If you're unsure whether something can be redistributed, leave it out and document where to get it instead.

---

## How to contribute

1. **Fork** the repository on GitHub
2. **Create a branch** from `main` with a descriptive name: `feat/uart-logging`, `fix/gen-games-ini-schema`, `docs/kernel-module-guide`
3. **Make your changes** — set up the dev environment with `bash scripts/setup-local.sh && make build`
4. **Test** — run `make test` to verify tools, and `make firmware-build-custom` if you touched firmware scripts (don't flash without a backup)
5. **Open a PR** against `main` with a clear description of what changed and why

There's no formal review SLA. PRs may sit for a while. If you want to discuss something before writing code, open an issue.

---

## What's worth contributing

- **New kernel module build procedures** — especially if you've successfully built `r8152.ko` or similar for the AGSP's 4.4.194 kernel
- **games.db schema completions** — the `class_type` field encoding for Atari tabs is still TBD
- **Custom game examples** — working batari Basic / 7800basic projects in `src/`
- **libretro core ports** — anything you've successfully cross-compiled and run on the device
- **Rootfs analysis findings** — document what you discover in `docs/firmware-findings.md`
- **Hardware mods** — UART pinout, USB hub findings, confirmed dongle compatibility
- **Documentation fixes** — corrections, clarifications, broken links

---

## What to put where

| Type of change | Location |
|---|---|
| New findings from device analysis | `docs/firmware-findings.md` (append a new session) |
| Firmware build workflow changes | `docs/firmware-custom-build.md` + `Makefile` |
| New scripts for the SD card | `firmware/custom/scripts/` or `firmware/custom/sdcard/agsp/` |
| Cross-compiled tools / cores | `src/` with a `Makefile` |
| Container changes | `Dockerfile` or `Dockerfile.display` + rebuild test |
| Security-relevant changes | Update `docs/security.md` too |

---

## License of contributions

By submitting a pull request, you agree that your contribution is licensed under the same MIT license as the rest of the project. You retain copyright of your work — the MIT license just gives everyone (including this project) permission to use it.

If your contribution includes code from another open-source project, note the license in a comment or the relevant README.

---

## Dev environment

See `DEVELOPER.md` for the full setup walkthrough.

Quick start:
```bash
bash scripts/setup-local.sh   # host tools
make build && make test       # dev container
make display                  # display container + VNC at http://localhost:6080/vnc.html
```
