# OpenViking Termux Wheels

Pre-built Python wheels for **OpenViking 0.4.13 / 0.4.16** on Termux (Android aarch64, Python 3.14).

The release bundles provide prebuilt dependency wheels. OpenViking itself builds from source on Termux.

## Prerequisites

```bash
pkg update && pkg upgrade -y
pkg install python unzip curl -y
pip install uv
```

## Installation

**1. Create a virtual environment**

```bash
mkdir -p ~/openviking && cd ~/openviking
uv venv .venv
uv pip install --python .venv/bin/python pip setuptools setuptools-scm wheel
source .venv/bin/activate
```

**2. Download the wheels**

Download all four `.zip` files from the [Releases page](https://github.com/skoll43/openviking-termux-wheels/releases) into a `wheels/` directory:

```bash
mkdir wheels && cd wheels
curl -LO <release-url>/openviking-termux-core-py314.zip
curl -LO <release-url>/openviking-termux-rust-py314.zip
curl -LO <release-url>/openviking-termux-treesitter-py314.zip
curl -LO <release-url>/openviking-termux-heavy-py314.zip
unzip -o '*.zip'
cd ..
```

**3. Install the wheels**

```bash
pip install --no-deps wheels/*.whl
```

**4. Install OpenViking itself** (needs `maturin` + system `cmake` on PATH)

```bash
pkg install cmake
export CARGO_PROFILE_RELEASE_LTO=false CARGO_PROFILE_RELEASE_OPT_LEVEL=2
export LDFLAGS="-L$PREFIX/lib -lpython3.14"
uv pip install --python .venv/bin/python --no-build-isolation openviking==0.4.13
```

> This command pins the version covered by the published v0.4.13 bundles. To build 0.4.16, follow the “2026-08-26 Addendum” in [GUIDE.md](GUIDE.md), which uses the upstream source archive.

> OpenViking's own Rust engine still compiles from source (it's the package
> itself), but all of its heavy dependencies come from the prebuilt wheels.

**5. Configure & run**

```bash
openviking-server doctor
openviking-server init       # pick provider (Volcengine/OpenAI/Ollama...)
openviking-server            # start on 127.0.0.1:1933
```

## Wheel sets

| Zip | Contents |
|-----|----------|
| `openviking-termux-core-py314.zip` | C extensions + pure fallbacks (pyyaml, cffi, lxml, pillow, aiohttp deps…) |
| `openviking-termux-rust-py314.zip` | Rust (maturin, pydantic-core, cryptography, tokenizers, tiktoken…) |
| `openviking-termux-treesitter-py314.zip` | tree-sitter + 11 grammars + language-pack |
| `openviking-termux-heavy-py314.zip` | grpcio 1.83.0 |

## Building from source

Want to build everything yourself (or fix a wheel for a different Python)?
See **[GUIDE.md](GUIDE.md)** — it documents every patch and workaround,
including the libpython-link fix that makes these wheels importable at all.

## Experimental OpenViking 0.5.8 build

The Android CLI has been built and verified with `ov --version`. The Android wheels for OpenViking and LiteLLM 1.103.10 built successfully and passed dependency checks in a test environment. After adding the Termux libpython linkage, the server started and returned HTTP 200 at `/health` with temporary storage. The [Spanish Termux guide](GUIA-TERMUX.md) records the build steps and the DeepSeek Harness memory plugin update.

## Notes

- Wheels are tagged `android_24_arm64_v8a` and require **Python 3.14**.
- `s3`/`cache-redis` storage backends are not compiled in (phone build); the
  core tiered memory stack is fully functional.

## ☕ Support

If this saved you hours of compilation, consider buying me a coffee:

[![Buy Me a Coffee](https://img.shields.io/badge/Buy_Me_A_Coffee-FFDD00?style=flat-square&logo=buy-me-a-coffee&logoColor=black)](https://www.buymeacoffee.com/Lukl)

<https://www.buymeacoffee.com/Lukl>
