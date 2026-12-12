# OpenViking Termux Wheels

Prebuilt Python wheels for native Termux on Android ARM64 with Python 3.14. The 0.5.8 prerelease includes OpenViking itself. The older 0.4.13 release supplies dependency bundles for a source build.

## OpenViking 0.5.8 prerelease

Download the six individual wheels and `SHA256SUMS` into an empty directory. The release includes OpenViking 0.5.8, LiteLLM 1.103.10, Tree-sitter Language Pack 1.13.3, Firecrawl AnyDoc 0.2.5, Tree-sitter PHP 0.24.1, and Tree-sitter TypeScript 0.23.2. [OpenViking 0.5.8 prerelease](https://github.com/skoll43/openviking-termux-wheels/releases/tag/v0.5.8-termux.1)

From the download directory, verify the files and install them into a separate test environment based on a working OpenViking installation. Replace `/path/to/test-venv` with the path to that environment. Pip resolves the remaining dependencies, which may require native compilation on Termux.

```sh
sha256sum -c SHA256SUMS &&
  /path/to/test-venv/bin/python -m pip install --upgrade ./*.whl tzdata &&
  /path/to/test-venv/bin/python -m pip check &&
  /path/to/test-venv/bin/ov --version
```

On Termux, install `tzdata` in the virtual environment so Python can find its timezone database. Without it, a fresh environment can pass `pip check` and still raise `ZoneInfoNotFoundError` at startup.

The published wheels passed `pip check` and the server returned HTTP 200 from `/health` in a fresh Python 3.14 environment using supplemental Termux wheels, compatible dependency versions, and temporary storage. The release includes the tested TypeScript wheel because the PyPI source archive for `tree-sitter-typescript==0.23.2` failed to build on Termux without `common/scanner.h`. For `fastuuid==0.14.0`, use the wheel from the older `rust` bundle if pip cannot build it. Extract the needed wheels to a separate directory and pass it to pip with `--find-links`. Other dependencies may still need compilation. [Older Termux wheel bundles](https://github.com/skoll43/openviking-termux-wheels/releases/tag/v0.4.13)

Data migration and DeepSeek Harness memory integration remain unverified. [Spanish Termux build guide](GUIA-TERMUX.md)

## OpenViking 0.4.13 source build

### Prerequisites

```bash
pkg update && pkg upgrade -y
pkg install python unzip curl -y
pip install uv
```

### Installation

**1. Create a virtual environment**

```bash
mkdir -p ~/openviking && cd ~/openviking
uv venv .venv
uv pip install --python .venv/bin/python pip setuptools setuptools-scm wheel
source .venv/bin/activate
```

**2. Download the wheels**

Download all four `.zip` files from the [v0.4.13 release](https://github.com/skoll43/openviking-termux-wheels/releases/tag/v0.4.13) into a `wheels/` directory:

```bash
mkdir wheels && cd wheels
release_url=https://github.com/skoll43/openviking-termux-wheels/releases/download/v0.4.13
curl -LO "$release_url/openviking-termux-core-py314.zip"
curl -LO "$release_url/openviking-termux-rust-py314.zip"
curl -LO "$release_url/openviking-termux-treesitter-py314.zip"
curl -LO "$release_url/openviking-termux-heavy-py314.zip"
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

### v0.4.13 wheel sets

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

## Notes

- Wheels are tagged `android_24_arm64_v8a` and require **Python 3.14**.
- The 0.4.13 phone build supports the core tiered memory stack and omits the `s3` and `cache-redis` storage backends.

## ☕ Support

If this saved you hours of compilation, consider buying me a coffee:

[![Buy Me a Coffee](https://img.shields.io/badge/Buy_Me_A_Coffee-FFDD00?style=flat-square&logo=buy-me-a-coffee&logoColor=black)](https://www.buymeacoffee.com/Lukl)

<https://www.buymeacoffee.com/Lukl>
