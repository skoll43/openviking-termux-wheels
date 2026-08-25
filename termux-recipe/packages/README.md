# Tier 1 recipes — prerequisite Python packages

These are the "no python deps" native packages that must land in
termux-packages **before** `openviking` can be submitted. Each is a standard
cross-build (maturin or setuptools) with the libpython-link fix.

| Package | Version | Build | Notes |
|---------|---------|-------|-------|
| `python-cffi` | 2.1.1 | setuptools (C) | base for many bindings |
| `python-pyyaml` | 6.0.3 | setuptools (C) | |
| `python-markupsafe` | 3.0.3 | setuptools (C) | |
| `python-regex` | 2026.7.19 | setuptools (C) | |
| `python-xxhash` | 4.0.1 | maturin (Rust) | |
| `python-jiter` | 0.16.0 | maturin (Rust) | openai/litellm dependency |
| `python-rpds-py` | 2026.6.3 | maturin (Rust) | |
| `python-fastuuid` | 0.14.0 | maturin (Rust) | litellm dependency |
| `python-orjson` | 3.12.0 | maturin (Rust) | |
| `python-watchfiles` | 1.2.0 | maturin (Rust) | |

## Common TODOs before any of these are PR-ready

1. ~~**SHA256**~~ — ✅ filled (computed Aug 2026). Re-verify with `sha256sum` if you change versions.
2. **License** — verify the SPDX identifier against the repo (fastuuid's
   license needs a manual check — PyPI metadata is empty).
3. **Build test** — run each in termux's Docker builder:
   `./scripts/run-docker.sh ./build-package.sh -I python-<name>`.
4. **The patchelf step** — verify the extension actually imports on-device:
   `python -c "import <module>"` after installing the .deb.

## Why the patchelf step is in every recipe

maturin/setuptools do not link the cdylib against libpython (Linux resolves
Py* symbols from the process). On Android/bionic, Python *data* symbols
(`PyExc_TypeError`, `_Py_NoneStruct`, `PyModule_Type`) do **not** resolve from
the main executable — the module must link `libpython3.14.so` directly.
`python-cryptography` in termux-packages does the same in its
`termux_step_post_make_install` — we are following that exact precedent.
