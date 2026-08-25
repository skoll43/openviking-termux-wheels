# Termux Package Recipe for openviking

Work-in-progress recipe for submitting **OpenViking** to the official
[termux-packages](https://github.com/termux/termux-packages) repository.

## Status

- [x] `build.sh` skeleton (deps + flags)
- [x] libpython-link fix (the critical import-time fix)
- [x] LTO / target-cpu removal (rustc 1.98 ICE)
- [x] grpcio android branch patch
- [x] tree-sitter sdist scanner patches
- [x] machine-uid android patch
- [x] s3/redis feature removal (not needed on device)
- [ ] Docker-based termux build system integration
- [ ] SHA256 checksum verification
- [ ] Automated import smoke tests

## Sketch (`packages/openviking/build.sh`)

```bash
TERMUX_PKG_HOMEPAGE=https://openviking.ai
TERMUX_PKG_DESCRIPTION="Agent-native context database (tiered memory stack)"
TERMUX_PKG_LICENSE="AGPL-3.0"
TERMUX_PKG_MAINTAINER="@you"
TERMUX_PKG_VERSION="0.4.13"
TERMUX_PKG_SRCURL=https://files.pythonhosted.org/packages/source/o/openviking/openviking-0.4.13.tar.gz
TERMUX_PKG_DEPENDS="python, clang, cmake, rust, openssl, libxml2, libxslt, libjpeg-turbo, libpng, libwebp, libtiff"
TERMUX_PKG_BUILD_IN_SRC=true

termux_step_pre_configure() {
    export ANDROID_API_LEVEL=24
    export CC=clang
    export CXX=clang++
    export LDFLAGS="-L$TERMUX_PREFIX/lib -lpython3.14"
    export RUSTFLAGS="-C link-arg=-L$TERMUX_PREFIX/lib -C link-arg=-lpython3.14"
    export CARGO_PROFILE_RELEASE_LTO=false
    export CARGO_PROFILE_RELEASE_OPT_LEVEL=2
    export CARGO_BUILD_JOBS=$(( $(nproc) / 2 ))
    # Note: NO -C target-cpu=native, NO LTO (rustc 1.98 ICE)
}

termux_step_make() {
    # build deps as wheels first (see GUIDE.md for the full list + patches)
    python -m pip wheel --no-deps -w wheels/ \
        pyyaml cffi markupsafe regex argon2-cffi-bindings brotli lxml pillow \
        pydantic-core xxhash jiter rpds-py cryptography fastuuid tiktoken \
        tree-sitter tree-sitter-language-pack grpcio tokenizers \
        # ... (full list + sdist patches in GUIDE.md)
}

termux_step_make_install() {
    python -m pip install --no-build-isolation --prefix "$TERMUX_PREFIX" .
}
```

## Known build issues (upstream reports)

| Issue | Upstream |
|-------|----------|
| tree-sitter sdist missing scanner.c / scanner.h | tree-sitter-python, tree-sitter-c-sharp, tree-sitter-lua, tree-sitter-typescript, tree-sitter-php |
| grpcio setup.py has no `android` branch (c-ares config) | grpc/grpc |
| machine-uid 0.5.4 unconditional `pub use machine_id` | Hanaasagi/machine-uid |
| openviking `s3`/`cache-redis` as default features | volcengine/OpenViking |

## Full guide

[GUIDE.md](../GUIDE.md)
