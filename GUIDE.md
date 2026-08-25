# Installing OpenViking on Termux (Android/ARM64)

> **Status: ✅ Working**  
> Device: Xiaomi Redmi 12 5G (aarch64, 6 cores, 7.3 GB RAM, 8 GB swap)  
> OpenViking version: 0.4.13  
> Python: 3.14.6 · rustc: 1.98.0 · uv  
> Date: August 2026

---

## TL;DR — Quick start (if you just want it working)

If you don't want to read the whole guide, here is the shortest path that works.
The rest of the document explains each step and every fix in detail.

```bash
# 1. One-time system setup
pkg update && pkg install -y clang make cmake rust mold flang openssl libxml2 libxslt \
  libjpeg-turbo libpng libwebp libtiff zlib libffi python
# 2. 8 GB swap (or the phone OOM-kills compiles)
dd if=/dev/zero of=$HOME/swapfile bs=1M count=8192 && chmod 600 $HOME/swapfile \
  && mkswap $HOME/swapfile && swapon $HOME/swapfile
# 3. Build env (see Step 3 — do NOT add -C target-cpu=native or LTO)
source ~/build-env.sh
# 4. Venv + build toolchain
uv venv ~/openviking/.venv && uv pip install --python ~/openviking/.venv/bin/python \
  pip setuptools setuptools-scm wheel
# 5. Build the binary wheels one batch at a time (Steps 5–10), then install
uv pip install --python ~/openviking/.venv/bin/python --no-build-isolation openviking
# 6. Link libpython into openviking's own engine (Step 12)
patchelf --add-needed libpython3.14.so ~/openviking/.venv/lib/python3.14/site-packages/openviking/storage/vectordb/engine/_native.abi3.so
# 7. Configure + run
openviking-server init && openviking-server doctor && openviking-server
```

> **Even faster:** download the prebuilt wheels from the
> [GitHub Releases](https://github.com/skoll43/openviking-termux-wheels/releases)
> and skip Steps 5–10 entirely — see [README.md](README.md).

---

## Why All These Heavy Packages?

OpenViking is an **agent-native context database** — a tiered memory stack (L0 abstract / L1 overview / L2 details) exposed as a `viking://` filesystem. Under the hood it needs:

- **Rust extensions** (`pydantic-core`, `cryptography`, `xxhash`, `tokenizers`, `tiktoken`, …) — the vector index, crypto, and fast tokenization.
- **tree-sitter + 12 language grammars** — parse source code into syntax trees.
- **grpcio** — OpenTelemetry trace export.
- **lxml / pillow / aiohttp** — document parsing and async I/O.

None of these publish wheels for the `aarch64-linux-android` platform, so every binary package must be compiled from source on-device (or cross-compiled).

---

## Why This Document Exists

Termux's pip only accepts `android_*` platform tags, so **every binary dependency builds from source**. This guide captures the full recipe and every fix discovered — including several **new** breakages introduced by Python 3.14 / rustc 1.98 / the modern Termux toolchain that did not exist in the [aider-chat guide](../aider-chat-termux-wheels/GUIDE.md) (Feb 2026).

---

## System Requirements

- Android device, 6+ GB RAM (8 GB recommended)
- Termux from F-Droid (not Play Store)
- ~3 GB free storage for build artifacts + swap
- 6–8 GB swapfile (critical — see Step 2)
- Device plugged in (compilation is intensive)

---

## Step 1 — Install System Dependencies

```bash
pkg update && pkg upgrade

pkg install -y \
  clang make cmake rust mold flang \
  openssl libxml2 libxslt \
  libjpeg-turbo libpng libwebp libtiff \
  zlib libffi python
```

> `patchelf` is used to fix already-built wheels (Step 7); it can be built via
> `pip wheel patchelf` or downloaded from a prior release.

---

## Step 2 — Create Swapfile (Critical!)

Android's OOM killer terminates long compilations without enough swap.

```bash
dd if=/dev/zero of=$HOME/swapfile bs=1M count=8192
chmod 600 $HOME/swapfile
mkswap $HOME/swapfile
swapon $HOME/swapfile

# Keep Termux alive while in background
termux-wake-lock
```

---

## Step 3 — Build Environment (`~/build-env.sh`)

```bash
cat > ~/build-env.sh << 'EOF'
export ANDROID_API_LEVEL=24
export UV_LINK_MODE=copy
export CC="clang"
export CXX="clang++"
export LDFLAGS="-L$PREFIX/lib -fuse-ld=$(which mold) -L$PREFIX/lib -lpython3.14"
export CFLAGS="-I$PREFIX/include -O3"
export CXXFLAGS="-I$PREFIX/include -O3"
export RUSTFLAGS="-C link-arg=-L$PREFIX/lib -C link-arg=-lpython3.14"
export CARGO_BUILD_JOBS=4
export MAKEFLAGS="-j4"
export CARGO_TARGET_DIR="$HOME/.cargo/target"
EOF
source ~/build-env.sh
```

> **⚠️ Flag notes — these changed vs the aider guide (Feb 2026):**
> - **`RUSTFLAGS` must NOT contain `-C target-cpu=native`** — rustc 1.98 ICEs
>   (`resolver_for_lowering_raw`).
> - **Do not set `CARGO_PROFILE_RELEASE_LTO`** — `thin` also ICEs rustc 1.98.
>   For projects that set `lto = true` themselves (OpenViking does!), override
>   with `CARGO_PROFILE_RELEASE_LTO=false`.
> - **`LDFLAGS`/`RUSTFLAGS` must link `libpython3.14.so`** — see Step 7 (the
>   single most important fix in this guide).
> - `CARGO_TARGET_DIR` is persistent so failed builds resume instead of
>   restarting (pip deletes its temp dir on failure).

---

## Step 4 — Create Virtualenv

```bash
mkdir -p ~/openviking ~/wheels/ov314
cd ~/openviking
uv venv .venv
# uv venvs ship NO pip — install it:
uv pip install --python .venv/bin/python pip setuptools setuptools-scm wheel
```

---

## Step 5 — Build `maturin` First

OpenViking's build system requires `maturin` (no Android wheel exists).

```bash
source ~/build-env.sh
cd ~/openviking
.venv/bin/pip wheel --no-deps -w ~/wheels/ov314 maturin
```

---

## Step 6 — Build All Binary Dependencies as Wheels

Build **sequentially** (parallel builds OOM the device).

```bash
cd ~/openviking

# C extensions
.venv/bin/pip wheel --no-deps -w ~/wheels/ov314 \
  pyyaml cffi markupsafe regex argon2-cffi-bindings tree-sitter \
  brotli pillow lxml aiohttp frozenlist multidict propcache yarl

# Rust extensions (one at a time is safest; a single invocation builds serially)
.venv/bin/pip wheel --no-deps -w ~/wheels/ov314 \
  pydantic-core xxhash jiter rpds-py cryptography fastuuid tiktoken

# tree-sitter grammars (see Step 8 for the three that need patching)
.venv/bin/pip wheel --no-deps -w ~/wheels/ov314 \
  tree-sitter-python tree-sitter-javascript tree-sitter-typescript \
  tree-sitter-java tree-sitter-cpp tree-sitter-rust tree-sitter-go \
  tree-sitter-c-sharp tree-sitter-php tree-sitter-lua \
  tree-sitter-language-pack

# grpcio (see Step 9 for the required patch)
# tokenizers (see Step 10 for the required flags)
```

---

## Step 7 — The Critical Fix: Link `libpython` Into Extensions

**This is the single most important discovery in this guide** and the reason
the "obvious" build produces wheels that crash at import time.

On Android/bionic, when Python `dlopen`s an extension, **function** symbols
(`PyCapsule_New`, `PyBytes_*`, `PyArg_*`, …) resolve from the main executable,
but **data** symbols (`PyExc_TypeError`, `PyModule_Type`, `_Py_NoneStruct`, …)
do **not** — they only resolve if the extension links against `libpython3.14.so`.

Symptom (very confusing, because the symbol *is* exported by libpython):

```
ImportError: dlopen failed: cannot locate symbol "PyExc_TypeError"
            referenced by ".../_native.abi3.so"
```

Affected: any wheel whose generated code references Python *data* objects —
`cryptography`, `tree-sitter-language-pack`, and OpenViking's own `_native` engine.

Fix — add libpython at link time. The mechanism differs per build system:

| Build system | Where to add the link |
|---|---|
| setuptools / cmake | `LDFLAGS="-L$PREFIX/lib -lpython3.14"` |
| maturin / cargo | `RUSTFLAGS="-C link-arg=-L$PREFIX/lib -C link-arg=-lpython3.14"` |
| already-built wheel | `patchelf --add-needed libpython3.14.so <file>.so` |

Verify with: `readelf -d <file>.so | grep libpython` — working wheels show
`NEEDED libpython3.14.so`.

### Micro-test to confirm (30 seconds)

```bash
cat > micro.c << 'EOF'
#include <Python.h>
static PyObject *boom(PyObject *s, PyObject *a){ PyErr_SetString(PyExc_TypeError,"x"); return NULL; }
static PyMethodDef M[]={{"boom",boom,METH_VARARGS,NULL},{NULL}};
static struct PyModuleDef mod={PyModuleDef_HEAD_INIT,"micro",NULL,-1,M};
PyMODINIT_FUNC PyInit_micro(void){ return PyModule_Create(&mod); }
EOF
clang -shared -fPIC -I$PREFIX/include/python3.14 micro.c -o micro.so          # fails to import
clang -shared -fPIC -I$PREFIX/include/python3.14 micro.c -L$PREFIX/lib -lpython3.14 -o micro2.so  # works
```

---

## Step 8 — Patch tree-sitter sdists (missing files)

Five grammar sdists are missing sources. Rebuild from a patched local copy.

**`tree-sitter-typescript` & `tree-sitter-php`** — missing `common/scanner.h`:

```bash
pip download --no-deps --no-binary :all: tree-sitter-typescript==0.23.2 tree-sitter-php==0.23.11 -d ~/sdists
cd ~/sdists && tar xzf tree_sitter_typescript-0.23.2.tar.gz && tar xzf tree_sitter_php-0.23.11.tar.gz
mkdir -p tree_sitter_typescript-0.23.2/common tree_sitter_php-0.23.11/common
curl -o tree_sitter_typescript-0.23.2/common/scanner.h https://raw.githubusercontent.com/tree-sitter/tree-sitter-typescript/master/common/scanner.h
curl -o tree_sitter_php-0.23.11/common/scanner.h https://raw.githubusercontent.com/tree-sitter/tree-sitter-php/master/common/scanner.h
pip wheel --no-deps --no-build-isolation -w ~/wheels/ov314 ./tree_sitter_typescript-0.23.2 ./tree_sitter_php-0.23.11
```

**`tree-sitter-python`, `tree-sitter-c-sharp`, `tree-sitter-lua`** — missing `scanner.c`
(the built binding is missing the `*_external_scanner_create` symbol):

```bash
curl -o <sdist>/src/scanner.c https://raw.githubusercontent.com/tree-sitter/tree-sitter-python/master/src/scanner.c
curl -o <sdist>/src/scanner.c https://raw.githubusercontent.com/tree-sitter/tree-sitter-c-sharp/master/src/scanner.c
curl -o <sdist>/src/scanner.c https://raw.githubusercontent.com/tree-sitter-grammars/tree-sitter-lua/master/src/scanner.c
pip wheel --no-deps --no-build-isolation -w ~/wheels/ov314 <sdist>
```

---

## Step 9 — Patch grpcio (`sys.platform == "android"`)

grpcio's `setup.py` selects its bundled c-ares config header by `sys.platform`
(`darwin`/`freebsd`/`linux`/`openbsd`) — **no android branch**, even though the
sdist ships `third_party/cares/config_android/ares_config.h`. Old Termux pythons
reported `sys.platform == "linux"`; python 3.14 reports `"android"`.

Add to `setup.py`, after the openbsd branch:

```python
if "android" in sys.platform:
    CARES_INCLUDE += (os.path.join("third_party", "cares", "config_android"),)
```

Then: `pip wheel --no-deps --no-build-isolation -w ~/wheels/ov314 ./grpcio-1.83.0`

---

## Step 10 — Patch tokenizers & machine-uid

**tokenizers** (`esaxx-rs` C++ build) fails with `pthread_cond_clockwait`
undeclared. The libc++ guard is `__ANDROID_MIN_SDK_VERSION__ >= 30` — **not**
`__ANDROID_API__`. Build with:

```bash
CFLAGS="-D__ANDROID_MIN_SDK_VERSION__=30 $CFLAGS" \
CXXFLAGS="-D__ANDROID_MIN_SDK_VERSION__=30 $CXXFLAGS" \
PYO3_USE_ABI3_FORWARD_COMPATIBILITY=1 \
.venv/bin/pip wheel --no-deps -w ~/wheels/ov314 tokenizers
```

**machine-uid 0.5.4** (an upstream Rust dep) has a bug: its `pub use
machine_id::get_machine_id as get;` is unconditional, but the `machine_id`
module is only defined for a handful of OSes (not Android). Patch the crate in
the cargo cache with an Android impl:

```rust
#[cfg(target_os = "android")]
pub mod machine_id {
    use std::error::Error;
    pub fn get_machine_id() -> Result<String, Box<dyn Error>> {
        Ok(std::fs::read_to_string("/proc/sys/kernel/random/boot_id")?.trim().to_string())
    }
}
```

---

## Step 11 — Build OpenViking itself (drop the enterprise bloat)

OpenViking's Rust extension `ragfs-python` has **default features `s3` +
`cache-redis`**, pulling in the entire AWS SDK and Redis client — and its
workspace sets `lto = true` (rustc 1.98 ICE). Patch the sdist before building:

1. `src/Cargo.toml` → `[profile.release]`: `lto = false`, `opt-level = 2`
2. `src/crates/ragfs-python/Cargo.toml` → `default = ["extension-module"]`
3. `src/crates/ragfs-python/pyproject.toml` → `[tool.maturin] features = []`

Then install (uses the venv's maturin + system cmake; pulls only pure-python deps):

```bash
export CARGO_PROFILE_RELEASE_LTO=false CARGO_PROFILE_RELEASE_OPT_LEVEL=2
uv pip install --python .venv/bin/python --no-build-isolation openviking
```

> The tiered L0/L1/L2 memory stack and `viking://` filesystem are **not**
> feature-gated — dropping `s3`/`cache-redis` only removes cloud storage
> backends, which a phone-hosted instance does not need.

---

## Step 12 — Fix OpenViking's own native libs & configure

The freshly-built OpenViking native engine has the same libpython-link issue
(Step 7). Fix in place with patchelf:

```bash
patchelf --add-needed libpython3.14.so \
  .venv/lib/python3.14/site-packages/openviking/storage/vectordb/engine/_native.abi3.so
```

Then verify and configure:

```bash
.venv/bin/openviking-server doctor   # Python PASS, Native Engine PASS, AGFS PASS
.venv/bin/openviking-server init     # interactive wizard: pick provider, add keys
.venv/bin/openviking-server          # start on 127.0.0.1:1933
```

---

## Packages Built From Source

| Category | Packages |
|----------|----------|
| Build tool | maturin 1.15.0 |
| C extensions | pyyaml, cffi, markupsafe, regex, argon2-cffi-bindings, brotli, lxml, pillow, aiohttp, frozenlist, multidict, propcache, yarl, protobuf |
| Rust | pydantic-core, jiter, rpds-py, cryptography, fastuuid, xxhash, tiktoken, tokenizers |
| tree-sitter | tree-sitter + 11 grammars + language-pack 1.15.8 |
| Heavy C++ | grpcio 1.83.0 |

---

## Known Issues & Fixes

| Error | Cause | Fix |
|-------|-------|-----|
| `rustc ICE (resolver_for_lowering_raw)` | `-C target-cpu=native` or LTO on rustc 1.98 | remove both (see Step 3) |
| `dlopen: cannot locate symbol PyExc_TypeError / PyModule_Type / _Py_NoneStruct` | extension references Python *data* symbol without linking libpython | link `libpython3.14.so` (Step 7) |
| `android_lf.h file not found` (pip `cmake` build) | pip cmake pkg can't build on Android | use system `cmake` + `--no-build-isolation` |
| `pthread_cond_clockwait` undeclared | `__ANDROID_MIN_SDK_VERSION__` < 30 | `-D__ANDROID_MIN_SDK_VERSION__=30` |
| `use of unresolved module machine_id` | machine-uid 0.5.4 upstream bug | patch crate (Step 10) |
| `cannot locate symbol tree_sitter_*_external_scanner_*` | sdist missing scanner.c | fetch from upstream (Step 8) |
| `../../common/scanner.h not found` | sdist missing common/scanner.h | fetch from upstream (Step 8) |
| `ares_config.h not found` (grpcio) | no android branch in setup.py | patch setup.py (Step 9) |
| wheels rejected by pip | (obsolete) old pythons needed linux_aarch64 retag | python 3.14 accepts `android_24_arm64_v8a` natively |
| Signal 9 / OOM killed | parallel builds exhaust RAM | build one at a time; 8 GB swap |
| server "silent, no output, no port" without config | correct behavior — needs `ov.conf` | run `openviking-server init` first |

---

## Tips for Surviving Long Builds on Android

- Keep Termux in the **foreground** (split screen works).
- Run `termux-wake-lock` before starting.
- Build packages **one at a time** — parallel Rust builds OOM.
- If a build dies, rerun — `CARGO_TARGET_DIR` resumes compiled Rust.
- Don't write build outputs to `/tmp` (Android `/tmp` is read-only/`noexec`); use `$PREFIX/tmp` or `$HOME`.

---

## Troubleshooting (step-by-step diagnosis)

If something fails, work through these in order. Each entry shows the exact
error, what it means, and the one-line fix.

### 1. "dlopen failed: cannot locate symbol PyExc_TypeError / PyModule_Type / _Py_NoneStruct"

```text
ImportError: dlopen failed: cannot locate symbol "PyExc_TypeError"
            referenced by ".../_native.abi3.so"
```

**Meaning:** the extension references a Python *data* symbol, but on Android
those only resolve if the module links `libpython3.14.so`.

**Fix:** see Step 7. Confirm the link landed:

```bash
readelf -d .venv/lib/python3.14/site-packages/openviking/storage/vectordb/engine/_native.abi3.so | grep libpython
# expect: NEEDED  Shared library: [libpython3.14.so]
```

If it's missing, `patchelf --add-needed libpython3.14.so <that-file>.so`.

### 2. "rustc ICE" / "the compiler unexpectedly panicked" / `resolver_for_lowering_raw`

**Meaning:** rustc 1.98 crashes on `aarch64-linux-android` when LTO
(`linker-plugin-lto`) or `-C target-cpu=native` is used.

**Fix:** in your build env make sure:

```bash
export RUSTFLAGS=""                 # no -C target-cpu=native
export CARGO_PROFILE_RELEASE_LTO=false   # overrides projects that set lto=true
export CARGO_PROFILE_RELEASE_OPT_LEVEL=2  # openviking's workspace sets 3
```

### 3. "android_lf.h file not found" (while pip builds `cmake`)

**Meaning:** pip is trying to compile the `cmake` *package* from source (its
vendored libarchive doesn't build on Android). You should never need the pip
`cmake` package — use Termux's system `cmake`.

**Fix:** `pkg install cmake`, and always build OpenViking with
`--no-build-isolation` so the system cmake is used.

### 4. "use of undeclared identifier 'pthread_cond_clockwait'"

**Meaning:** tokenizers' `esaxx-rs` C++ needs API 30; the libc++ guard checks
`__ANDROID_MIN_SDK_VERSION__` (not `__ANDROID_API__`).

**Fix:** add to CFLAGS/CXXFLAGS:

```bash
-D__ANDROID_MIN_SDK_VERSION__=30
```

### 5. "use of unresolved module machine_id" (machine-uid crate)

**Meaning:** upstream bug — `pub use machine_id::…` is unconditional but the
module is only defined for a few OSes (not Android). See Step 10.

**Fix:** patch the crate in `~/.cargo/registry/src/*/machine-uid-*/src/lib.rs`.

### 6. "cannot locate symbol tree_sitter_*_external_scanner_*"

**Meaning:** the grammar sdist is missing `scanner.c`; the wheel built without
the external scanner. See Step 8.

**Fix:** download `scanner.c` from the upstream grammar repo into `src/` and
rebuild with `--no-build-isolation`.

### 7. "ares_config.h not found" (grpcio)

**Meaning:** grpcio's setup.py has no `android` branch for its c-ares config.
See Step 9.

### 8. Build dies with "Signal 9" / killed / OOM

**Meaning:** parallel compiles exhausted RAM.

**Fix:** build one package at a time, ensure the swapfile is active
(`swapon --show`), and reduce `CARGO_BUILD_JOBS=4`.

### 9. `openviking-server` runs but binds no port, no output

**Meaning:** not a bug — there is no `~/.openviking/ov.conf` yet.

**Fix:** run `openviking-server init` first, then `openviking-server doctor`.

### 10. `uv venv` has no `pip`

**Meaning:** uv's default venv is unseeded.

**Fix:** `uv pip install --python .venv/bin/python pip`.

---

## Contribution Targets

1. **tree-sitter sdists** (missing `scanner.c` / `common/scanner.h`):
   tree-sitter-python, tree-sitter-c-sharp, tree-sitter-lua,
   tree-sitter-typescript, tree-sitter-php.
2. **grpc/grpc**: `setup.py` should handle `sys.platform == "android"` (c-ares config).
3. **machine-uid**: `pub use machine_id` should be `#[cfg]`-gated.
4. **openviking**: consider making `s3`/`cache-redis` opt-in, not default features.
5. **termux-packages**: submit an `openviking` recipe (see `termux-recipe/`).

---

## ☕ Support

If this guide saved you hours of compilation, consider buying me a coffee:

[![Buy Me a Coffee](https://img.shields.io/badge/Buy_Me_A_Coffee-FFDD00?style=flat-square&logo=buy-me-a-coffee&logoColor=black)](https://www.buymeacoffee.com/Lukl)

<https://www.buymeacoffee.com/Lukl>

---

*Document started: August 24, 2026*  
*OpenViking 0.4.13 confirmed working on Android aarch64*
