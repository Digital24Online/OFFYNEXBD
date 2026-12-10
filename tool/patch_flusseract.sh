#!/usr/bin/env bash
set -euo pipefail

PUB_CACHE_DIR="${PUB_CACHE:-$HOME/.pub-cache}"
PACKAGE_FILE="$(find "$PUB_CACHE_DIR/hosted/pub.dev" -path '*/flusseract-*/lib/flusseract_bindings.dart' -print -quit)"
if [[ -z "$PACKAGE_FILE" || ! -f "$PACKAGE_FILE" ]]; then
  echo "flusseract FFI binding source was not found in PUB_CACHE." >&2
  exit 1
fi
PACKAGE_DIR="$(dirname "$(dirname "$PACKAGE_FILE")")"
PACKAGE_PUBSPEC="$PACKAGE_DIR/pubspec.yaml"
if [[ ! -f "$PACKAGE_PUBSPEC" ]]; then
  echo "flusseract package pubspec.yaml was not found." >&2
  exit 1
fi

python3 - "$PACKAGE_FILE" "$PACKAGE_PUBSPEC" <<'PY'
from pathlib import Path
import sys

bindings_path = Path(sys.argv[1])
pubspec_path = Path(sys.argv[2])
package_dir = bindings_path.parent.parent

source = bindings_path.read_text()
if "late final FlusseractBindings flusseract =" not in source:
    start = "final DynamicLibrary _dylib = () {"
    end = "}();\n\n/// The bindings to the native functions in [_dylib]."
    if start not in source or end not in source:
        raise SystemExit("Unexpected flusseract FFI binding layout; refusing an unsafe patch.")
    source = source.replace(start, "DynamicLibrary _loadDynamicLibrary() {", 1)
    source = source.replace(end, "}\n\n/// The bindings to the native functions in [_loadDynamicLibrary].", 1)
    source = source.replace(
        "final FlusseractBindings flusseract = FlusseractBindings(_dylib);",
        "late final FlusseractBindings flusseract = FlusseractBindings(_loadDynamicLibrary());",
        1,
    )
    bindings_path.write_text(source)

# Flusseract's published Android FFI target declares minSdk 31. OFFYNEXBD
# supports Android 24, so keep this FFI plugin on iOS/desktop only; Android
# continues using the existing OCR engine. Regenerate Flutter plugin metadata
# after this package metadata adjustment.
pubspec = pubspec_path.read_text()
android_plugin = "      android:\n        ffiPlugin: true\n"
if android_plugin in pubspec:
    pubspec = pubspec.replace(android_plugin, "", 1)
    pubspec_path.write_text(pubspec)

# Flusseract declares ExternalProject builds for every Android, iOS and
# macOS architecture in each platform CMake configure. On Windows, CMake
# otherwise adds all of those unrelated cross-platform downloads to the
# default build and fails trying to invoke Apple/Android toolchains. Keep
# those projects out of the default target; the plugin's explicit Apple and
# Android aggregate targets still build their required dependencies.
build_functions_path = package_dir / "src" / "cmake" / "BuildFunctions.cmake"
if build_functions_path.is_file():
    build_functions = build_functions_path.read_text()
    external_project_call = 'externalproject_add("ext_${TARGET}"'
    replacement = external_project_call + "\n    EXCLUDE_FROM_ALL TRUE"
    if "EXCLUDE_FROM_ALL TRUE" not in build_functions:
        count = build_functions.count(external_project_call)
        if count != 2:
            raise SystemExit(
                "Unexpected Flusseract BuildFunctions.cmake layout; "
                f"expected 2 ExternalProject declarations, found {count}."
            )
        build_functions = build_functions.replace(external_project_call, replacement)
        build_functions_path.write_text(build_functions)

print("Prepared lazy Flusseract FFI loading and retained Android minSdk 24.")
PY

flutter pub get
