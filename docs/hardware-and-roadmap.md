# My Arcade Atari Gamestation Pro: Hardware, Lineage, Custom Firmware, PCUAE and a Modding Roadmap

The Atari Gamestation Pro (AGSP) is a Rockchip RK3032 ARM Linux box running a vendor-modified RetroArch, not an Allwinner device like Retro Games Ltd's THEC64/THEA500 family, and "Brad from the 80s'" custom firmware (v1.30c) is not paywalled: it was posted publicly on the AtariAge forum on February 13, 2024 as a free attachment (a free forum account may be needed to download), with no separate source repository.\[1\] The practical modding stack for a Linux-savvy developer is: official 1.30 → Brad's 1.30c (which adds an SD-card `startup.sh` hook) → community tools and extra RetroArch cores layered via scripts → optionally PCUAE booted from USB/SD → UART and Rockchip MaskROM tools for real low-level work.

## TL;DR

- **Hardware:** RK3032 (2× Cortex-A7 @ 1.0 GHz, Mali-400 MP1 per the GadgetVersus spec sheet), 256 MB DDR3, roughly 256 MB SPI NAND, Linux 4.4.194 with a squashfs root, BusyBox, and a 2+-year-old RetroArch build with stock libretro cores plus "Jungle" MAME forks. Its closest relative is the Atari 2600+/7800+ (Rockchip RK3128), not THEC64/THEA500 (Allwinner A20/H6); what they share is the "ARM Linux + closed frontend + script hook from removable storage" pattern, which is exactly why PCUAE could be ported.
- **Custom firmware:** Brad's 1.30c is a patched copy of the official 1.30 image that mounts `/data` from an exFAT SD card and runs `/agsp/startup.sh`, letting you add games to the native menu via `games.ini` and run arbitrary shell scripts. It's freely posted on AtariAge, closed-source in practice, and neither My Arcade nor the modders have published GPL source.
- **Recommended path:** back up the flash with `rkdeveloptool` first, flash 1.30c, manage content with community tools (GSP Games manager, AGSP Scraper), add cores via `runme.sh`, use PCUAE on a separate card if you want multi-system "modes", build homebrew with Atari Dev Studio, and source ROMs only from your own carts, licensed collections, or homebrew. Avoid the RetroMiniStore "library" card; it is a paid bundle of unlicensed commercial ROMs.

---

## 1. Hardware: what the AGSP is built on

### Key specifications

| Component | Finding | Confidence / source |
|---|---|---|
| SoC | Rockchip RK3032, 2× ARM Cortex-A7 (ARMv7) @ 1.0 GHz, Mali-400 MP1 GPU (GadgetVersus spec sheet; 28 nm, Q2 2014), NEON, 128 KB L2 | High: boot log reads "Machine model: Rockchip RK3032 Dongle"; AtariAge hardware thread; lsusb in MaskROM shows "Fuzhou Rockchip … RK3036 in Mask ROM Mode" (RK3032/RK3036 share the boot ROM ID)\[2\]\[3\] |
| RAM | 256 MB DDR3 (Hynix H5TQ2G63FFR, 2 Gbit); kernel reports `Memory: 244548K/262144K` | High: boot log + chip ID\[2\]\[4\] |
| Storage | Winbond 25N02KV 2 Gbit (256 MB) SPI NAND, using Rockchip's `rkflash` driver | Medium: one AtariAge post claims a W25Q256JW NOR chip, but that is only 32 MB and can't hold the 215 MB firmware image, so the 4096kb teardown's 25N02KVZEIR reading is more credible\[4\]\[5\] |
| OS | Linux 4.4.194 (Rockchip BSP, built Dec 8 2023 by user "sunchip" with Linaro GCC 6.3.1), U-Boot (Android-style boot image), root filesystem `rootfstype=squashfs`, BusyBox `ash` userland, SDL2 2.0.7 | High: UART boot log on AtariAge\[2\]\[6\] |
| Software developer | TCRF credits "JungleTac Fuzhou"; code resembles Arcade1Up firmware | Medium\[7\] |
| Ports | Rear: USB-C power and HDMI. Front: two USB-C ports (for wired controllers; also used for USB sticks or controllers through adapters). Left side: microSD (Walmart's AGSP listing: "a microSD slot expandable up to 128GB") | High: Club386, Sound & Vision, XDA\[8\]\[9\]\[10\] |
| Wireless | Two 2.4 GHz proprietary joysticks with paddles (4×AA or USB-C). No Wi-Fi or Bluetooth on the console | High\[9\]\[11\]\[12\]\[13\] |
| Debug | 3-pin UART through-hole header, 115200 baud. Stock firmware shows nothing because serial is disabled in the device tree; on 1.30c you interrupt U-Boot (Ctrl-C) and run `fdt set serial0 status okay` then `boot` to see the kernel log | High: Spanner's post on AtariAge page 11\[2\]\[5\]\[14\] |
| Recovery | Holding the rear button at power-on enters Rockchip RockUSB/MaskROM. If U-Boot is broken, short the SPI flash CLK pin to ground (or bridge the two marked pads) to force MaskROM, then reflash over USB-C | High: AtariAge bricking thread + 4096kb's posts\[3\]\[15\]\[16\] |

### Emulator stack (stock)

RetroArch is the only emulation engine. Community analysis of the firmware (TCRF, and the Bootleg Games Central forum) found mostly unmodified libretro cores, plus three renamed MAME cores.\[17\] Each game's `game_type`, passed to the launch script, maps to a core:

- 1 NES (fceumm); 2 Genesis (genesis_plus_gx); 3 SNES (snes9x); 4 GB/GBC/GBA (mgba)\[18\]
- 5 Atari 2600 (stella2014); 15 standalone Stella (used for paddle games); 6 Atari 7800 (prosystem); 12 Atari 5200 (atari800, shipped with Altirra replacement BIOS)\[18\]
- 9/10/11 Arcade: "Jungle2014/Jungle2003/Jungle2016", which are renamed MAME 2014/2003/2016 libretro forks. Only Jungle2003 (MAME 0.78 romsets) works reliably.\[7\]\[18\]
- 13 Jaguar (virtualjaguar); 16 PC Engine/TG-16 (mednafen)\[18\]

The firmware update is just a full Rockchip image: `Firmware.img` contains a `data.img` partition holding the games and box art. You can open it with 7-Zip.\[17\]

### Firmware versions

- **1.20:** factory firmware (My Arcade's own AGSP product page lists both "Firmware Update v.1.20" and "Firmware Update v.1.30" as official downloads). SD support was minimal, with no subfolders or paddles for SD games.\[19\]
- **1.30 (My Arcade, 2024):** release notes list game instructions for each Atari game, updated menu navigation, aspect-ratio fixes for some arcade games, microSD enhancements, an FAQ in Settings, performance work, stereo audio fix (left and right speakers), and Factory Reset clearing the Recent tab.\[20\]
  - In practice it adds SD subfolders, PC Engine `.pce` support, and paddle support for SD 2600 games placed in an `Atari 2600 Paddle` folder.\[19\]
  - Flashing is **Windows-only** (driver + RKDevTool-style updater, paper-clip reset). On Linux, `rkdeveloptool` works as a drop-in.\[3\]\[16\]\[20\]
  - The binary contains an unfinished SD-card `update.img` path that currently fails.\[16\]
- **1.30c (Brad_from_the_80s, Feb 13 2024):** community firmware, covered in section 3.\[1\]
- **"Firmware_modified.img" (Mr_T, June 2025):** "1.30c with picture and menu mods, plus core updates", posted in the same AtariAge thread.\[21\]

---

## 2. Relationship to THEC64 / THEA500 / THE400 and other minis

| Device | Maker | SoC | RAM / storage | Recovery path |
|---|---|---|---|---|
| THEC64 Mini / THEC64 (Maxi) / THEVIC20 | Retro Games Ltd | Allwinner A20 (reported), Mali-400 MP2 | 256 MB / NAND | Allwinner FEL + UART |
| THEA500 Mini | Retro Games Ltd | Allwinner H6 (Cortex-A53, Mali-T720) | 512 MB DDR3 / 256 MB NAND | FEL (`sunxi-fel`), UART pads\[22\]\[23\] |
| THE400 Mini\[24\] | Retro Games Ltd | Allwinner H3 | 256 MB DDR3 / 128 MB eMMC (per heise) | —\[25\] |
| Atari 2600+ / 7800+ | Atari + PLAION | Rockchip RK3128 (quad Cortex-A7, Mali-400 MP2) | 256 MB DDR3 / 256 MB flash | Rockchip MaskROM\[26\]\[27\]\[28\]\[29\] |
| **Atari Gamestation Pro** | My Arcade (JungleTac) | **Rockchip RK3032** (2× Cortex-A7 @ 1.0 GHz, Mali-400 MP1) | 256 MB DDR3 / ~256 MB SPI NAND | Rockchip MaskROM |
| Atari Gamestation Go | My Arcade | Rockchip (reported), Linux 4.4.159 | — | RKDevTool\[30\]\[31\] |

**What is shared:**

- All are cheap ARM SoCs running a vendor Linux BSP (4.x kernels, BusyBox).
- Each has a closed, full-screen frontend: THECarousel on Retro Games units, the `/usr/bin/game` binary plus SQLite `games.db` on the AGSP.
- Each reads games and scripts from removable storage, and each has an unpopulated UART.
- The AGSP and 2600+ are the closest cousins. Both are ARMv7 Rockchip with Mali-400 and 256 MB RAM, built from Rockchip BSPs; the PCUAE author ported his 2600+ build to the AGSP first.\[32\]\[33\]

**What differs:**

- **SoC vendor.** Allwinner (THEC64 family) vs Rockchip (AGSP, 2600+). Recovery and flashing tools differ completely: FEL/`sunxi-fel` vs MaskROM/`rkdeveloptool`/RKDevTool.
- **Emulators.** Retro Games units use their own tuned emulators. The AGSP uses generic RetroArch cores, so adding systems is easier on the AGSP.
- **Update mechanism.** Retro Games units take signed updates from USB. AGSP updates are raw Rockchip images flashed over USB-C, which is why a modified image can be flashed so easily.
- **Openness.** The AGSP rootfs is squashfs inside a Rockchip image. The PCUAE author complains that rebuilding it is "made even more difficult by them using Rockchip".\[32\]

**Why PCUAE could be ported:**

- PCUAE is mostly prebuilt ARM Linux userland: emulators like VICE, Hatari, ZEsarUX and RetroArch, plus menus and shell scripts, launched from USB once a boot hook runs.
- On RGL machines the hook is a USB-stick autoboot exploit. On the AGSP, Brad's 1.30c provides an official-looking hook: `startup.sh` on the SD card runs as root at boot. The PCUAE author wrote on May 17, 2024: "Figured out I could use the startup.sh file in the AGSP custom firmware to boot PCUAE."\[33\]
- Because the AGSP exposes `/dev/fb0` and is ARMv7 like the 2600+, the 2600+ build could be reused.\[33\]

---

## 3. "Brad from the 80s" custom firmware (1.30c)

**Who:** AtariAge member Brad_from_the_80s, who previously released custom firmware for the AtGames Atari Flashback 9/9 Gold (Sept 2019), Flashback X (March 2020), Flashback 50th Anniversary (Jan 2023, updated July 2023), and Flashback 12 (Jan 2024). All use the same design: a `mount_sd.ini` flag file plus a `startup.sh` hook.\[34\]\[35\]\[36\]\[37\]

**Distribution:** It was posted publicly on Feb 13, 2024 in the AtariAge topic "Custom firmware for Atari Gamestation Pro" (topic 361263). The attachments are `Firmware-c.img` (215.5 MB), `agsp.zip`, `game_type.txt`, `class_type.txt`, and a CSV dump of `tbl_game`.\[1\]\[2\]

- Download counters later passed 1,100.\[38\]
- AtariAge is a free forum, not a paywall. Attachments may prompt for a free login; I could not confirm whether guests can download.
- There is no GitHub repo, no source tarball, and no licence file. Everything lives as forum attachments: the firmware, Torq's `agsp_enhance`, big_guitar's GSP Games manager, and Mr_T's modified image.
- GenXGrownUp's YouTube tutorial (video nQrVdZJ1d0M, "Atari Gamestation Pro COMMUNITY Firmware Update & Customization Tutorial") links straight to the AtariAge thread as the download location.\[39\]

**What it does, in Brad's own description:**

1. **Activation.** Put `/agsp/mount_sd.ini` on an **exFAT** SD card (FAT32 is not supported). On first boot it copies the internal `/data` partition (games, art, `games.db`) to the card, which takes about 40 s on a fast card, and remounts `/data` from the SD card.\[1\]\[2\]
2. **`startup.sh` hook.** This runs from `/agsp` on every boot (BusyBox ash).\[1\]\[2\]
   - If `/data/games.ini` is missing, it generates it from `games.db` with SQL piped through awk.\[1\]\[2\]
   - If the first line has `update_db=1`, it truncates the tables and re-imports with a small `ini2gamedb` binary, then resets the flag.\[1\]\[2\]
3. **Native-menu game additions.** Each `[RomName]` section sets `display_name`, `suffix`, `class_type` (which menu tab), `game_type` (which core), `timer` (the ROM path, a quirk of the schema), `about`, `controls`, `players`, `save`, and `vertical`. Box art is `.png`, screenshot `.jpg`, title banner `_title.png`; arcade games use four images plus the zip.\[1\]\[2\]
4. **Launch script on the SD card.** `start_local_sd.sh` now lives in `/data`, so you can route unused `game_type` IDs to new cores. Legacy `runme.sh` sourcing is kept.\[1\]\[2\]
5. **`dump_retro` flag.** Extracts the RetroArch binary and cores to the card for study.\[1\]\[2\]
6. **Recovery by deletion.** Remove `games.ini`, `games.db`, `/data`, or the `/agsp` folder to fall back step by step to stock behaviour.\[1\]\[2\]

It does **not** replace the UI or RetroArch; as Brad notes, "Right now it is stock". A from-scratch replacement UI was floated but never delivered.\[1\]

**GPL and licensing analysis:**

- The device ships GPLv2 software (Linux 4.4, BusyBox), GPLv3 RetroArch, and GPLv2 cores (Stella, ProSystem, atari800, mednafen).\[40\]\[41\]
- It also ships snes9x and Genesis Plus GX, whose licences forbid commercial use without permission. In its September 19, 2014 post "RetroArch, Libretro core license violations by Hyperkin's Retron5", libretro stated that Genesis Plus GX "has been licensed under a non-commercial license. It can therefore not be sold as, or part of, a commercial product" and that "SNES9x is licensed under a non-commercial license".
- The source-code obligation sits primarily with My Arcade as the distributor. AtariAge users report "MyArcade has never released the source code for any of their devices despite GPL Licenses". I found no public source release or documented GPL request outcome. A written GPL source request to My Arcade is legitimate and worth sending if you want the BSP.\[42\]
- Brad's image is a modified redistribution of My Arcade's full firmware, including their proprietary frontend and licensed game data. The legal risk lies in that redistribution more than in GPL compliance, which is likely why it lives only as a forum attachment with "no promises, no warranties."\[1\]\[2\]
- **Alternatives** to Brad's image if you prefer not to use it: stock 1.30 SD folders only; or build your own equivalent by unpacking the official image (Rockchip `afptool`/`rkImageMaker`, `unsquashfs`), adding a hook to an init script, and repacking. The latter is the same thing Brad did.

---

## 4. Customization and extension

### Software tiers

1. **Stock 1.30 SD loading** (lowest risk). Use an exFAT card with `Games/<System>` folders, choose "Micro" at the SD prompt, and browse by folder.\[2\] Supported extensions include `.a26/.a52/.a78`, NES/SNES/Genesis/GB(A), `.pce`, and MAME 2003 zips. There is no box art in the native menu.\[19\]
2. **1.30c + native-menu integration.** Use `games.ini` editing, or big_guitar's **GSP Games** Windows manager (versions 0.53–0.70, .NET), which edits `games.db` directly and adds "trigger" records to launch custom cores and configs.\[38\]\[43\]
   - **AGSP Scraper** (ags.wisestwaffle.dev, by devintyler, open-source Rust/Tauri, Windows 10/11 only) fetches box art, screenshots, title and menu art from ScreenScraper and SteamGridDB, and resizes them to the GSP's exact formats. It is a content-prep tool, not firmware.\[44\]\[45\]
3. **Extra systems via scripts.** Drop `*_libretro.so` cores (built for armv7hf and this glibc/SDL2 2.0.7) into `/sdcard/cores`, with configs in `/sdcard/racfg`, and route them through `runme.sh`/triggers. Community-proven so far:\[38\]\[46\]
   - Atari 800/XE (atari800), Atari ST (Hatari + TOS), ColecoVision (fbneo with `--subsystem cv`, or blueMSX), Intellivision, Odyssey 2, and PS1 under a newer RetroArch 1.18 build by GB_Baker.\[15\]\[21\]\[38\]\[47\]
   - That build adds an in-game RetroArch menu, save states, remaps, and autoconfig through `joypad_autoconfig_dir`.\[2\]\[47\]
   - Shared-library overrides work through `LD_LIBRARY_PATH=/sdcard/lib:/sdcard/usr/lib` after copying `/usr/lib` with its symlinks.\[6\]
4. **PCUAE** (section 7): a separate menu and emulator environment booted from USB or SD.
5. **Custom image engineering.** Unpack and repack the Rockchip image yourself and flash with `rkdeveloptool`; useful commands include `ppt` (partitions), `rfi` (flash info), and `ld` (list devices).\[48\]\[49\]

### Hardware mods

- **UART:** solder a 3-pin header and use a 3.3 V USB-serial adapter at 115200 baud; this gives U-Boot and kernel access on 1.30c. It is the single most valuable mod for a developer.\[2\]\[5\]
- **Controllers:** wired or dongle USB pads (Xbox-style, 8BitDo with receiver) work on the front USB-C ports via adapters. They are needed for 5200 keypad games and systems with many buttons; the stock joystick is limited.\[50\]
- **Storage:** exFAT microSD (128 GB cards confirmed by users). Files are listed in FAT directory order rather than sorted, so use `fatsort` to reorder.\[2\]\[42\]
- **Not available:** Wi-Fi and Bluetooth. Lightgun support isn't documented and the RK3032 is a weak platform for it.

### Risks

Bricking during flashing is real: users report dead units and "Download Boot Fail". Recovery is generally possible through MaskROM (rear button, or shorting SPI CLK to ground) plus the official 1.30 image, but one user's unit would not enter MaskROM at all.\[15\]\[32\]\[51\] Custom firmware almost certainly voids any warranty claim in practice. SD-card wear and exFAT corruption are minor risks; keep a backup of `/data`.

---

## 5. Building custom games

- **Toolchain.** Atari Dev Studio, a VS Code/VSCodium extension by chunkypixel, bundles batari Basic (2600), 7800basic (7800), the dasm assembler, and the Stella and A7800 emulators, with a sprite editor and sample learning centre. Recent compilers run on WASM via `wasmtime`, cross-platform.\[52\]\[53\]\[54\] For the 5200, use cc65's `atari5200` target or 6502 assembly, and test in Altirra/atari800.
- **Packaging for the AGSP.** Output `.a26` (2600) or `.a78` (7800, which needs a proper A78 header so ProSystem picks the right mapper). Copy it to `Games/Atari 2600` and so on, or put paddle games in `Atari 2600 Paddle`. On 1.30c, add a `games.ini` entry (`class_type=1`, `game_type=5` for 2600) plus three images to make it look first-party.\[1\]\[19\]
- **Compatibility caution.** The AGSP runs **stella2014** and ProSystem, which are old cores.\[18\] Validate in a period-appropriate core, not only current Stella. Modern ARM-coprocessor bankswitch schemes (DPC+/CDFJ) and newer 7800 features (e.g., POKEY, banksets) may not run. This is my inference from core ages, so test on device.
- **Community.** AtariAge's Homebrew, batari Basic and 7800 programming forums, the RevEng 7800basic release thread, and randomterrain.com's bB/7800basic guides.\[55\]

---

## 6. Finding ROMs legally

- **Dump your own carts.** INLretro or the open-source cart reader (OSCR) with Atari adapters handle 2600/5200/7800. The Retrode is discontinued and its 2600 plug-in was a DIY design. In the US, an archival or "essential step" copy of software you own is defensible; downloading a copy, even of a game you own, is not.\[56\]\[57\]\[58\]\[59\]\[60\]
- **Licensed collections.** Atari Vault (which Atari announced on Nov 9, 2022 it would retire in favour of Atari 50, and which was pulled from Steam sale on Nov 10, 2022) stored ROMs unencrypted. Community tools extract about 82 2600, 16 5200 and 12 arcade ROMs, though EULA terms still apply. Atari 50's ROMs are encrypted, and extracting them involves decryption that may count as DRM circumvention under DMCA §1201. Avoid it.
- **The built-in library.** The AGSP's own licensed library (per XStreamed.tv's review: "82 Atari 2600 games, 7 Atari 5200 games, 10 Atari 7800 games, and 39 Atari Arcade games", 138 Atari titles, plus 63 bonus 8-bit, 16-bit and arcade games for 201 total) already sits in `/data`. 1.30c copies them to your SD card, and they are yours to use on the device.
- **Homebrew and authorised free releases.** Many AtariAge homebrews are sold on cart or released freely by their authors.
- **Atari 2600+ ecosystem.** New licensed carts (Atari, Activision re-releases, homebrew) can be dumped with your own hardware.
- **RetroMiniStore "Gamestation Pro Library" ($85, down from $95):** a preloaded microSD with "complete sets" for 2600/5200/7800, NES/Famicom, SMS/GG, GB/GBC/GBA, Genesis, PCE/TG16, SNES/SFC/Satellaview, MAME and Sega CD.\[61\]
  - It disclaims affiliation with Atari or My Arcade and calls itself "free downloadable content", but full commercial libraries of Nintendo and Sega titles are not free content.\[61\]
  - This is selling unlicensed copyrighted ROMs. The buyer's risk is mostly ethical and legal exposure rather than technical, plus "not all games guaranteed to work."\[61\]
  - **Recommendation: don't buy it.** Everything it does technically is a folder copy you can do yourself.

---

## 7. PCUAE on the AGSP, and the overall mod paradigm

**What it is.** PCUAE (Project Carousel USB Adventure Edition) is by spannernick (also known as Spanner) and Wizart. It is a large, Windows-installer-based package that turns Retro Games Ltd minis (and now Atari devices) into multi-mode machines.\[62\]\[63\] It provides:

- A BIOS-like boot menu (hold an F-key or button combination).\[64\]
- "Modes": C64/VICE variants, Amiga, Atari ST (Hatari/RetroArch with TOS or EmuTOS selection), DOS, SNES, Sega, PSX, ZX Spectrum (ZEsarUX), a RetroArch mode, and Atari 8-bit.\[64\]\[65\]\[66\]
- A `START-MY-OWN-GAME` drop folder that auto-files games into the right mode.\[66\]
- A themed AGSP game menu ("LCA Edition") and joystick support in its menus.\[2\]\[14\]\[67\]
- I found no confirmation of a KODI mode on the AGSP.

**Versions and downloads:**

- AGSP support arrived with the v4.4–4.5 series (2024).\[66\]
- The site lists **PCUAE v6.1.0 AGSP Edition** (2 GB, published 27/09/2025) and a separate **AGSP Boot files for on-SD-card setup** (166 MB, v6.1.0).\[64\]
- GitHub (CommodoreOS/PCUAE) shows **v7.0.0** as latest, with a `pcuae-v7.0.0-atari-gamestation-pro-extension-pack.exe` (1.66 GB) uploaded 2026-07-25. v7.1.0 is announced as "coming soon".\[62\]\[68\]
- Mac/Linux `.img` builds exist for some editions.\[69\]

**Installation model** (both methods need the SD boot files):

1. Install PCUAE AGSP Edition to a USB stick or SD card with the Windows setup `.exe`. The author says the antivirus warnings are false positives; verify the SHA-256 hashes listed on GitHub and run the installer in a VM.\[64\]
2. Run `agsp-boot-files-for-on-the-sdcard-setup.exe` (from the `START-PCUAE-ON-AGSP` folder) targeting an **exFAT microSD**. This always goes on the SD card, even when PCUAE itself is on USB.\[66\]\[70\]
3. Boot with the SD card inserted (and the USB stick in a front port via a USB-C adapter). The AGSP shows its new boot screen, then PCUAE, which asks "Storage" or "SD Card".\[70\]

**How it relates to stock and Brad's firmware:**

- PCUAE does **not** flash anything. It runs from removable media through the `startup.sh` hook that Brad's 1.30c provides, and the boot-files package uses the same `agsp`/`data` folder layout.\[33\]\[71\]
- Treat 1.30c as a prerequisite. That's inferred from the author's own description of the boot method; confirm in the bundled PDF.
- Pull the card and the AGSP boots stock.
- PCUAE's licence is custom ("free for non commercial use, NOT to SELL"), not open source.\[14\]

### The mod paradigm compared

| Approach | What changes | Pros | Cons |
|---|---|---|---|
| Stock 1.30 + SD folders | Nothing | Zero risk, official | Folder browsing only, few systems, no art |
| Brad 1.30c (+ GSP Games, AGSP Scraper) | One reflash of a patched vendor image | Native-menu integration, root shell hook, fully reversible by removing the SD card | Closed binary, forum-only distribution, Windows-centric tools |
| Scripted cores / RetroArch 1.18 | Files on SD only (needs 1.30c) | Many more systems, modern RA features | Manual configs, weak CPU limits 16-bit+ performance |
| PCUAE (USB/SD boot) | Files on SD/USB only (needs hook) | Polished multi-mode environment, big community | Huge Windows installers, opaque scripts, non-OSS licence, swaps the AGSP UI |
| Custom image / UART / hardware | Flash contents, soldering | Full control, real debugging, own BSP | Brick risk (recoverable via MaskROM), no vendor source |

---

## Recommendations (for a Linux/networking-strong developer)

1. **Back up first.** Enter MaskROM (hold the rear button while connecting USB-C) and use `rkdeveloptool` on Linux. Read the partition table and dump the whole flash.\[49\] Keep the official 1.30 image alongside the dump.\[48\]
2. **Solder the UART header** before experimenting. Learn the U-Boot `fdt set serial0 status okay` trick on 1.30c.
3. **Flash 1.30c** using `rkdeveloptool` or the Windows tool, and use a dedicated exFAT card. Put `/agsp` and your `games.ini` under git on your PC and sync to the card, so your config is reproducible.
4. **Extend via scripts, not reflashes.** Cross-compile armv7hf cores against the device's glibc and SDL2 2.0.7 (Linaro GCC 6.x sysroot pulled from the dumped rootfs), test with `LD_LIBRARY_PATH` overrides, and route new `game_type` IDs in `start_local_sd.sh`.\[6\]
5. **Try PCUAE on a second SD card**, not your main one, so you can switch environments by swapping cards.
6. **Optionally send My Arcade a written GPL source request** for the kernel/BSP; it would make a clean, distributable custom image possible.
7. **Homebrew pipeline:** Atari Dev Studio → Stella/A7800 → stella2014/ProSystem sanity check → SD card + `games.ini` + AGSP Scraper art.
8. **Content:** dump your own carts, use the built-in licensed library and homebrew, and skip preloaded ROM cards.

## Caveats

- Hardware details come largely from community teardowns and boot logs, not vendor documentation. The flash-chip identity is disputed. THEC64's SoC is "reported", and RGL hardware details vary between sources.
- Whether AtariAge requires a free login to download attachments was not verified.
- The claim that PCUAE requires 1.30c is inferred from the author's statement about the boot hook; check the current PDF.
- Legal notes are general and US-centric, not legal advice; backup and circumvention rules vary by country.
- PCUAE and community tools ship as Windows executables from forums and personal sites; treat them as untrusted code.

## Sources

1. [Custom firmware for Atari Gamestation Pro - Atari Gamestation Go/Pro - AtariAge Forums](https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/)
2. [Custom firmware for Atari Gamestation Pro - Page 11 - Atari Gamestation Go/Pro - AtariAge Forums](https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/page/11/)
3. [Gamestation Pro Windows only Firmware update - Atari Gamestation Go/Pro - AtariAge Forums](https://forums.atariage.com/topic/357994-gamestation-pro-windows-only-firmware-update/)
4. [Custom firmware for Atari Gamestation Pro - Page 9 - Dedicated Systems - AtariAge Forums](https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/page/9/)
5. [Running DOOM on the MyArcade Atari Plug n' Play](https://4096kb.gay/posts/myarcadedoom)
6. [Gamestation Pro - Page 52 - Atari Gamestation Go/Pro - AtariAge Forums](https://forums.atariage.com/topic/354966-gamestation-pro/page/52/)
7. [Atari Gamestation Pro - The Cutting Room Floor](https://tcrf.net/Atari_Gamestation_Pro)
8. [Atari Gamestation Pro Retro Game Console Review](https://www.soundandvision.com/content/atari-gamestation-pro-retro-game-console-review)
9. [MyArcade and Atari team up and launch GameStation Pro featuring 200+ retro classics](https://www.club386.com/myarcade-and-atari-team-up-and-launch-gamestation-pro-featuring-200-retro-classics/)
10. [Atari Gamestation Pro review: Niche nostalgic play for those who grew up with Atari consoles](https://www.xda-developers.com/atari-gamestation-pro-review/)
11. [Atari Gamestation Pro - Best Buy](https://www.bestbuy.com/site/my-arcade-atari-gamestation-pro-black/6560353.p)
12. [My Arcade® Releases the Atari® Gamestation Pro with 200+ Games](https://atari.com/blogs/newsroom/my-arcade-releases-the-atari-gamestation-pro-with-200-games)
13. [Atari Gamestation Pro Retro Video Game Console with 200+ Built-In Games - Walmart.com](https://www.walmart.com/ip/GameStation-Pro-Atari-Retro-Video-Game-System-200-Games-DGUNL-7012/2856400375)
14. [Custom firmware for Atari Gamestation Pro - Page 14 - Atari Gamestation Go/Pro - AtariAge Forums](https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/page/14/)
15. [Gamestation Pro - Page 47 - Atari Gamestation Go/Pro - AtariAge Forums](https://forums.atariage.com/topic/354966-gamestation-pro/page/47/)
16. [Gamestation Pro - Page 46 - Atari Gamestation Go/Pro - AtariAge Forums](https://forums.atariage.com/topic/354966-gamestation-pro/page/46/)
17. [Atari Gamestation Pro analysis](http://bootleg.games/BGC_Forum/index.php?topic=3218.0)
18. [Gamestation Pro - Page 42 - Atari General - AtariAge Forums](https://forums.atariage.com/topic/354966-gamestation-pro/page/42/)
19. [Atari Gamestation Pro Firmware 1.30 Update OUT NOW!](https://forums.atari.io/topic/8943-atari-gamestation-pro-firmware-130-update-out-now-full-tutorial-changes/)
20. [Gamestation Pro Firmware 1.30](https://myarcade.com/pages/atari-gamestation-firmware-upgrade-to-v-1-3-only)
21. [Custom firmware for Atari Gamestation Pro - Page 31 - Atari Gamestation Go/Pro - AtariAge Forums](https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/page/31/)
22. [THEA500 Mini Specs](https://thec64community.online/thread/971/thea500-mini-specs)
23. [THEA500 Mini Fell rescue boot](https://projectcarouselusb.eu/thea500-mini-fell-rescue-boot/)
24. [THE400 Mini is a Teeny Tiny Modern Atari 400 Computer - GameSpace.com](https://gamespace.com/all-articles/news/the400-mini-is-a-teeny-tiny-modern-atari-400-computer/)
25. [Retro console test: The400 Mini emulates Atari's 8-bit family](https://www.heise.de/en/tests/Retro-console-test-The400-Mini-emulates-Atari-s-8-bit-family-9691426.html?seite=2)
26. [What is the Atari 2600+ and where can you buy one?](https://www.pocket-lint.com/what-is-the-atari-2600-where-can-you-buy-one/)
27. [A new Atari 2600 console with HDMI has emerged, and it runs original cartridges](https://www.gamesradar.com/a-new-atari-2600-console-with-hdmi-has-emerged-and-it-runs-original-cartridges/)
28. [Atari 2600+ Hardware - Atari 2600+/7800+ - AtariAge Forums](https://forums.atariage.com/topic/357064-atari-2600-hardware/)
29. [Atari 2600+ - Official Atari Video Game Consoles](https://atari.com/products/atari-2600-plus)
30. [Atari Gamestation Go - Custom Firmware / Product Enhancement - Page 29 - Atari Gamestation Go/Pro - AtariAge Forums](https://forums.atariage.com/topic/385593-atari-gamestation-go-custom-firmware-product-enhancement/page/29/)
31. [Atari Gamestation Go - Custom Firmware / Product Enhancement - Atari Gamestation Go/Pro - AtariAge Forums](https://forums.atariage.com/topic/385593-atari-gamestation-go-custom-firmware-product-enhancement/)
32. [About the Atari Gamestation Pro](https://thec64community.online/thread/1705/atari-gamestation-pro)
33. [PCUAE is Coming to the Atari Gamestation Pro](https://thec64community.online/thread/1700/pcuae-coming-atari-gamestation-pro)
34. [Atari Flashback 12 Custom Firmware for USB roms and boxart - AtGames Flashback and Portable Consoles - AtariAge Forums](https://forums.atariage.com/topic/360361-atari-flashback-12-custom-firmware-for-usb-roms-and-boxart/)
35. [AtGames Flashback and Portable Consoles - AtariAge Forums](https://forums.atariage.com/forum/69-atgames-flashback-and-portable-consoles/)
36. [Flashback 9 Gold CFW to load roms and boxart from SD - AtGames Flashback and Portable Consoles - AtariAge Forums](https://forums.atariage.com/topic/296676-flashback-9-gold-cfw-to-load-roms-and-boxart-from-sd)
37. [Atari Flashback 50th Anniversary UPDATED CFW for USB roms, boxart, Nexus - AtGames Flashback and Portable Consoles - AtariAge Forums](https://forums.atariage.com/topic/352763-atari-flashback-50th-anniversary-updated-cfw-for-usb-roms-boxart-nexus/)
38. [Custom firmware for Atari Gamestation Pro - Page 19 - Atari Gamestation Go/Pro - AtariAge Forums](https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/page/19/)
39. [Atari Gamestation Pro COMMUNITY Firmware Update & Customization Tutorial!](https://genxgrownup.com/atari-gamestation-pro-community-firmware-update-customization-tutorial/)
40. [Licenses - Libretro Docs](https://docs.libretro.com/development/licenses/)
41. [Core Development Overview - Libretro Docs](https://docs.libretro.com/development/cores/developing-cores/)
42. [What to expect when you're expecting an Atari Gamestation Go - Atari Gamestation Go/Pro - AtariAge Forums](https://forums.atariage.com/topic/388541-what-to-expect-when-youre-expecting-an-atari-gamestation-go/)
43. [Custom firmware for Atari Gamestation Pro - Page 4 - Dedicated Systems - AtariAge Forums](https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/page/4/)
44. [GitHub - devintyler/ags-scraper: Atari Gamestation scraper for box art, currently only supporting Gamestation Pro. · GitHub](https://github.com/devintyler/ags-scraper)
45. [AGSP Scraper — Artwork for your Gamestation Pro ROMs](https://ags.wisestwaffle.dev/)
46. [Custom firmware for Atari Gamestation Pro - Page 26 - Atari Gamestation Go/Pro - AtariAge Forums](https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/page/26/)
47. [Custom firmware for Atari Gamestation Pro - Page 27 - Dedicated Systems - AtariAge Forums](https://forums.atariage.com/topic/361263-custom-firmware-for-atari-gamestation-pro/page/27/)
48. [Gamestation Pro - Page 45 - Atari General - AtariAge Forums](https://forums.atariage.com/topic/354966-gamestation-pro/page/45/)
49. [4096kb - AtariAge Forums](https://forums.atariage.com/profile/85454-4096kb/)
50. [Atari GameStation Pro (GSP) System](https://www.consolemania.com/reviews/atari-gamestation-pro-gsp-system.html)
51. [May have accidentally bricked my Atari Gamestation Pro... How to fix? - Atari General - AtariAge Forums](https://forums.atariage.com/topic/358872-may-have-accidentally-bricked-my-atari-gamestation-pro-how-to-fix/)
52. [GitHub - chunkypixel/atari-dev-studio: Homebrew game creation for the Atari 8-bit consoles (VS Code Extension) · GitHub](https://github.com/chunkypixel/atari-dev-studio)
53. [Atari Dev Studio for Homebrew Development \[Release\] - Homebrew Discussion - AtariAge Forums](https://atariage.com/forums/topic/290365-atari-dev-studio-for-homebrew-development-release/)
54. [Code Faster With The Atari Dev Studio](https://8blit.com/s01e08/)
55. [Atari 7800 Basic Lessons 1-3](https://intotheverticalblank.com/2025/07/02/atari-7800-basic-lessons-1-3/)
56. [Ripping ROMs from Physical Media](https://wiki.provenance-emu.com/using-provenance/roms/ripping-roms)
57. [wiki/installation-and-usage/roms/ripping-roms.md at master · Provenance-Emu/wiki · GitHub](https://github.com/Provenance-Emu/wiki/blob/master/installation-and-usage/roms/ripping-roms.md)
58. [Retrode](https://en.wikipedia.org/wiki/Retrode)
59. [Are Emulator Frontends Legal? BIOS and ROM Backup Rules](https://www.itechguides.com/retroarch-bios-files-and-roms-what-can-you-legally-use/)
60. [Legal Retro Handhelds: Own Games, Own Files](http://nerdic.news/hardware/retro-handheld-emulation-hardware-legal-guide/)
61. [MyArcade Gamestation Pro Library - Add Thousands of Games to your System - RetroMini Store](https://www.retroministore.com/product/atari-gamestation-pro-library-add-thousands-of-games-to-your-system/)
62. [PCUAE](https://projectcarouselusb.eu/)
63. [PCUAE/README.md at main · CommodoreOS/PCUAE · GitHub](https://github.com/CommodoreOS/PCUAE/blob/main/README.md)
64. [PCUAE AGSP Edition – PCUAE](https://projectcarouselusb.eu/pcuae-agsp-edition/)
65. [atari-machine-edition-zone/README.md at main · CommodoreOS/atari-machine-edition-zone · GitHub](https://github.com/CommodoreOS/atari-machine-edition-zone/blob/main/README.md)
66. [NEW! PCUAE v4.5.1 (r2)](https://projectcarouselusb.eu/new-pcuae-v4-5-0/)
67. [PCUAE v4.5.0 Downloads](https://projectcarouselusb.eu/pcuae-v4-5-0-downloads/)
68. [Releases · CommodoreOS/PCUAE · GitHub](https://github.com/CommodoreOS/PCUAE/releases)
69. [Download Category: PCUAE-MAC/LINUX](https://projectcarouselusb.eu/sdm_categories/pcuae-mac-linux/)
70. [\*\*\*PCUAE Walkthrough for the Atari Gamestation Pro\*\*\*](https://thec64community.online/thread/1934/pcuae-walkthrough-atari-gamestation-pro)
71. [PCUAE for Atari Gamestation Pro - Atari Gamestation Go/Pro - AtariAge Forums](https://forums.atariage.com/topic/368539-pcuae-for-atari-gamestation-pro/)
