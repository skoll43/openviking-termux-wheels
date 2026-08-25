# Maintained with ❤️ — if this package saved you time:
# https://www.buymeacoffee.com/Lukl
# Termux package recipe: openviking
#
# Modeled on packages/python-cryptography/build.sh — OpenViking is also a
# maturin-built Python package with Rust extensions that must link libpython
# on Android (see termux_step_post_make_install).
#
# ⚠️ DEPENDENCY NOTE: several of OpenViking's native dependencies do NOT yet
# exist as official termux-packages. Repo status (verified Aug 2026):
#
#   OFFICIAL termux-main:
#     python-grpcio, python-brotli, python-pillow, python-psutil,
#     python-cryptography, python-lxml   ✅ declare as TERMUX_PKG_DEPENDS
#
#   TUR (termux-user-repository — already hosted here, usable as deps):
#     python-tokenizers, python-tiktoken  ✅
#
#   NOWHERE (each needs its own recipe first — Tier 1 scaffolded in ../packages):
#     python-pydantic-core, python-tree-sitter, python-tree-sitter-language-pack,
#     python-tree-sitter-python/javascript/typescript/java/cpp/rust/go/c-sharp/php/lua,
#     python-orjson, python-watchfiles, python-fastuuid, python-jiter,
#     python-rpds-py, python-xxhash, python-aiohttp, python-regex,
#     python-cffi, python-markupsafe, python-argon2-cffi-bindings
#
# See README.md for the full bootstrap strategy (and the TUR alternative).

TERMUX_PKG_HOMEPAGE=https://openviking.ai
TERMUX_PKG_DESCRIPTION="Agent-native context database (tiered memory stack, viking:// filesystem)"
TERMUX_PKG_LICENSE="AGPL-3.0"
TERMUX_PKG_LICENSE_FILE="LICENSE"
TERMUX_PKG_MAINTAINER="@termux-user-repository"
TERMUX_PKG_VERSION="0.4.13"
TERMUX_PKG_SRCURL="https://github.com/volcengine/OpenViking/archive/refs/tags/v${TERMUX_PKG_VERSION}.tar.gz"
TERMUX_PKG_SHA256="6f01f5373d0f3e0ad1f823419df7fdb54e8047e4112ce8b0c7bfa9acd8899d01_OF_TARBALL"  # sha256sum after download
TERMUX_PKG_BUILD_IN_SRC=true
# Existing heavy native deps in termux-packages:
TERMUX_PKG_DEPENDS="python, python-grpcio, python-tokenizers, python-tiktoken, python-brotli, python-pillow, python-psutil, python-cryptography, python-lxml"
# Build-time toolchain (maturin is the build backend; setuptools/setuptools-scm
# are needed by openviking's pyproject build-system.requires):
TERMUX_PKG_PYTHON_COMMON_BUILD_DEPS="maturin, wheel, setuptools, setuptools-scm"
# Light pure-python runtime deps, bundled via pip (same approach as
# python-cryptography bundling cffi). Heavy/missing native deps are handled by
# TERMUX_PKG_DEPENDS once their own recipes exist.
TERMUX_PKG_PYTHON_TARGET_DEPS="pydantic, pyyaml, httpx, openai, requests, fastapi, uvicorn, litellm, pdfplumber, scrapy, trafilatura, python-docx, python-pptx, openpyxl, ebooklib, apscheduler, jinja2, tabulate, protobuf, typer, opentelemetry-api, opentelemetry-sdk, loguru, argon2-cffi, mcp, pathspec, grep-ast"

termux_step_pre_configure() {
	# ── rustc 1.98 ICE workarounds ────────────────────────────────────────
	# OpenViking's workspace sets `lto = true` and `opt-level = 3` in
	# [profile.release]; both ICE rustc 1.98 on aarch64-linux-android.
	export CARGO_PROFILE_RELEASE_LTO=false
	export CARGO_PROFILE_RELEASE_OPT_LEVEL=2

	# ── drop the enterprise backends (phone build) ───────────────────────
	# ragfs-python's default features are ["extension-module", "s3",
	# "cache-redis"]. `s3` pulls the entire AWS SDK; `cache-redis` pulls a
	# Redis client. Neither is needed for a local instance; the tiered
	# L0/L1/L2 memory stack is not feature-gated.
	sed -i 's/^lto = true/lto = false/; s/^opt-level = 3/opt-level = 2/' \
		src/Cargo.toml
	sed -i 's/^default = \["extension-module", "s3", "cache-redis"\]/default = ["extension-module"]/' \
		src/crates/ragfs-python/Cargo.toml
	sed -i 's/^features = \["s3"\]/features = []/' \
		src/crates/ragfs-python/pyproject.toml
}

termux_step_configure() {
	termux_setup_rust
	export CARGO_BUILD_TARGET="${CARGO_TARGET_NAME}"
	export PYO3_CROSS_LIB_DIR="${TERMUX_PREFIX}/lib"
	export ANDROID_API_LEVEL="${TERMUX_PKG_API_LEVEL}"
	# tokenizers / esaxx-rs needs API 30 for pthread_cond_clockwait:
	export CFLAGS_${CARGO_TARGET_NAME//-/_}+=" -D__ANDROID_MIN_SDK_VERSION__=30"
	export CXXFLAGS_${CARGO_TARGET_NAME//-/_}+=" -D__ANDROID_MIN_SDK_VERSION__=30"
}

termux_step_make_install() {
	# The Python package lives in the src/ subdirectory of the workspace.
	cd "${TERMUX_PKG_SRCDIR}/src"
	export ANDROID_API_LEVEL="$TERMUX_PKG_API_LEVEL"
	# --no-build-isolation: use the cross-built maturin, not a host one.
	cross-pip install --no-build-isolation --no-deps . --prefix "$TERMUX_PREFIX"
}

termux_step_post_make_install() {
	# maturin does not link the cdylib against libpython (it assumes the
	# symbols resolve from the process on Linux). On Android/bionic, Python
	# *data* symbols (_Py_NoneStruct, PyExc_*, PyModule_Type) do NOT resolve
	# from the main executable — the module must link libpython directly.
	# Same fix as python-cryptography.
	local SITE="${TERMUX_PREFIX}/lib/python${TERMUX_PYTHON_VERSION}/site-packages/openviking"
	patchelf --add-needed "libpython${TERMUX_PYTHON_VERSION}.so" \
		"${SITE}/storage/vectordb/engine/_native.abi3.so"
	patchelf --add-needed "libpython${TERMUX_PYTHON_VERSION}.so" \
		"${SITE}/lib/ragfs_python.abi3.so"
}
