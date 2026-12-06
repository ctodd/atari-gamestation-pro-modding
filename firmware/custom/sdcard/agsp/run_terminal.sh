#!/bin/ash
# run_terminal.sh — launch yaft framebuffer terminal on the AGSP
#
# Called from start_local_sd.sh when game_type 99 is selected:
#   case "$GAME_TYPE" in
#     99) /sdcard/agsp/run_terminal.sh ;;
#
# Displays a full-screen terminal on the HDMI output.
# Requires: a USB-A keyboard plugged into a front USB-C port via adapter.
# Requires: /sdcard/agsp/bin/yaft  (build with: make terminal && make deploy)
#
# Controls:
#   Alt+F1  through  Alt+F8 : switch virtual consoles (if supported)
#   Ctrl+Alt+T              : start new shell (yaft built-in shortcut)
#   Ctrl+D or 'exit'        : return to AGSP frontend
#
# To load kernel modules from this terminal:
#   insmod /sdcard/modules/usbnet.ko
#   insmod /sdcard/modules/r8152.ko   # for Realtek USB Ethernet
#   insmod /sdcard/modules/asix.ko    # for ASIX USB Ethernet
#   ifconfig eth0 up && udhcpc        # get DHCP
#   dropbear -F -p 22 &               # start SSH server (if installed)

YAFT=/sdcard/agsp/bin/yaft
SHELL=/bin/ash

# Check the binary exists
if [ ! -x "$YAFT" ]; then
    echo "ERROR: $YAFT not found."
    echo "Build it in the dev container:"
    echo "  make terminal"
    echo "  # then copy yaft to /sdcard/agsp/bin/ on the SD card"
    sleep 5
    exit 1
fi

# Set terminal environment
export TERM=linux
export HOME=/tmp
export PATH=/sdcard/agsp/bin:/sdcard/agsp/scripts:/bin:/sbin:/usr/bin:/usr/sbin:$PATH

# Optional: load terminal font if yaft supports it
# export YAFT_FONTS=/sdcard/agsp/fonts

# Clear framebuffer (black screen before yaft takes over)
dd if=/dev/zero of=/dev/fb0 bs=4k count=256 2>/dev/null || true

# Launch yaft with ash
# yaft arguments: [-h] [-v] [-c COLUMN] [-r ROW] [-f FONTFILE] SHELL [ARGS...]
exec "$YAFT" "$SHELL"
