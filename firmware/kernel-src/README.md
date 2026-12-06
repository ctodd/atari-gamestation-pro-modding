# firmware/kernel-src — Rockchip Linux 4.4 BSP Kernel Source

This directory holds the Rockchip Linux 4.4 BSP kernel source tree, required
to build kernel modules for the AGSP (e.g. `r8152.ko`, `asix.ko` for USB
Ethernet/networking).

**Not tracked in git** — large source tree (~500 MB+).

## How to populate

```sh
git clone --depth 1 \
  https://github.com/rockchip-linux/kernel \
  -b develop-4.4 \
  firmware/kernel-src/
```

After cloning, place the kernel `.config` obtained from the device:

```sh
# On the AGSP over UART or ADB:
cat /proc/config.gz | gzip -d > /tmp/config
# Then copy it to your host:
adb pull /tmp/config firmware/kernel-src/.config
# or via UART + serial transfer
```

## Building kernel modules

See `docs/usb-and-networking.md` for the full module build procedure,
including the cross-compiler setup and the exact `make` invocation needed
to compile `r8152.ko` and other USB networking modules against this tree.

The AGSP runs Linux 4.4 on an RK3128 (ARM Cortex-A7). Use an appropriate
ARM cross-compiler (e.g. `arm-linux-gnueabihf-gcc`).
