#!/usr/bin/env bash
set -euo pipefail

PUB_CACHE_DIR="${PUB_CACHE:-$HOME/.pub-cache}"
PACKAGE_FILE="$(find "$PUB_CACHE_DIR/hosted/pub.dev" -path '*/flusseract-*/lib/flusseract_bindings.dart' -print -quit)"
if [[ -z "$PACKAGE_FILE" || ! -f "$PACKAGE_FILE" ]]; then
  echo "flusseract FFI binding source was not found in PUB_CACHE." >&2
  exit 1
fi

python3 - "$PACKAGE_FILE" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
source = path.read_text()
if "late final FlusseractBindings flusseract =" in source:
    raise SystemExit(0)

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
path.write_text(source)
print("Applied lazy native-library loading to flusseract for host-side tests.")
PY
