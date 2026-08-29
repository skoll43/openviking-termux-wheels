# Installing OpenViking on Termux (Android/ARM64) — incl. DeepSeek Harness wiring

> **Status: ✅ Working**  
> Device: Xiaomi Redmi 12 5G (aarch64, 6 cores, 7.3 GB RAM, 8 GB swap)  
> OpenViking: 0.4.16 · Python 3.14.6 · rustc 1.98.0 · uv · DSH 0.1.1-rc.2  
> Last updated: 2026-08-26 (0.4.13 → 0.4.16 upgrade; see the addendum at the bottom)

---

## Table of Contents

- [TL;DR — Quick Start](#tldr--quick-start)
- [Part 1 — Install & Run the Server](#part-1--install--run-the-server)
  - [Why All These Heavy Packages?](#why-all-these-heavy-packages)
  - [System Requirements](#system-requirements)
  - [Steps 1–14 (install, patch, build, configure, run)](#step-1--install-system-dependencies)
- [Part 2 — Wiring into DeepSeek Harness (DSH memory plugin)](#part-2--wiring-into-deepseek-harness-dsh-memory-plugin)
  - [The `grun` spawn bug](#the-grun-spawn-bug-mcp-tools-crash-invalid-elf-header)
  - [Extras: shortcut, phone ping, maintenance](#extras-shortcut-phone-ping-maintenance)
- [Reference](#reference) (packages, known issues, troubleshooting, contribution)

---

## TL;DR — Quick Start

If you just want it working, this is the shortest path. The rest of the document
explains each step and every fix in detail.

```bash
# ===== Part 1: server =====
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
# 5. Build the binary wheels one batch at a time (Steps 5–11), then install
uv pip install --python ~/openviking/.venv/bin/python --no-build-isolation openviking
# 6. Link libpython into openviking's own engine (Step 12)
patchelf --add-needed libpython3.14.so \
  ~/openviking/.venv/lib/python3.14/site-packages/openviking/storage/vectordb/engine/_native.abi3.so
# 7. tzdata (Termux has no system zoneinfo; server crashes without it)
~/openviking/.venv/bin/pip install tzdata
# 8. Configure (write ~/.openviking/ov.conf, see Step 13) + validate + run
~/Proyecto/run-openviking.sh doctor && ~/Proyecto/run-openviking.sh start

# ===== Part 2: DSH memory plugin =====
termux-fix-shebang ~/dsh-runtime/node/bin/*          # pnpm needs it (Termux)
dsh plugin --profile web add @openviking/dsh-memory-plugin
~/Proyecto/fix-dsh-spawns.sh                          # grun/execPath fix (REQUIRED)
dsh --profile web --dump-config | grep -i openviking  # verify, then restart dsh web
```

> **Even faster:** download the prebuilt wheels from the
> [GitHub Releases](https://github.com/skoll43/openviking-termux-wheels/releases)
> and skip Steps 5–11 entirely — see [README.md](README.md).

---

# Part 1 — Install & Run the Server

## Why All These Heavy Packages?

OpenViking is an **agent-native context database** — a tiered memory stack
(L0 abstract / L1 overview / L2 details) exposed as a viking://-style virtual
filesystem. Under the hood it needs:

- **Rust extensions** (`pydantic-core`, `cryptography`, `xxhash`, `tokenizers`,
  `tiktoken`, …) — the vector index, crypto, and fast tokenization.
- **tree-sitter + 12 language grammars** — parse source code into syntax trees.
- **grpcio** — OpenTelemetry trace export.
- **lxml / pillow / aiohttp** — document parsing and async I/O.

None of these publish wheels for the `aarch64-linux-android` platform, so every
binary package must be compiled from source on-device (or cross-compiled).

## Why This Document Exists

Termux's pip only accepts `android_*` platform tags, so **every binary
dependency builds from source**. This guide captures the full recipe and every
fix discovered — including breakages introduced by Python 3.14 / rustc 1.98 /
the modern Termux toolchain that did not exist in the
[aider-chat guide](../aider-chat-termux-wheels/GUIDE.md) (Feb 2026), plus the
2026-08-25 additions for wiring the whole thing into DeepSeek Harness.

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

# tree-sitter grammars (see Step 8 for the ones that need patching)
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

> The tiered L0/L1/L2 memory stack and the viking:// virtual filesystem are
> **not** feature-gated — dropping `s3`/`cache-redis` only removes cloud storage
> backends, which a phone-hosted instance does not need.

---

## Step 12 — Fix OpenViking's own native libs

The freshly-built OpenViking native engine has the same libpython-link issue
(Step 7). Fix in place with patchelf:

```bash
patchelf --add-needed libpython3.14.so \
  .venv/lib/python3.14/site-packages/openviking/storage/vectordb/engine/_native.abi3.so
```

Then add the **tzdata** module (Termux ships no system zoneinfo; without it the
server boots, prints *"running on 127.0.0.1:1933"* and then dies with
`ZoneInfoNotFoundError`):

```bash
.venv/bin/pip install tzdata
```

Sanity-check both:

```bash
readelf -d .venv/lib/python3.14/site-packages/openviking/storage/vectordb/engine/_native.abi3.so | grep libpython
.venv/bin/python -c "from zoneinfo import ZoneInfo; print(ZoneInfo('America/Santiago'))"
```

---

## Step 13 — Configure the server (`~/.openviking/ov.conf`)

`openviking-server init` is an interactive wizard (cloud / Ollama / local /
manual). For a scripted setup, write the file directly. This is the config that
works on this device (Voyage embeddings + DeepSeek for summaries — see
"why these choices" below):

```json
{
  "storage": { "workspace": "/data/data/com.termux/files/home/.openviking/data" },
  "embedding": {
    "dense": {
      "provider": "voyage",
      "model": "voyage-4-lite",
      "api_base": "https://api.voyageai.com/v1",
      "api_key": "pa-..."
    }
  },
  "vlm": {
    "provider": "openai",
    "model": "deepseek-chat",
    "api_base": "https://api.deepseek.com/v1",
    "api_key": "sk-..."
  }
}
```

```bash
chmod 600 ~/.openviking/ov.conf        # it holds API keys
```

Why these choices:

- **Embeddings → Voyage**: OpenViking has a *native* `voyage` provider
  (`models/embedder/voyage_embedders.py`, default model `voyage-4-lite`, dim 1024,
  OpenAI-compatible `https://api.voyageai.com/v1`). Voyage has a generous free
  tier — ideal for a personal memory vault. (Alternatives: VolcEngine/BytePlus/
  OpenAI keys, local Ollama, or the built-in llama.cpp CPU embedder.)
- **VLM role → DeepSeek**: DeepSeek's API is **text-only** (no embeddings, no
  vision), but it is OpenAI-compatible, so it works as OpenViking's *VLM* for
  text summarization / memory extraction with `provider: "openai"` +
  `api_base: https://api.deepseek.com/v1`. Skip vision entirely.
- **Auth**: no `server` section → dev mode, loopback only. The DSH plugin's
  local-mode defaults (`http://127.0.0.1:1933`, no token) match this exactly.

Validate with `openviking-server doctor` (it performs a **real probe** against
the embedding API):

```text
Config: PASS · Python: PASS · Native Engine: PASS · AGFS: PASS
Embedding: PASS voyage/voyage-4-lite api_base=https://api.voyageai.com/v1 probe ok (dimension=1024)
VLM: PASS openai/deepseek-chat · Ollama: PASS not configured
All checks passed.
```

---

## Step 14 — Run & manage the server

Use the helper script `~/Proyecto/run-openviking.sh`
(`start | stop | status | doctor | log`). It sets a wake lock, starts the server
with `nohup`, and **polls `/health` for up to ~40 s** — cold start on this phone
takes ~15 s, so don't panic if the first check fails.

```bash
~/Proyecto/run-openviking.sh start     # → UP: {"status":"ok","healthy":true,...}
~/Proyecto/run-openviking.sh status
~/Proyecto/run-openviking.sh log
```

Plain equivalent:

```bash
nohup ~/openviking/.venv/bin/openviking-server >> ~/.openviking/server.log 2>&1 &
curl http://127.0.0.1:1933/health
```

> **`pkill -f openviking-server` trap**: the pattern matches your *own* shell
> command line and kills it. The helper excludes `$$`/`$PPID`; when doing it
> by hand, kill the exact PID from `pgrep -af '\.venv/bin/openviking-server'`.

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

# Part 2 — Wiring into DeepSeek Harness (DSH memory plugin)

The official memory bundle is **`@openviking/dsh-memory-plugin`** — a Cordis
plugin that runs *inside* the `dsh web` profile. Once installed, every DSH
session:

- gets an **OpenViking context injection** at the top (`<openviking-context>`)
  with an index of available memories,
- has the model-facing **`mcp__openviking__*` MCP tool set** (via a stdio
  proxy), plus the **`openviking-memory` skill**,
- **captures** session messages and **commits** them to OpenViking on a token
  threshold (queued writes replay at next start), so memory is cross-session.

Each DSH session maps to `dsh-<session-id>` in OpenViking; subagents get their
own session. Credentials resolve from `OPENVIKING_*` env → `~/.openviking/ovcli.conf`
→ `~/.openviking/ov.conf`. Pure local mode (`http://127.0.0.1:1933`, dev auth)
needs **no** `ovcli.conf` and no API token.

## Prerequisites

```bash
# pnpm is required by `dsh plugin`. dsh-runtime's node scripts use the
# `#!/usr/bin/env` shebang, which does not exist on Termux — fix once:
termux-fix-shebang ~/dsh-runtime/node/bin/*
pnpm --version   # 11.23.0
```

## 1. Server up

Complete Part 1 first: `~/Proyecto/run-openviking.sh doctor && ... start`.

## 2. Install the bundle into the `web` profile

```bash
dsh plugin --profile web add @openviking/dsh-memory-plugin   # @openviking/dsh-memory-plugin@0.2.x
dsh --profile web --dump-config | grep -A6 openviking-memory
# - id: openviking-memory
#   name: '@deepseek-ai/cordis-plugin-group'
#   group: true
#   isolate: { openvikingMemory: true }
#   config: [ { id: openviking-memory-runtime, name: '@openviking/dsh-memory-plugin' } ]
```

## 3. The `grun` spawn bug — REQUIRED fix (`mcp__openviking__*` tools crash)

After installing the bundle, restarting `dsh web` shows the *context injection*
working (the host side talks HTTP to the server), but the MCP proxy floods the
console with:

```text
.../servers/mcp-proxy.mjs: error while loading shared libraries: .../mcp-proxy.mjs: invalid ELF header
```

**Root cause:** `dsh` runs node through `grun` (the glibc loader). Under the
loader, `/proc/self/exe` resolves to `ld-linux-aarch64.so.1`, so
**`process.execPath` inside dsh is the loader, not node**. Anything that spawns
`process.execPath` then executes:

- `ld-linux <script>` → `error while loading shared libraries: ... invalid ELF header` (MCP proxy)
- `ld-linux --input-type=module ...` → `unrecognized option` (web-app browser opener)

Verify: `grun ~/dsh-runtime/node/bin/node -e "console.log(process.execPath)"`
prints the loader path.

**Fix:** patch the installed packages so a command that *looks like the glibc
loader* is replaced by the real node (`~/dsh-runtime/node/bin/node`, env
override `DSH_NODE_BIN` / `OPENVIKING_MCP_NODE`). `~/Proyecto/fix-dsh-spawns.sh`
applies it idempotently to:

- `~/.dsh/profiles/node_modules/@deepseek-ai/dsh-mcp-client/lib/index.js`
  (and the runtime `.pnpm` copy — pnpm hardlinks them, one edit covers both)
- `~/.dsh/profiles/web/node_modules/@openviking/dsh-memory-plugin/mcp.mjs`
- the `dsh-web-app` `lib/index.js` browser launcher

```bash
~/Proyecto/fix-dsh-spawns.sh
```

**Re-run `fix-dsh-spawns.sh` after any plugin update or profile reinstall.**

## 4. Restart `dsh web`

```bash
# stop the running web app (Ctrl+C / close the session), then:
dsh web
# or just tap the dsh-web home-screen shortcut (see Extras)
```

## 5. Verify

- `dsh --profile web --dump-config | grep -i openviking` → the group is composed.
- New sessions show the `<openviking-context>` injection at the top.
- The model has `mcp__openviking__*` tools. Full MCP handshake lists:
  `find, search, recall, read, list, remember, add_resource, list_watches,
  cancel_watch, grep, glob, forget, health`.
- Ask something from an earlier session — it should recall. Debug with
  `OV_DEBUG_LOG=~/ov-dsh.log`.

## Extras: shortcut, phone ping, maintenance

| Helper | Purpose |
|---|---|
| `~/Proyecto/run-openviking.sh` | start/stop/status/doctor/log for the server |
| `~/Proyecto/fix-dsh-spawns.sh` | re-apply the grun spawn patch after updates |
| `~/.shortcuts/dsh-web.sh` | home-screen shortcut (Termux:Widget): wake-lock → ensure OpenViking up → `dsh web` → auto-open `http://127.0.0.1:3080` |
| `~/Proyecto/ping-phone.sh` | `termux-notification` ping (sound+vibrate, optional `--speak` TTS) when the agent needs input |

Maintenance checklist after a phone reboot or package update:

```bash
~/Proyecto/run-openviking.sh start        # server is not auto-started
termux-fix-shebang ~/dsh-runtime/node/bin/*   # if pnpm/dsh breaks again
~/Proyecto/fix-dsh-spawns.sh              # if the plugin was updated
```

Final architecture:

```
dsh web (profile web)
  └─ @openviking/dsh-memory-plugin   ← context injection + capture + recall
       └─ MCP stdio proxy (grun fix) ← mcp__openviking__* (13 tools)
            └─ openviking-server 0.4.16 @ 127.0.0.1:1933
                 ├─ voyage-4-lite (embeddings)
                 ├─ deepseek-chat (summaries / "VLM")
                 └─ ~/.openviking/data (persistent memory vault)
```

---

# Reference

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
| server "silent, no output, no port" without config | correct behavior — needs `ov.conf` | run `openviking-server init` or write `ov.conf` (Step 13) |
| server crashes at startup: `ZoneInfoNotFoundError: 'No time zone found with key <tz>'` | Termux has no system tzdata; Python `zoneinfo` needs the `tzdata` PyPI package | `pip install tzdata` inside the venv (Step 12) |
| `pkill -f openviking-server` kills the caller shell | the pattern matches the caller's own `bash -c` cmdline | exclude `$$` / `$PPID` (see `run-openviking.sh`) |
| `mcp-proxy.mjs: error while loading shared libraries: ... invalid ELF header` | `process.execPath` is the glibc loader under `grun`, not node | run `~/Proyecto/fix-dsh-spawns.sh` (Part 2, §3) |
| `ld-linux-aarch64.so.1: unrecognized option '--input-type=module'` | web-app browser opener spawns `process.execPath` = loader | same `fix-dsh-spawns.sh` patch |
| `dsh: pnpm not found on PATH` / `npm: /usr/bin/env: bad interpreter` | dsh-runtime scripts use `#!/usr/bin/env`, missing on Termux | `termux-fix-shebang ~/dsh-runtime/node/bin/*` |

## Tips for Surviving Long Builds on Android

- Keep Termux in the **foreground** (split screen works).
- Run `termux-wake-lock` before starting.
- Build packages **one at a time** — parallel Rust builds OOM.
- If a build dies, rerun — `CARGO_TARGET_DIR` resumes compiled Rust.
- Don't write build outputs to `/tmp` (Android `/tmp` is read-only/`noexec`); use `$PREFIX/tmp` or `$HOME`.

## Troubleshooting (step-by-step diagnosis)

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

**Fix:** add to CFLAGS/CXXFLAGS: `-D__ANDROID_MIN_SDK_VERSION__=30`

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

**Fix:** write `ov.conf` (Step 13) or run `openviking-server init`, then
`openviking-server doctor`.

### 10. `uv venv` has no `pip`

**Meaning:** uv's default venv is unseeded.

**Fix:** `uv pip install --python .venv/bin/python pip`.

### 11. Server dies at startup: `ZoneInfoNotFoundError: 'No time zone found with key America/Santiago'`

**Meaning:** Python's `zoneinfo` needs either the system tz database or the
`tzdata` PyPI package; Termux has neither by default. The server prints
*"running on 127.0.0.1:1933"* then crashes during collection startup.

**Fix:** `~/openviking/.venv/bin/pip install tzdata` (Step 12).

### 12. MCP tools missing / console floods `invalid ELF header` (after bundle install)

**Meaning:** the `grun` spawn bug — `process.execPath` is the glibc loader.
The HTTP-based context injection still works (that's how you can see
`<openviking-context>` while the tools crash).

**Fix:** `~/Proyecto/fix-dsh-spawns.sh`, then restart `dsh web` (Part 2, §3–4).

### 13. Semantic search always returns "No results found" / "Index 'default' does not exist"

**Symptom:** memories are stored (files exist under the viking filesystem), the server
reports healthy, but every search returns nothing, and the log floods with
`Index 'default' does not exist` and
`Error reading existing record before partial update: Strings must be encoded before hashing`.

**Root cause:** OpenViking 0.4.13 calls `xxhash.xxh64("string")` with **str**
arguments (`openviking/storage/vectordb/utils/str_to_uint64.py` and
`qdrant_collection.py`). Python 3.14 removed the implicit str->bytes coercion
in C extensions, so the xxhash build raises
*"Strings must be encoded before hashing"* -> every vector-index write fails ->
the index is never built -> recall is dead.

**Fix (3 steps):**

```bash
# 1. Patch the two call sites to encode explicitly
python3 - << 'PYEOF'
import os
base = os.path.expanduser("~/openviking/.venv/lib/python3.14/site-packages/openviking")
for rel, old, new in [
    ("storage/vectordb/utils/str_to_uint64.py",
     'xxhash.xxh64(input_string).intdigest()',
     'xxhash.xxh64(input_string.encode("utf-8", errors="surrogatepass")).intdigest()'),
    ("storage/vectordb/collection/qdrant_collection.py",
     'xxhash.xxh64_intdigest(str(term))',
     'xxhash.xxh64_intdigest(str(term).encode("utf-8", errors="surrogatepass"))'),
]:
    p = os.path.join(base, rel)
    s = open(p).read()
    assert old in s, rel
    open(p, "w").write(s.replace(old, new, 1))
    print("patched", rel)
PYEOF

# 2. Recreate the vector store (created during the bug window -> has no index;
#    the memory files live elsewhere and are untouched)
run-openviking.sh stop
rm -rf "$HOME/.openviking/data/vectordb"
run-openviking.sh start

# 3. Rebuild the semantic index from the existing memories
URI="viking:"; URI="${URI}//user/default/memories"
ov reindex "$URI" --mode semantic_and_vectors --wait true
```

Verify: `ov search "some phrase from a memory"` should now return ranked hits,
and `find "$HOME/.openviking/data/vectordb/context/index" -type f` should show
real index artifacts under `default/versions/.../vector_index/`.

> **Already fixed upstream** — issue [#4011](https://github.com/volcengine/OpenViking/issues/4011)
> (closed 2026-08-25), fix PRs [#3995](https://github.com/volcengine/OpenViking/pull/3995),
> [#3971](https://github.com/volcengine/OpenViking/pull/3971),
> [#4033](https://github.com/volcengine/OpenViking/pull/4033) — same
> `.encode("utf-8")` fix. If you can, **upgrade to openviking >= 0.4.14**
> instead of carrying the local patch; the patch above is only needed on 0.4.13.


---

## Contribution Targets

1. **tree-sitter sdists** (missing `scanner.c` / `common/scanner.h`):
   tree-sitter-python, tree-sitter-c-sharp, tree-sitter-lua,
   tree-sitter-typescript, tree-sitter-php.
2. **grpc/grpc**: `setup.py` should handle `sys.platform == "android"` (c-ares config).
3. **machine-uid**: `pub use machine_id` should be `#[cfg]`-gated.
4. **openviking**: consider making `s3`/`cache-redis` opt-in, not default features.
5. **termux-packages**: submit an `openviking` recipe (see `termux-recipe/`).
7. ~~**volcengine/OpenViking**~~ — the xxhash str bug is **already fixed upstream**
   (issue [#4011](https://github.com/volcengine/OpenViking/issues/4011), PRs
   [#3995](https://github.com/volcengine/OpenViking/pull/3995) /
   [#3971](https://github.com/volcengine/OpenViking/pull/3971) /
   [#4033](https://github.com/volcengine/OpenViking/pull/4033)); upgrade to
   openviking >= 0.4.14.
6. **DeepSeek Harness / grun**: when running node through a glibc loader, child
   processes should resolve the *real* node binary instead of `process.execPath`.
6. **DeepSeek Harness / grun**: when running node through a glibc loader, child
   processes should resolve the *real* node binary instead of `process.execPath`.
---

## Related Guides (aider-chat — the same tricks, applied to another heavy package)

This guide's fixes (libpython-link, rustc 1.98 ICE workarounds,
`__ANDROID_MIN_SDK_VERSION__`, wheel-first builds) were also applied to
**aider-chat** on the same device:

- **[aider-chat-termux-wheels GUIDE.md](https://github.com/skoll43/aider-chat-termux-wheels/blob/main/GUIDE.md)**
  — the original Feb 2026 guide (Python 3.12, retag trick, tree-sitter-yaml fix).
- **[UPDATE-2026.md](https://github.com/skoll43/aider-chat-termux-wheels/blob/main/UPDATE-2026.md)**
  — the August 2026 update: aider **0.86.3.dev53 (git main)** on Python 3.14,
  using `apt` prebuilt numpy/scipy/tokenizers, exact-pinned pure-python wheels,
  and only ~15 source-built wheels. The same libpython-link discovery applies.

Key takeaway shared by both: **check `pkg`/apt and PyPI pure wheels before
building anything** — the heavy Rust/C builds are the only ones that genuinely
need the source-build machinery in this guide.


---

## ☕ Support

If this guide saved you hours of compilation, consider buying me a coffee:

[![Buy Me a Coffee](https://img.shields.io/badge/Buy_Me_A_Coffee-FFDD00?style=flat-square&logo=buy-me-a-coffee&logoColor=black)](https://www.buymeacoffee.com/Lukl)

<https://www.buymeacoffee.com/Lukl>

---

*Document started: August 24, 2026*  
*OpenViking 0.4.13 confirmed working on Android aarch64 (historical — device now runs 0.4.16)*  
*2026-08-25: DeepSeek Harness memory bundle wired in — config (Voyage + DeepSeek),
tzdata fix, run/fix/ping helpers, home-screen shortcut, and the `grun` spawn fix.*

---

## 2026-08-26 Addendum: Upgrading to 0.4.16 (executed on-device)

OpenViking **0.4.16** is live on this device (all doctor checks PASS, recall verified).
Full execution notes: `~/Proyecto/openviking-upgrade-plan.md`. What changed vs 0.4.13:

- **No final 0.4.16 on PyPI** — use the GitHub tag
  `https://github.com/volcengine/OpenViking/archive/refs/tags/v0.4.16.tar.gz`.
- **New build system**: `setup.py` (setuptools) orchestrates three native stages —
  `cargo build --release` for the new Rust `ov` CLI (`crates/ov_cli` → `openviking/bin/ov`,
  Python wrapper `openviking_cli.rust_cli`), `maturin build` for `ragfs-python`
  (`crates/ragfs-python` → `openviking/lib/ragfs_python.abi3.so`), and CMake for the C++
  engine (`src/` → `openviking/storage/vectordb/engine/_native.abi3.so`, vendored
  leveldb/spdlog/krl in `third_party/`). Crates now live at top-level `crates/`.
- **Build env needed additionally**: `OPENVIKING_VERSION=0.4.16`,
  `SETUPTOOLS_SCM_PRETEND_VERSION_FOR_OPENVIKING=0.4.16` (git archive has no scm metadata),
  `OV_SKIP_STUDIO_BUILD=1` (skip the web-studio vite build; /studio simply isn't mounted).
- **Stale-cargo-cache mtime trap**: GitHub tag archives carry commit-date mtimes, which
  can be OLDER than fingerprints recorded by a previous build in the shared
  `CARGO_TARGET_DIR` — cargo then reuses stale rlibs of path-deps (ragfs-python failed
  with `no field 'lease_ref' on PathLockHandoffRef`). Fix: `find <checkout> -type f -exec
  touch {} +` before building.
- **Patches (moved paths)**: root `Cargo.toml` `[profile.release]` `lto=false opt-level=2`;
  `crates/ragfs-python/Cargo.toml` `default=["extension-module"]`;
  `crates/ragfs-python/pyproject.toml` `[tool.maturin] features=[]`. machine-uid pin
  still 0.5.4 (cache patch valid). Local xxhash patch dropped (fixed in 0.4.15).
- **patchelf**: only the CMake-built `_native.abi3.so` needs `--add-needed libpython3.14.so`;
  the maturin-built ragfs .so already links libpython.
- All 0.4.16 Python deps (scrapy, pdfplumber, trafilatura, openviking-sdk, litellm, …)
  were already satisfied by the 0.4.13 venv.
