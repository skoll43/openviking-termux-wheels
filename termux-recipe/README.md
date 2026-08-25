# Termux Package Recipes for OpenViking (+ Tier 1 deps)

Recipes for **OpenViking** and its native dependency set.

**Primary strategy: TUR-first.** Recipes in [`tur/`](tur/) follow the
[termux-user-repository](https://github.com/termux-user-repository/tur)
layout and are ready to copy into a TUR fork. Recipes in [`packages/`](packages/)
are the same set aimed at the official
[termux-packages](https://github.com/termux/termux-packages) repository
(port them after TUR acceptance).

## Status

| Task | State |
|------|-------|
| `build.sh` (maturin, modeled on python-cryptography) | ✅ done |
| libpython-link fix (`patchelf --add-needed`) | ✅ done |
| rustc 1.98 ICE workarounds (LTO off, opt-level 2) | ✅ done |
| s3/redis default-feature removal | ✅ done |
| `__ANDROID_MIN_SDK_VERSION__=30` (tokenizers/esaxx) | ✅ done |
| SHA256 of source tarball | ⬜ TODO — compute before PR |
| Docker build-system test (`./build-package.sh`) | ⬜ TODO |
| Import smoke tests | ⬜ TODO |

## ⚠️ Before you submit: the packaging policy

termux-packages has a **packaging policy** (see `CONTRIBUTING.md`) that says
packages *"installable through language-specific package managers"* (pip) are
normally **not accepted**. The exception is packages whose native extensions
are impractical to build on-device — that's why `python-numpy`, `python-scipy`,
`python-tokenizers`, `python-cryptography`, `python-grpcio`, etc. *are* in the
repo. OpenViking qualifies: it needs a Rust workspace (with the AWS SDK in its
default features!), 12 tree-sitter grammars, grpcio, and a vector engine.

In your PR description, lead with that: *"builds require cross-compiling a Rust
workspace + tree-sitter grammars; a pip source-build takes hours on-device."*

## The dependency-bootstrap problem

A single OpenViking recipe cannot stand alone: it needs its native dependencies
as separate termux packages (termux builds each package in isolation; pip
cross-building them inside the OpenViking recipe is extremely slow and
fragile).

**In official termux-packages** (declare as `TERMUX_PKG_DEPENDS`):

```
python-grpcio, python-brotli, python-pillow,
python-psutil, python-cryptography, python-lxml
```

**TUR-only** (`termux-user-repository` — an official package CANNOT depend on
these, so they also need official recipes first):

```
python-tokenizers, python-tiktoken
```

**Missing everywhere** (each is a `maturin` or `setuptools`
build; each needs the same `patchelf --add-needed libpython` fix in
`termux_step_post_make_install`):

```
python-pydantic-core, python-tree-sitter, python-tree-sitter-language-pack,
python-tree-sitter-python, python-tree-sitter-javascript, python-tree-sitter-typescript,
python-tree-sitter-java, python-tree-sitter-cpp, python-tree-sitter-rust,
python-tree-sitter-go, python-tree-sitter-c-sharp, python-tree-sitter-php,
python-tree-sitter-lua, python-orjson, python-watchfiles, python-fastuuid,
python-jiter, python-rpds-py, python-xxhash, python-aiohttp, python-regex,
python-cffi, python-markupsafe, python-argon2-cffi-bindings
```

**Light / pure-Python** (bundle via `TERMUX_PKG_PYTHON_TARGET_DEPS`, exactly like
`python-cryptography` bundles `cffi`):

```
pydantic, pyyaml, httpx, openai, fastapi, uvicorn, litellm, protobuf,
opentelemetry-*, loguru, argon2-cffi, mcp, pathspec, grep-ast, … (see build.sh)
```

### Recommended submission order

1. **Tier 1 — Rust/C extensions with no python deps** — ✅ **recipes scaffolded
   in [`packages/`](packages/README.md)**: `python-cffi`, `python-pyyaml`,
   `python-markupsafe`, `python-regex`, `python-xxhash`, `python-jiter`,
   `python-rpds-py`, `python-fastuuid`, `python-orjson`, `python-watchfiles`.
2. **Tier 2 — depend on Tier 1**: `python-pydantic-core`, `python-aiohttp`
   (+ `python-frozenlist`, `python-multidict`, `python-propcache`,
   `python-yarl`), `python-argon2-cffi-bindings`.
3. **Tier 3 — tree-sitter set**: `python-tree-sitter` (base), then each grammar
   (`-c-sharp`, `-php`, `-python`, `-lua`, `-typescript` need the missing
   scanner source patches from GUIDE.md Step 8), then `python-tree-sitter-language-pack`.
4. **Tier 4 — the app**: `openviking`.

That is a *large* PR series. An alternative that maintainers sometimes accept:
submit the whole set in one PR with a single commit per package.

### Alternative route: TUR first, official later

**TUR** ([termux-user-repository](https://github.com/termux-user-repository/tur))
is the community repo with a lower acceptance bar — it already hosts
`python-tokenizers` and `python-tiktoken`. Two possible strategies:

1. **TUR-first**: submit the Tier 1 recipes + `openviking` to TUR (packages
   live in `tur/<name>/`), get everything installable for users quickly, then
   port the set to official termux-packages later.
2. **Official-only**: land Tiers 1–4 in termux-packages directly (more
   review, but the recipes are identical — only `TERMUX_PKG_MAINTAINER` and
   the repo path change).

TUR recipe layout (from `tur/python-tokenizers`): same `build.sh` format,
`TERMUX_PKG_MAINTAINER="@termux-user-repository"`.

## How to submit — TUR-first (recommended)

The `tur/` directory in this repo mirrors the TUR layout exactly
(`tur/<name>/build.sh`). TUR already hosts `python-tokenizers` and
`python-tiktoken`, so the OpenViking TUR recipe can depend on them directly.

```bash
# 1. Fork + clone TUR
gh repo fork termux-user-repository/tur --clone
cd tur

# 2. Copy the recipes in (all 11: 10 Tier 1 + openviking)
cp <this-repo>/termux-recipe/tur/python-* ./tur/ -r
cp <this-repo>/termux-recipe/tur/openviking ./tur/ -r

# 3. Fill in the real SHA256s (each recipe has TODO_REPLACE_WITH_SHA256)
for d in tur/python-cffi tur/python-pyyaml tur/python-markupsafe tur/python-regex \
         tur/python-xxhash tur/python-jiter tur/python-rpds-py tur/python-fastuuid \
         tur/python-orjson tur/python-watchfiles tur/openviking; do
  echo "TODO: sha256sum the tarball in $d/build.sh"
done

# 4. Build-test each package (TUR has its own docker builder)
./scripts/run-docker.sh ./build-package.sh -I python-cffi   # repeat per package

# 5. Commit + PR (one PR for Tier 1 first, then openviking)
git checkout -b add-openviking-deps
git add tur/
git commit -m "new packages: openviking dependency set (tier 1)"
git push origin add-openviking-deps
gh pr create --title "new packages: openviking deps (tier 1)" --body-file pr-body.md
```

### Official termux-packages later

The `packages/` directory keeps the same recipes in the official layout
(`@skoll43` maintainer, `packages/<name>/`). Once TUR proves the set works,
port them over — the only differences are the maintainer field, the repo path,
and that `python-tokenizers`/`python-tiktoken` also need official recipes.

## PR description template (TUR)

```markdown
Adds the native dependency set for OpenViking
(https://github.com/volcengine/OpenViking — agent-native context database,
AGPL-3.0). These 10 packages are its Tier 1 native deps; the OpenViking recipe
itself follows in a separate PR.

Why package them: none ship aarch64-linux-android wheels on PyPI; each would
compile from source on-device (Rust/cross-builds, hours on a phone).

Recipe notes:
- maturin/setuptools cross-builds following the existing python-tokenizers
  recipe conventions
- libpython linked via patchelf in termux_step_post_make_install (Py* data
  symbols do not resolve from the main executable on Android — same fix as
  python-cryptography in termux-packages)

Maintained with ❤️ — if this set saved you time:
☕ https://www.buymeacoffee.com/Lukl
```

## PR description template (openviking, after Tier 1 lands)

```markdown
OpenViking is an agent-native context database (tiered L0/L1/L2 memory stack
exposed as a viking:// filesystem), AGPL-3.0, by Volcengine.

Why package it despite the pip policy: its build compiles a Rust workspace
(tokio, pyo3, plus the AWS SDK in the default features — disabled here) and
depends on grpcio + 12 tree-sitter grammars + a vector engine. A pip
source-build takes hours on-device; the official PyPI release ships no
aarch64-linux-android wheels.

Recipe notes:
- maturin build modeled on python-cryptography
- `s3`/`cache-redis` default features removed (local build)
- workspace `lto=true` + `opt-level=3` disabled (rustc 1.98 ICE)
- libpython linked via patchelf (maturin doesn't link cdylib against libpython)
- `__ANDROID_MIN_SDK_VERSION__=30` for tokenizers' esaxx-rs

Maintained with ❤️ — if this package saved you time:
☕ https://www.buymeacoffee.com/Lukl
```

## Upstream issues to file (while you're at it)

| Issue | Where |
|-------|-------|
| sdist missing scanner.c / scanner.h | tree-sitter-python, tree-sitter-c-sharp, tree-sitter-lua, tree-sitter-typescript, tree-sitter-php |
| grpcio setup.py: no `android` branch for c-ares config | grpc/grpc |
| machine-uid 0.5.4: unconditional `pub use machine_id` | Hanaasagi/machine-uid |
| `s3`/`cache-redis` as default features | volcengine/OpenViking |

## Full guide

[GUIDE.md](../GUIDE.md)
