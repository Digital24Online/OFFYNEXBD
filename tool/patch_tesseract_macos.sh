#!/usr/bin/env bash
set -euo pipefail

# OFFYNEXBD uses Flusseract for macOS OCR because it is in-process and
# compatible with the App Sandbox. The tesseract_ocr 0.6 macOS adapter is
# intentionally not registered for this app; its podspec is not shipped in
# the published archive and its bundled native route requires disabling the
# App Sandbox. Android/iOS plugin registration remains untouched.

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
pattern = re.compile(
    r"(?m)^      macos:\n        pluginClass: TesseractOcrPlugin\n"
)
if pattern.search(pubspec):
    pubspec = pattern.sub("", pubspec, count=1)
    pubspec_path.write_text(pubspec)
elif re.search(r"(?m)^      macos:", pubspec):
    raise SystemExit(
        "Unexpected tesseract_ocr macOS plugin manifest layout; refusing an unsafe patch."
    )

print("Excluded unused tesseract_ocr macOS adapter; App Sandbox OCR remains Flusseract.")
PY

# Rebuild generated plugin metadata using the patched cached package manifest.
flutter pub get
