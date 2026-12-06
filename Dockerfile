# ─────────────────────────────────────────────────────────────────────────────
# Atari Gamestation Pro — Development Container
#
# Target device: Rockchip RK3032, ARMv7 hard-float, Linux 4.4.194
# Build host:    amd64 or arm64 (auto-detected via uname -m)
# Base:          Ubuntu 22.04 LTS
# ─────────────────────────────────────────────────────────────────────────────
FROM ubuntu:22.04
LABEL org.opencontainers.image.title="agsp-dev"
LABEL org.opencontainers.image.description="Cross-compilation and retro-dev toolchain for the Atari Gamestation Pro"

ARG DEBIAN_FRONTEND=noninteractive

# ── 1. System packages ────────────────────────────────────────────────────────
RUN apt-get update && apt-get install -y --no-install-recommends \
    # Build essentials
    build-essential cmake ninja-build pkg-config make \
    autoconf automake libtool \
    git wget curl ca-certificates \
    file xxd vim less \
    # ARM cross-compiler (GCC 11; arm64 and amd64 hosts both supported by Ubuntu 22.04)
    gcc-arm-linux-gnueabihf \
    g++-arm-linux-gnueabihf \
    binutils-arm-linux-gnueabihf \
    # Firmware analysis
    squashfs-tools \
    e2tools \
    gdisk \
    parted \
    fdisk \
    device-tree-compiler \
    abootimg \
    p7zip-full \
    # Data tools
    sqlite3 \
    # Scripting
    python3 python3-pip python3-dev \
    perl \
    # 6502 / Atari dev
    cc65 \
    # libusb (rkdeveloptool)
    libusb-1.0-0-dev libudev-dev \
    # SDL2 (for native ARM apps and core testing)
    libsdl2-dev libsdl2-image-dev libsdl2-ttf-dev libsdl2-mixer-dev \
    # Misc
    unzip rsync \
  && rm -rf /var/lib/apt/lists/*

# ── 2. Cross-compiler note ────────────────────────────────────────────────────
# The firmware was built with Linaro GCC 6.3.1 / glibc ~2.23 (x86_64 host only).
# This image uses the Ubuntu arm64 package gcc-arm-linux-gnueabihf (GCC 11.x),
# which produces compatible armv7hf code. The glibc version floor matters more
# than the GCC version for binary compatibility with the device.
#
# Pin glibc for Rust binaries:
#   cargo zigbuild --target armv7-unknown-linux-gnueabihf.2.24
#
# To use Linaro 6.3.1 exactly, build this image on an x86_64 host and add:
#   wget https://releases.linaro.org/components/toolchain/binaries/6.3-2017.02/\
#        arm-linux-gnueabihf/gcc-linaro-6.3.1-2017.02-x86_64_arm-linux-gnueabihf.tar.xz

# ── 3. rkdeveloptool ──────────────────────────────────────────────────────────
# Rockchip USB flashing tool.
# Note: USB passthrough from macOS Docker is unavailable; rkdeveloptool is
# installed on the macOS host (via scripts/setup-local.sh) for actual flashing.
# In the container it is used for disk-image inspection (gdisk, dd, etc.).
RUN git clone --depth 1 \
        https://github.com/rockchip-linux/rkdeveloptool \
        /tmp/rkdeveloptool \
  && cd /tmp/rkdeveloptool \
  && autoreconf -fi \
  && ./configure \
  && make -j"$(nproc)" \
  && make install \
  && rm -rf /tmp/rkdeveloptool

# ── 4. dasm assembler ─────────────────────────────────────────────────────────
# Primary assembler used by batari Basic (2600) and 7800basic (7800).
RUN git clone --depth 1 https://github.com/dasm-assembler/dasm /tmp/dasm \
  && cd /tmp/dasm \
  && make -j"$(nproc)" \
  && cp src/dasm /usr/local/bin/dasm \
  && rm -rf /tmp/dasm

# ── 5. wasmtime ───────────────────────────────────────────────────────────────
# Required to run batari Basic and 7800basic — both ship as WASM binaries.
RUN curl -sSf https://wasmtime.dev/install.sh | bash \
  && ln -s /root/.wasmtime/bin/wasmtime /usr/local/bin/wasmtime

# ── 6. batari Basic + 7800basic (WASM via Atari Dev Studio) ──────────────────
# Atari Dev Studio (VS Code extension) bundles WASM builds of both compilers.
# We sparse-checkout only the compiler directories (~2 MB) rather than the
# full extension repo.
RUN git clone --filter=blob:none --no-checkout --depth 1 \
        https://github.com/chunkypixel/atari-dev-studio \
        /tmp/ads \
  && cd /tmp/ads \
  && git sparse-checkout init --cone \
  && git sparse-checkout set \
        out/bin/compilers/bB \
        out/bin/compilers/7800basic \
  && git checkout \
  && cp -r out/bin/compilers/bB      /opt/batariBasic \
  && cp -r out/bin/compilers/7800basic /opt/7800basic \
  && chmod +x /opt/batariBasic/2600basic.sh \
              /opt/7800basic/7800basic.sh \
  && rm -rf /tmp/ads

# ── 7. libretro API header ────────────────────────────────────────────────────
# Needed to build custom libretro cores (.so) for the AGSP.
RUN wget -qO /usr/local/include/libretro.h \
    "https://raw.githubusercontent.com/libretro/libretro-common/master/include/libretro.h"

# ── 8. Python packages ────────────────────────────────────────────────────────
RUN pip3 install --no-cache-dir \
    pyserial \
    construct

# ── 9. Rust + ARMv7 target ────────────────────────────────────────────────────
# For native-binary and libretro-core development in Rust.
ENV RUSTUP_HOME=/opt/rustup \
    CARGO_HOME=/opt/cargo
RUN curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | \
      sh -s -- -y --no-modify-path --profile minimal \
  && /opt/cargo/bin/rustup target add armv7-unknown-linux-gnueabihf

# ── 10. Zig ───────────────────────────────────────────────────────────────────
# Required by cargo-zigbuild to target specific glibc versions.
# Use: cargo zigbuild --target armv7-unknown-linux-gnueabihf.2.24
ARG ZIG_VERSION=0.13.0
RUN set -eux; \
    HOST_ARCH="$(uname -m)"; \
    wget -qO /tmp/zig.tar.xz \
        "https://ziglang.org/download/${ZIG_VERSION}/zig-linux-${HOST_ARCH}-${ZIG_VERSION}.tar.xz"; \
    tar -xf /tmp/zig.tar.xz -C /opt; \
    ln -s "/opt/zig-linux-${HOST_ARCH}-${ZIG_VERSION}/zig" /usr/local/bin/zig; \
    rm /tmp/zig.tar.xz

# ── 11. cargo-zigbuild ────────────────────────────────────────────────────────
RUN /opt/cargo/bin/cargo install --locked cargo-zigbuild

# ── Environment ───────────────────────────────────────────────────────────────
ENV PATH="/opt/cargo/bin:/opt/batariBasic:/opt/7800basic:/root/.wasmtime/bin:$PATH"

# Standard cross-compile flags
ENV CROSS_COMPILE=arm-linux-gnueabihf-
ENV ARCH=arm

# Cross-compiler paths (aliased as LINARO_* for Makefile / script compatibility)
ENV LINARO_CC=/usr/bin/arm-linux-gnueabihf-gcc
ENV LINARO_CXX=/usr/bin/arm-linux-gnueabihf-g++
ENV LINARO_STRIP=/usr/bin/arm-linux-gnueabihf-strip

# batari Basic runtime location (required by 2600basic.sh)
ENV bB=/opt/batariBasic

# Rust cross-compilation linker hint (also set in .cargo/config.toml)
ENV CC_armv7_unknown_linux_gnueabihf=arm-linux-gnueabihf-gcc
ENV AR_armv7_unknown_linux_gnueabihf=arm-linux-gnueabihf-ar

WORKDIR /workspace
CMD ["/bin/bash"]
