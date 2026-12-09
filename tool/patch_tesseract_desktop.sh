#!/usr/bin/env bash
set -euo pipefail

# OFFYNEXBD uses Flusseract for desktop OCR so Windows/macOS/Linux do not
# depend on system-installed Tesseract binaries or CLI processes. Keep the
# tesseract_ocr plugin registered only for Android/iOS, where its mobile
# engines are still used. The published desktop adapters require external
# native Tesseract installations; the macOS adapter also conflicts with the
# app's App Sandbox requirements.

PUB_CACHE_DIR="${PUB_CACHE:-}"
python3 - "$PUB_CACHE_DIR" <<'PY'
from pathlib import Path
import os
import re
import sys

cache_value = sys.argv[1].strip()
if cache_value:
    cache_candidates = [Path(cache_value)]
else:
    cache_candidates = [Path.home() / ".pub-cache"]
    local_app_data = os.environ.get("LOCALAPPDATA")
    if local_app_data:
        cache_candidates.append(Path(local_app_data) / "Pub" / "Cache")
cache = next((candidate for candidate in cache_candidates if candidate.exists()), cache_candidates[0])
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
    if count > 1 or (platform == "macos" and count != 1):
        raise SystemExit(
            f"Unexpected {platform} tesseract_ocr adapter count: {count}. "
            "Refusing an unsafe plugin-manifest patch."
        )

pubspec_path.write_text(pubspec)

# Flusseract's Windows target expects system Tesseract/Leptonica libraries.
# Resolve those from the vcpkg installation and keep its headers discoverable.
if os.name == "nt":
    vcpkg_root = os.environ.get("VCPKG_ROOT")
    if not vcpkg_root:
        raise SystemExit("VCPKG_ROOT is required before preparing Windows Flusseract.")
    flusseract_files = list(cache.glob("hosted/pub.dev/flusseract-0.1.3/src/CMakeLists.txt"))
    if len(flusseract_files) != 1:
        raise SystemExit(
            f"Expected one Flusseract CMakeLists.txt, found {len(flusseract_files)}."
        )
    cmake_path = flusseract_files[0]
    cmake = cmake_path.read_text()
    replacements = [
        (
            'set(LIB_SEARCH_PATHS "/usr/local/lib")',
            'set(LIB_SEARCH_PATHS "$ENV{VCPKG_ROOT}/installed/x64-windows/lib" "/usr/local/lib")',
        ),
        (
            'set(INCLUDE_PATHS "/usr/local/include")',
            'set(INCLUDE_PATHS "$ENV{VCPKG_ROOT}/installed/x64-windows/include" "/usr/local/include")',
        ),
        ("NAMES leptonica", "NAMES leptonica leptonica-1.87.0"),
        ("NAMES tesseract", "NAMES tesseract tesseract55"),
    ]
    for old, new in replacements:
        if old not in cmake:
            raise SystemExit(f"Unexpected Flusseract CMake layout; missing {old!r}.")
        cmake = cmake.replace(old, new, 1)
    cmake_path.write_text(cmake)

print("Prepared desktop OCR adapters; Android/iOS OCR adapters remain enabled.")
PY

# Rebuild generated plugin metadata using the patched cached package manifest.
flutter pub get
