# OpenViking y DeepSeek Harness en Termux

Registro de una actualización en Termux nativo con Android ARM64, API 24 como objetivo de compilación y Python 3.14. El entorno ya tenía instalado `dsh` y un entorno virtual funcional de OpenViking en `~/openviking/.venv`.

| Componente | Resultado comprobado |
| --- | --- |
| Plugin de memoria del perfil web | Actualizado de 0.2.1 a 1.0.5. `dsh` 0.2.2-rc.5 dejó de rechazarlo por incompatibilidad de versión. |
| Perfil web existente | Los paquetes de agentes, sesiones y herramientas de 0.1.0-rc.8 siguen bloqueando el arranque y la activación del plugin. |
| Servidor OpenViking | 0.4.16 sigue instalado y respondió HTTP 200 en `/health` con almacenamiento temporal. El CLI 0.5.8 ya reporta su versión. Las ruedas de 0.5.8 y LiteLLM 1.103.10 ya se generaron para Android. La instalación de prueba de 0.5.8 pasó `pip check` y respondió HTTP 200 en `/health` tras el ajuste de enlace que se documenta abajo. |
| Dependencias para 0.5.8 | Se generaron las ruedas para Android de `tree-sitter-php` 0.24.1, `tree-sitter-rust` 0.24.0, `tree-sitter-c-sharp` 0.23.1 y `tree-sitter-language-pack` 1.13.3. También se generó la rueda de RapidFuzz 3.14.7 en Python puro. |

## Instalar las ruedas publicadas de OpenViking 0.5.8

Descarga las seis ruedas individuales y `SHA256SUMS` en un directorio vacío. La prepublicación incluye OpenViking 0.5.8, LiteLLM 1.103.10, Tree-sitter Language Pack 1.13.3, Firecrawl AnyDoc 0.2.5, Tree-sitter PHP 0.24.1 y Tree-sitter TypeScript 0.23.2. [Descargas de OpenViking 0.5.8](https://github.com/skoll43/openviking-termux-wheels/releases/tag/v0.5.8-termux.1)

Ejecuta los comandos desde el directorio de descarga. Sustituye `/ruta/al/venv-de-prueba` por un entorno virtual de prueba separado que ya tenga una instalación funcional de OpenViking. Pip resuelve las demás dependencias y puede compilarlas en Termux.

```sh
sha256sum -c SHA256SUMS &&
  /ruta/al/venv-de-prueba/bin/python -m pip install --upgrade ./*.whl tzdata &&
  /ruta/al/venv-de-prueba/bin/python -m pip check &&
  /ruta/al/venv-de-prueba/bin/ov --version
```

En Termux, `tzdata` proporciona a Python la base de datos de zonas horarias. Sin ese paquete, un entorno nuevo puede pasar `pip check` y fallar al arrancar con `ZoneInfoNotFoundError`.

Las ruedas publicadas pasaron `pip check` en un entorno nuevo de Python 3.14 con ruedas auxiliares de Termux y dependencias compatibles. El servidor respondió HTTP 200 en `/health` con almacenamiento temporal. La prepublicación incluye la rueda de TypeScript que se usó en la prueba. El archivo fuente de PyPI para `tree-sitter-typescript==0.23.2` no se pudo compilar en Termux porque carecía de `common/scanner.h`. Si pip no puede compilar `fastuuid==0.14.0`, usa la rueda del archivo `rust` de la versión anterior. Extrae las ruedas necesarias en otro directorio y pásalo a pip con `--find-links`. Otras dependencias pueden requerir compilación. [Ruedas de la versión anterior](https://github.com/skoll43/openviking-termux-wheels/releases/tag/v0.4.13)

Queda pendiente verificar la migración de datos y la integración de memoria con DSH.

## Cuándo hace falta el servidor

`dsh web` puede arrancar por sí solo. Para usar la memoria, el plugin necesita una instancia accesible de OpenViking, ya sea local o remota. La documentación del plugin 1.0.5 no fija una versión mínima del servidor. Las funciones que dependen de herramientas específicas, como la búsqueda de reglas, requieren que el servidor las anuncie en `/mcp`. Comprueba las funciones que necesitas antes de intentar la compilación nativa de 0.5.8. [Requisitos del plugin de memoria](https://github.com/volcengine/OpenViking/tree/main/examples/dsh-memory-plugin#requirements)

## Actualizar el plugin del perfil web

Con `dsh` disponible en el PATH, guarda una copia del perfil y actualiza el paquete.

```sh
state="${DSH_HOME:-$HOME/.dsh}"
backup=$(mktemp -d "$state/web-plugin-backup.XXXXXX") &&
  cp -a "$state/profiles/web" "$backup/web" &&
  dsh plugin --profile web add @openviking/dsh-memory-plugin@1.0.5 --save-exact
node -p 'require(process.argv[1]).version' \
  "$state/profiles/web/node_modules/@openviking/dsh-memory-plugin/package.json"
```

La última línea debe mostrar `1.0.5`. Si el registro de arranque contiene `startup failed` y sigue mostrando agentes, sesiones o herramientas de 0.1.0-rc.8, el perfil necesita una migración de sus plugins principales. En el entorno examinado, paquetes de esa versión en `profiles/web/node_modules/@deepseek-ai` tenían prioridad sobre los paquetes 0.2.2-rc.5 disponibles en `profiles/node_modules/@deepseek-ai`. [Documentación del plugin de memoria](https://github.com/volcengine/OpenViking/tree/main/examples/dsh-memory-plugin)

Para comprobar el runtime independientemente del perfil anterior, inicia una instancia con un directorio temporal. Abre manualmente la URL que imprime el proceso. La URL contiene un token de sesión, así que omítela al compartir los registros.

```sh
DSH_HOME="$(mktemp -d)" dsh web --no-open
```

El perfil limpio levantó el servidor local y devolvió HTTP 303 en la URL inicial. `--no-open` evita el fallo del lanzador automático en Termux. Tras instalar el plugin en un perfil de prueba, el servidor web también arrancó, pero el subproceso MCP del plugin falló con `invalid ELF header`. El lanzador basado en `grun` hacía que `process.execPath` apuntara al cargador de glibc. Eliminar `LD_PRELOAD` al invocar directamente el binario de Node corrigió la ruta devuelta por `process.execPath` en una prueba puntual. La integración MCP completa queda pendiente.

## Preparar las ruedas para OpenViking 0.5.8

Los archivos oficiales de 0.5.8 incluyen una distribución fuente y ruedas para otras plataformas. En Termux nativo se usó la distribución fuente. Los siguientes comandos suponen que ya existe el entorno virtual funcional y que están disponibles Clang, Rust con Cargo, CMake, Ninja y las herramientas de compilación de Python. [OpenViking 0.5.8 en PyPI](https://pypi.org/project/openviking/0.5.8/#files)

```sh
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

"$ov_python" -m pip wheel --no-deps --no-build-isolation \
  --wheel-dir "$build_dir" \
  'tree-sitter-php @ https://codeload.github.com/tree-sitter/tree-sitter-php/tar.gz/refs/tags/v0.24.1'

"$ov_python" -m pip wheel --no-deps --no-build-isolation \
  --config-settings=wheel.cmake=false --wheel-dir "$build_dir" rapidfuzz==3.14.7
```

El objetivo versionado de Clang resolvió el error `Unversioned target triples are not supported!` al compilar `ring`. La versión 0.24.1 de `tree-sitter-php` está fijada por OpenViking y no tiene rueda para Android en PyPI. El tag de origen sí permite generar una rueda local. La rueda de RapidFuzz omite la extensión C++ y usa la implementación en Python. `OV_SKIP_STUDIO_BUILD=1` omite la interfaz Studio. [Archivos de tree-sitter-php 0.24.1](https://pypi.org/project/tree-sitter-php/0.24.1/#files) · [Código de la versión 0.24.1](https://github.com/tree-sitter/tree-sitter-php/tree/v0.24.1)

## Ajustar el CLI para Android y compilar el servidor

Descarga la distribución fuente `openviking-0.5.8.tar.gz` de PyPI, extráela dentro de `$build_dir` y aplica estos cambios sobre esa copia local.

1. En `crates/ov_cli/Cargo.toml`, mueve `machine-uid = "0.5"` del bloque `[dependencies]` a un bloque `[target.'cfg(not(target_os = "android"))'.dependencies]`.
2. En `crates/ov_cli/src/config.rs`, cambia el cuerpo de `get_or_create_machine_id` por el siguiente código. Android usa el valor `default` que el CLI ya contemplaba para sistemas sin un identificador disponible. Los otros sistemas siguen consultando `machine-uid`.

```rust
#[cfg(not(target_os = "android"))]
if let Ok(id) = machine_uid::get() {
    return Ok(id);
}
Ok("default".to_string())
```

```sh
"$ov_python" -m pip wheel --no-deps --no-build-isolation \
  --wheel-dir "$build_dir" "$build_dir/openviking-0.5.8"
```

El cambio aborda el error Rust `unresolved import machine_id` en `machine-uid` 0.5.4. La compilación mantenía fijadas las dependencias de la versión 0.5.8 y usaba un directorio Cargo persistente entre intentos. Si dos compilaciones comparten ese directorio, Cargo las pone en cola. Para identificar un bloqueo, revisa el directorio de trabajo del proceso antes de intervenir.

## Verificar el arranque de 0.5.8

Instala la rueda resultante y sus dependencias en un entorno virtual de prueba con `pip install --find-links "$build_dir" "$wheel"`, donde `wheel` es la ruta a la rueda de OpenViking 0.5.8. Usa la ruta al Python de ese entorno para `pip check`. Para probar el arranque de `openviking-server`, usa un directorio de almacenamiento temporal y consulta `/health` en un puerto local libre. Registra el resultado antes de actualizar el entorno principal.

En la prueba de 0.5.8, el enlazador predeterminado de Clang abortó en Android al compilar tanto RAGFS como LiteLLM 1.103.10, con el mensaje `Pointer tag ... was truncated`. Las dos ruedas se completaron usando un ejecutable `cc` en el PATH del proceso de compilación que llama a `clang -fuse-ld=mold "$@"`. Mantén ese cambio dentro del entorno de compilación.

En Android, el arranque de 0.5.8 falló con `cannot locate symbol "PyExc_TypeError"`. Se corrigió el enlace en las extensiones de OpenViking, LiteLLM, Firecrawl AnyDoc y tree-sitter-language-pack que referían símbolos de CPython sin declarar `libpython3.14.so`. Tras desempaquetar las ruedas con `python -m wheel unpack`, se aplicó `patchelf --add-needed libpython3.14.so` a las extensiones afectadas y se reconstruyeron las ruedas con `python -m wheel pack`. Las extensiones reconstruidas coinciden byte por byte con las del entorno que respondió HTTP 200 en `/health`.
