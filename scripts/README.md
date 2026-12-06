# scripts/

Automation scripts for the AGSP development environment.

**You do not need to call these directly.** Every script here has a corresponding `make` target — use `make help` to see them all, and use `make <target>` to run them.

The scripts exist as separate files so they can be version-controlled, diff-reviewed, and have clear per-line comments. The Makefile targets are just named shortcuts into them.

---

## Quick reference

| Script | `make` target | What it does |
|---|---|---|
| `setup.sh` | `make setup` | One-time setup: host tools, containers, firmware check |
| `setup-local.sh` | (called by setup.sh) | macOS host tools: rkdeveloptool, Stella, unrar, Rust |
| `display-start.sh` | `make display` | Stop any running display container, start fresh, show VNC password |
| `display-stop.sh` | `make display-stop` | Stop and remove the display container |
| `display-rebuild.sh` | `make rebuild-display` | No-cache rebuild of the display image, then start |
| `display-shell.sh` | `make display-shell` | Open a second terminal in the running display container |
| `dev-shell.sh` | `make shell` | Open the headless dev container (cross-compile, firmware tools) |
| `start-display.sh` | (entrypoint) | Runs INSIDE the display container at startup — not called directly |
| `agsp-launch.sh` | (installed as `agsp-launch`) | Game selector: file picker → correct RetroArch core |
| `docker-test.sh` | `make test` | Verifies 25 container tools are installed and working |

---

## Workflow

```
First time:
  make setup              ← installs everything

Daily use:
  make display            ← start the display container (VNC at :6080)
  make display-stop       ← stop it when done
  make display-shell      ← second terminal in a running container
  make shell              ← headless dev container

After changing Dockerfile.display or start-display.sh:
  make rebuild-display    ← no-cache rebuild + restart

After a fresh clone (populate cores for RetroArch):
  make cores-populate
```
