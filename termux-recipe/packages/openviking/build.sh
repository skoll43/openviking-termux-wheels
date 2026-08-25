#!/data/data/com.termux/files/usr/bin/bash
# Termux package recipe: openviking (WIP — wheels strategy)
#
# Strategy: build all binary dependencies as wheels first (they have no
# android wheels on PyPI), then install openviking itself with
# --no-build-isolation. See ../GUIDE.md for the full rationale.

TERMUX_PKG_HOMEPAGE=https://openviking.ai
TERMUX_PKG_DESCRIPTION="Agent-native context database (tiered memory stack, viking:// filesystem)"
TERMUX_PKG_LICENSE="AGPL-3.0"
TERMUX_PKG_MAINTAINER="@skoll43"
TERMUX_PKG_VERSION="0.4.13"
TERMUX_PKG_SRCURL="https://files.pythonhosted.org/packages/source/o/openviking/openviking-${TERMUX_PKG_VERSION}.tar.gz"
TERMUX_PKG_DEPENDS="python, clang, cmake, rust, openssl, libxml2, libxslt, libjpeg-turbo, libpng, libwebp, libtiff, zlib, libffi, mold, patchelf"
TERMUX_PKG_BUILD_IN_SRC=true
TERMUX_PKG_PYTHON_COMMON_DEPS="setuptools setuptools-scm wheel maturin"

termux_step_pre_configure() {
    # ---- rustc 1.98 ICE workarounds: NO -C target-cpu=native, NO LTO ----
    export ANDROID_API_LEVEL=24
    export CC=clang
    export CXX=clang++
    export CARGO_BUILD_JOBS=$(( $(nproc) / 2 ))
    export CARGO_TARGET_DIR="$TERMUX_PKG_TMPDIR/cargo-target"
    export CARGO_PROFILE_RELEASE_LTO=false
    export CARGO_PROFILE_RELEASE_OPT_LEVEL=2
    # ---- critical: link libpython into extensions (Py* data symbols) ----
    export LDFLAGS="-L$TERMUX_PREFIX/lib -lpython${TERMUX_PYTHON_VERSION}"
    export RUSTFLAGS="-C link-arg=-L$TERMUX_PREFIX/lib -C link-arg=-lpython${TERMUX_PYTHON_VERSION}"
    export PYO3_USE_ABI3_FORWARD_COMPATIBILITY=1
    export CFLAGS="-I$TERMUX_PREFIX/include -O3 -D__ANDROID_MIN_SDK_VERSION__=30"
    export CXXFLAGS="-I$TERMUX_PREFIX/include -O3 -D__ANDROID_MIN_SDK_VERSION__=30"
}

termux_step_make() {
    local W="$TERMUX_PKG_TMPDIR/wheels"; mkdir -p "$W"

    # --- C extensions ---
    pip wheel --no-deps -w "$W" \
        pyyaml==6.0.3 cffi==2.1.1 markupsafe==3.0.3 regex==2026.7.19 \
        argon2-cffi-bindings==26.1.0 brotli==1.2.0 lxml==6.1.2 pillow==12.3.0 \
        aiohttp==3.14.3 frozenlist==1.8.0 multidict==6.7.1 propcache==0.5.2 \
        yarl==1.24.5 protobuf==7.36.0

    # --- Rust extensions ---
    pip wheel --no-deps -w "$W" \
        maturin==1.15.0 pydantic-core==2.48.0 jiter==0.16.0 rpds-py==2026.6.3 \
        cryptography==50.0.0 fastuuid==0.14.0 xxhash==4.0.1 tiktoken==0.14.0 \
        tokenizers==0.23.1

    # --- tree-sitter (3 need scanner.c, 2 need scanner.h — see GUIDE.md Step 8) ---
    pip wheel --no-deps -w "$W" \
        tree-sitter==0.26.0 tree-sitter-javascript==0.25.0 tree-sitter-java==0.23.5 \
        tree-sitter-cpp==0.23.4 tree-sitter-rust==0.24.2 tree-sitter-go==0.25.0 \
        tree-sitter-language-pack==1.15.8

    # --- grpcio (patch setup.py: add android cares config branch) ---
    local G="$TERMUX_PKG_TMPDIR/grpcio"; mkdir -p "$G"
    pip download --no-deps --no-binary :all: grpcio==1.83.0 -d "$G"
    tar xzf "$G"/grpcio-1.83.0.tar.gz -C "$G"
    cd "$G/grpcio-1.83.0"
    sed -i '/config_openbsd/a\
if "android" in sys.platform:\
    CARES_INCLUDE += (os.path.join("third_party", "cares", "config_android"),)' setup.py
    pip wheel --no-deps --no-build-isolation -w "$W" .

    # --- patched tree-sitter sdists ---
    # (see GUIDE.md Step 8 — download scanner.c / scanner.h from upstream, rebuild)
}

termux_step_make_install() {
    local W="$TERMUX_PKG_TMPDIR/wheels"
    pip install --no-deps "$W"/*.whl

    # ---- patch openviking sdist: drop s3/redis default features + LTO ----
    cd "$TERMUX_PKG_SRCDIR"
    sed -i 's/^lto = true/lto = false/; s/^opt-level = 3/opt-level = 2/' src/Cargo.toml
    sed -i 's/^default = \["extension-module", "s3", "cache-redis"\]/default = ["extension-module"]/' src/crates/ragfs-python/Cargo.toml
    sed -i 's/^features = \["s3"\]/features = []/' src/crates/ragfs-python/pyproject.toml

    pip install --no-build-isolation --no-deps .
    pip install --no-build-isolation .
}
