#!/usr/bin/env bash
set -euo pipefail

# OFFYNEXBD uses Flusseract for desktop OCR so Windows/macOS/Linux do not
# depend on system-installed Tesseract binaries or CLI processes. Keep the
# tesseract_ocr plugin registered only for Android/iOS, where its mobile
# engines are still used. The published desktop adapters require external
# native Tesseract installations; the macOS adapter also conflicts with the
# app's App Sandbox requirements.

PUB_CACHE_DIR="${PUB_CACHE:-$HOME/.pub-cache}"
python3 - "$PUB_CACHE_DIR" <<'PY'
from pathlib import Path
import re
import sys

cache = Path(sys.argv[1])
candidates = list(cache.glob("hosted/pub.dev/tesseract_ocr-0.6.0/pubspec.yaml"))
if len(candidates) != 1:
    raise SystemExit(
        f"Expected exactly one cached tesseract_ocr-0.6.0 pubspec, found {len(candidates)}."
    )

pubspec_path = candidates[0]
pubspec = pubspec_path.read_text()
platforms = {
    "macos": "TesseractOcrPlugin",
    "linux": "TesseractOcrPlugin",
    "windows": "TesseractOcrPluginCApi",
}
for platform, plugin_class in platforms.items():
    pattern = re.compile(
        rf"(?m)^      {platform}:\n        pluginClass: {plugin_class}\n"
    )
    pubspec, count = pattern.subn("", pubspec, count=1)
    if count != 1:
        raise SystemExit(
            f"Expected one {platform} tesseract_ocr adapter entry; found {count}. "
            "Refusing an unsafe plugin-manifest patch."
        )

pubspec_path.write_text(pubspec)
print("Excluded desktop tesseract_ocr adapters; Android/iOS OCR adapters remain enabled.")
PY

# Rebuild generated plugin metadata using the patched cached package manifest.
flutter pub get
