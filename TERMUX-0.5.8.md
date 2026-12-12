# OpenViking 0.5.8 on Termux

This guide covers native Termux on Android ARM64 (API 24 or later) with Python 3.14. The prerelease includes OpenViking, LiteLLM, Tree-sitter Language Pack, Firecrawl AnyDoc, Tree-sitter PHP, and Tree-sitter TypeScript. [Download the six wheels and SHA256SUMS](https://github.com/skoll43/openviking-termux-wheels/releases/tag/v0.5.8-termux.1)

## Install the release wheels

Use a separate test virtual environment. If you already have OpenViking 0.4.16, reproduce that working setup in the test environment before upgrading. If you need to set up the older release first, follow the [0.4.13 installation steps](README.md#openviking-0413-source-build).

Download the six wheels and `SHA256SUMS` into an empty directory. From that directory, set `test_venv` to the path of your test environment and run the following.

```sh
test_venv=/path/to/test-venv
sha256sum -c SHA256SUMS &&
  "$test_venv/bin/python" -m pip install --upgrade ./*.whl tzdata &&
  "$test_venv/bin/python" -m pip check &&
  "$test_venv/bin/ov" --version
```

Expect `openviking 0.5.8` from the last command. The `tzdata` package provides Python's timezone database on Termux. A fresh environment can pass `pip check` and still raise `ZoneInfoNotFoundError` at startup without it.

Pip resolves the remaining dependencies. If it needs a Termux wheel for `fastuuid==0.14.0`, extract that wheel from the older `rust` bundle and add `--find-links /path/to/dependency-wheels` to the install command. The current release already includes Tree-sitter TypeScript 0.23.2. Its PyPI source archive lacks `common/scanner.h`, which blocked a build from an empty cache. [Older Termux dependency bundles](https://github.com/skoll43/openviking-termux-wheels/releases/tag/v0.4.13)

## Verify the server

Copy your working `ov.conf` to a private test path and set `storage.workspace` in the copy to an empty temporary directory. Use that copy and an available loopback port to start the server.

```sh
test_venv=/path/to/test-venv
"$test_venv/bin/openviking-server" \
  --config /path/to/test/ov.conf --host 127.0.0.1 --port 21933
```

In a second Termux session, check for HTTP 200. Stop the test server with Ctrl+C when finished.

```sh
curl -fsS -i http://127.0.0.1:21933/health
```

The release wheels passed `pip check` in a fresh Python 3.14 environment with supplemental Termux wheels and `tzdata`. The server returned HTTP 200 using temporary storage. The test used `scrapy==2.18.0`, `lark-oapi==1.7.3`, `pycryptodome==3.23.0`, and `volcengine-python-sdk==5.0.46` as resolver constraints. The six-wheel release can still require native builds for other dependencies. Existing data migration remains unverified.

## Build from source

The steps below record the Termux workarounds used for 0.5.8. They assume an existing Python 3.14 virtual environment with pip, wheel, setuptools, setuptools-scm, and Maturin, and Clang, Rust with Cargo, CMake, Ninja, mold, and patchelf available in Termux. Build in a dedicated shell so the environment changes stay local. [OpenViking 0.5.8 source distribution](https://pypi.org/project/openviking/0.5.8/#files)

### Prepare the build environment

```sh
mkdir -p "$HOME/openviking"
build_dir=$(mktemp -d "$HOME/openviking/update.XXXXXX")
ov_python="$HOME/openviking/.venv/bin/python"

export CC=clang CXX=clang++ ANDROID_API_LEVEL=24
export CFLAGS="--target=aarch64-linux-android24 -I$PREFIX/include"
export CXXFLAGS="$CFLAGS"
export CARGO_PROFILE_RELEASE_LTO=false CARGO_PROFILE_RELEASE_OPT_LEVEL=2
export CARGO_TARGET_DIR="$build_dir/cargo-target"
export PYO3_USE_ABI3_FORWARD_COMPATIBILITY=1
export OV_SKIP_STUDIO_BUILD=1
export OPENVIKING_VERSION=0.5.8
export SETUPTOOLS_SCM_PRETEND_VERSION_FOR_OPENVIKING=0.5.8

"$ov_python" -m pip install --target "$build_dir/build-tools" \
  scikit-build-core setuptools-rust
export PYTHONPATH="$build_dir/build-tools"
```

The versioned Clang target fixes the `Unversioned target triples are not supported!` error seen while compiling `ring`. `OV_SKIP_STUDIO_BUILD=1` leaves out the Studio interface.

The default linker aborted while building RAGFS and LiteLLM with `Pointer tag ... was truncated`. Put a build-local `cc` wrapper ahead of the regular compiler in `PATH` before compiling either wheel.

```sh
mkdir -p "$build_dir/linker"
printf '#!%s/bin/sh\nexec "%s/bin/clang" -fuse-ld=mold "$@"\n' \
  "$PREFIX" "$PREFIX" > "$build_dir/linker/cc"
chmod 700 "$build_dir/linker/cc"
export PATH="$build_dir/linker:$PATH"
```

### Build dependency wheels

PyPI has no compatible Android wheel for the pinned Tree-sitter PHP 0.24.1 release. Build from its matching upstream tag. The optional RapidFuzz command below builds the pure Python wheel and skips the C++ extension. [Tree-sitter PHP source tag](https://github.com/tree-sitter/tree-sitter-php/tree/v0.24.1)

```sh
"$ov_python" -m pip wheel --no-deps --no-build-isolation \
  --wheel-dir "$build_dir" \
  'tree-sitter-php @ https://codeload.github.com/tree-sitter/tree-sitter-php/tar.gz/refs/tags/v0.24.1'

"$ov_python" -m pip wheel --no-deps --no-build-isolation \
  --config-settings=wheel.cmake=false --wheel-dir "$build_dir" rapidfuzz==3.14.7
```

### Patch and build the OpenViking CLI and server

Download `openviking-0.5.8.tar.gz` from PyPI, extract it into `$build_dir`, and make these edits in the extracted directory.

1. In `crates/ov_cli/Cargo.toml`, move `machine-uid = "0.5"` from `[dependencies]` to `[target.'cfg(not(target_os = "android"))'.dependencies]`.
2. In `crates/ov_cli/src/config.rs`, replace the body of `get_or_create_machine_id` with the following code. Android uses the CLI's existing `default` fallback.

```rust
#[cfg(not(target_os = "android"))]
if let Ok(id) = machine_uid::get() {
    return Ok(id);
}
Ok("default".to_string())
```

The change fixes the `unresolved import machine_id` error from `machine-uid` 0.5.4 on Android.

```sh
"$ov_python" -m pip wheel --no-deps --no-build-isolation \
  --wheel-dir "$build_dir" "$build_dir/openviking-0.5.8"
```

### Fix native extension linkage before installing

An extension that references CPython symbols but lacks a dependency on `libpython3.14.so` can fail at import with `cannot locate symbol "PyExc_TypeError"`. In the tested build, the affected wheels were OpenViking, LiteLLM, Firecrawl AnyDoc, and Tree-sitter Language Pack.

Unpack each affected wheel with `python -m wheel unpack`, inspect the extension with `patchelf --print-needed`, and run `patchelf --add-needed libpython3.14.so` on the affected `.so` if the dependency is absent. Repack the wheel with `python -m wheel pack` before installing it. The corresponding extensions in the published wheels match the tested environment byte for byte.

Use the install and server checks above to verify the resulting wheels in a separate environment.
