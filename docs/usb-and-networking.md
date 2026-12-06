# USB Ports, Networking, and Kernel Modules

## USB port map

| Port | Location | Mode | What you can plug in |
|---|---|---|---|
| Front left USB-C | Front panel | **USB Host** | Any USB device via C→A adapter: keyboard, hub, Ethernet dongle, USB drive, controller |
| Front right USB-C | Front panel | **USB Host** | Same. PCUAE uses this port for USB boot drives. |
| Rear USB-C | Rear panel | **USB Device** (normally) | Power input. In MaskROM: connects to your Mac for rkdeveloptool flashing. Can be used for USB gadget networking if kernel supports it. |

### Can you plug in a USB hub?

**Yes**, on either front port. USB hub support (`usbhub`) is a core part of the USB stack and is compiled into virtually every Linux kernel as a built-in. No module loading required. A USB hub gives you multiple USB-A ports from one front USB-C port:

```
Front USB-C → USB-C to USB-A adapter → USB-A hub
                                        ├── keyboard
                                        ├── Ethernet dongle
                                        └── USB drive
```

**What hub to get:** any powered USB hub with a USB-A connector. USB-C hubs work via the adapter. Confirm it's detected with `dmesg | grep -i hub` over UART.

### Default firmware vs custom firmware

USB host mode (front ports) works with **either** stock 1.30 or custom firmware — it's handled by the kernel, not the frontend. USB devices (keyboards, hubs, Ethernet dongles) are available to any process running as root.

---

## Rear USB-C: data via USB gadget mode

The rear USB-C port is in **USB device mode** in normal operation. With the right kernel config, you can configure the AGSP as a USB network adapter, giving SSH over USB without any dongle.

### Check if it's supported (run over UART):

```bash
ls /sys/class/udc                                    # lists UDC controllers; must be non-empty
gunzip -c /proc/config.gz | grep -E \
  'USB_CONFIGFS|USB_F_RNDIS|USB_F_ECM|USB_F_NCM'   # must be =y or =m
```

### If supported — USB gadget networking:

```bash
# In /sdcard/agsp/startup.sh (runs as root at boot):
modprobe libcomposite 2>/dev/null || true
mkdir -p /sys/kernel/config/usb_gadget/g0
cd /sys/kernel/config/usb_gadget/g0
echo 0x1d6b > idVendor    # Linux Foundation
echo 0x0104 > idProduct   # Multifunction gadget
mkdir -p configs/c.1 functions/rndis.0
ln -s functions/rndis.0 configs/c.1/
ls /sys/class/udc > UDC               # bind to the UDC controller
```

On your Mac, the AGSP will appear as a USB Ethernet adapter:
- Mac: System Settings → Network → RNDIS Gadget → manual IP 192.168.7.1
- AGSP: `ifconfig usb0 192.168.7.2 netmask 255.255.255.0 up`
- SSH: `ssh root@192.168.7.2`

This is the **cleanest networking setup** because it needs no dongle, no kernel modules, and no Wi-Fi.

---

## Keyboard via USB

USB keyboards should work. The `usbhid` driver is almost certainly compiled into the kernel as a built-in (`CONFIG_USB_HID=y`). To verify:

```bash
gunzip -c /proc/config.gz | grep USB_HID   # should be =y
# Plug in USB keyboard via front port + adapter, then:
dmesg | grep -E 'HID|input|keyboard'
```

If `usbhid` is a module (`=m`) rather than built-in, load it:
```bash
insmod /sdcard/modules/usbhid.ko
```

---

## Networking via USB Ethernet dongle (front ports)

A USB Ethernet dongle connected to a front port requires a kernel driver. This is **the main missing piece** — the driver is not in the stock firmware.

### PCUAE's kernel modules: WRONG version

PCUAE ships pre-built `.ko` files for networking (`r8152.ko`, `asix.ko`, `cdc_ether.ko`, etc.) but they were compiled for **Linux 3.4.39** (the THEC64 Mini's kernel), not the AGSP's Linux 4.4.194. Attempting to `insmod` them will fail with a version magic error:

```
insmod: ERROR: could not insert module r8152.ko: Invalid module format
```

### What needs to be built

Modules must be built against **Linux 4.4.194** with the **exact same kernel config and GCC version** as the AGSP's kernel. Required source:
- Rockchip's Linux 4.4 BSP for RK3032: `git clone https://github.com/rockchip-linux/kernel -b develop-4.4`
- Build with: Linaro GCC 6.3.1 (used for the firmware)
- Need: `/proc/config.gz` from the device (or `scripts/extract-ikconfig boot.img`)

### Module dependency chain

For wired Ethernet:

| Goal | Modules to load (in order) |
|---|---|
| Realtek RTL8152/8153 (most USB-C Ethernet dongles) | `mii.ko` → `usbnet.ko` → `r8152.ko` |
| ASIX AX88772/AX88179 | `mii.ko` → `usbnet.ko` → `asix.ko` |
| Generic CDC Ethernet | `usbnet.ko` → `cdc_ether.ko` |
| USB gadget RNDIS host (device side) | `usbnet.ko` → `rndis_host.ko` |

**Recommended dongle**: Any Realtek RTL8153-based USB-C to Ethernet adapter. These are common, inexpensive, and the `r8152` driver is well-maintained.

### Build procedure (once kernel source is available)

```bash
# In the dev container:
cd /workspace

# 1. Get the kernel source (Rockchip 4.4 BSP)
git clone --depth 1 https://github.com/rockchip-linux/kernel -b develop-4.4 firmware/kernel-src

# 2. Get the kernel config from the device (requires UART + running device)
#    OR extract from the boot partition:
#    gunzip -c /proc/config.gz > firmware/kernel-src/.config
#    OR: scripts/extract-ikconfig firmware/v1.30/boot.img > firmware/kernel-src/.config

# 3. Set up cross-compilation environment
export ARCH=arm
export CROSS_COMPILE=arm-linux-gnueabihf-
export KDIR=/workspace/firmware/kernel-src

# 4. Prepare the kernel headers
make -C $KDIR olddefconfig
make -C $KDIR modules_prepare

# 5. Build specific modules out-of-tree OR enable in-tree
# For r8152 (in-tree):
make -C $KDIR M=$KDIR/drivers/net/usb CONFIG_USB_RTL8152=m modules
# → produces $KDIR/drivers/net/usb/r8152.ko

# 6. Copy to SD card
mkdir -p /workspace/firmware/custom/sdcard/agsp/modules/4.4.194
cp $KDIR/drivers/net/usb/r8152.ko /workspace/firmware/custom/sdcard/agsp/modules/4.4.194/
```

### Loading modules from SD card

```bash
# In startup.sh or run_terminal.sh after boot:
MODDIR=/sdcard/agsp/modules/$(uname -r)
insmod $MODDIR/mii.ko       2>/dev/null || true
insmod $MODDIR/usbnet.ko    2>/dev/null || true
insmod $MODDIR/r8152.ko     2>/dev/null || true

# Wait for interface to appear
sleep 2
ifconfig eth0 up
udhcpc -i eth0

# Optional: start SSH server
dropbear -F -p 22 &
```

---

## Wi-Fi via USB

More complex than wired Ethernet. Requires:
1. Kernel module for the specific chip (Realtek, Ralink, MediaTek, etc.)
2. `cfg80211.ko` and `mac80211.ko` (the wireless stack)
3. Firmware blobs (chip-specific, normally in `/lib/firmware` which is on the read-only squashfs)
4. `wpa_supplicant` binary

### Workaround for firmware blobs

The squashfs root is read-only. Use a bind mount from SD card:
```bash
# If squashfs-root has /lib/firmware:
mkdir -p /sdcard/agsp/firmware/rtlwifi  # copy firmware blobs here
mount --bind /sdcard/agsp/firmware /lib/firmware
```

Or set `firmware_class.path=/sdcard/agsp/firmware` as a kernel parameter.

### Best USB Wi-Fi adapter for Linux 4.4 / ARMv7

| Chip | Module | Notes |
|---|---|---|
| Realtek RTL8188EU | `r8188eu.ko` | Very common, mainlined in 4.4+, needs firmware |
| MediaTek MT7601U | `mt7601u.ko` | Mainlined in 4.2+, good support |
| Ralink RT5370 | `rt2800usb.ko` | Mainlined, old but works, may not need firmware |
| Realtek RTL8192EU | `rtl8192eu.ko` | Out-of-tree driver, more complex |

**Recommendation for first attempt:** Ralink RT5370-based adapter (small nano dongle). The `rt2800usb` driver is mainlined and doesn't need external firmware blobs.

---

## Diagnostics checklist (run over UART)

```bash
# Kernel capabilities
uname -r                                        # should be 4.4.194
ls /proc/modules                                # exists → modules supported
gunzip -c /proc/config.gz | grep CONFIG_MODULES # should be =y

# USB
ls /sys/class/udc                               # rear USB-C gadget capability
dmesg | grep -i "usb\|hub\|hid\|keyboard"      # USB enumeration

# Network interfaces
ls /sys/class/net                               # lo only? or eth0 too?
ifconfig -a                                     # all interfaces

# After plugging in USB Ethernet dongle:
dmesg | tail -20                               # driver probe messages
lsusb                                           # USB device IDs (need matching driver)
```
