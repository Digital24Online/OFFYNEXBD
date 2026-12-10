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

# Ensure the macOS source-build phase exposes the generated Leptonica headers
# before Xcode compiles the FFI bridge. Some CMake generators leave the
# universal include directory empty even though the arm64/x86_64 builds ran.
if sys.platform == "darwin":
    podspec_files = list(cache.glob("hosted/pub.dev/flusseract-0.1.3/macos/flusseract.podspec"))
    if len(podspec_files) != 1:
        raise SystemExit(f"Expected one Flusseract macOS podspec, found {len(podspec_files)}.")
    podspec_path = podspec_files[0]
    podspec = podspec_path.read_text()
    needle = "popd\n\nrm -f ${SRCROOT}/flusseract/include"
    diagnostics = """popd

# Repair the universal header directory from either architecture's install.
universal_include="${plugin_build_dir}/dist/${PLATFORM_NAME}/include"
if [ ! -f "${universal_include}/leptonica/allheaders.h" ]; then
  for arch in arm64 x86_64; do
    arch_include="${plugin_build_dir}/dist/${PLATFORM_NAME}-${arch}/include"
    if [ -f "${arch_include}/leptonica/allheaders.h" ]; then
      mkdir -p "${universal_include}"
      cp -R "${arch_include}/." "${universal_include}/"
      break
    fi
  done
fi
if [ ! -f "${universal_include}/leptonica/allheaders.h" ]; then
  echo "Leptonica allheaders.h was not installed by the Flusseract source build." >&2
  find "${plugin_build_dir}/dist" -name allheaders.h -print
  exit 1
fi

rm -f ${SRCROOT}/flusseract/include"""
    if needle not in podspec:
        raise SystemExit("Unexpected Flusseract macOS podspec script layout.")
    if "Leptonica allheaders.h was not installed" not in podspec:
        podspec = podspec.replace(needle, diagnostics, 1)
        podspec_path.write_text(podspec)

    # CMake 4.x removed compatibility with projects declaring a policy
    # baseline older than 3.5. Flusseract vendors zstd with that legacy
    # declaration; raise only the minimum policy baseline, not its API/ABI.
    # Flusseract 0.1.3 vendors zstd with its top-level CMakeLists.txt
    # directly under src/libzstd (not the upstream source-tree subpath).
    zstd_cmake_files = list(cache.glob(
        "hosted/pub.dev/flusseract-0.1.3/src/libzstd/CMakeLists.txt"
    ))
    if len(zstd_cmake_files) != 1:
        raise SystemExit(
            f"Expected one vendored zstd CMakeLists.txt, found {len(zstd_cmake_files)}."
        )
    zstd_cmake_path = zstd_cmake_files[0]
    zstd_cmake = zstd_cmake_path.read_text()
    minimum_match = re.search(
        r"cmake_minimum_required\s*\(\s*VERSION\s+([0-9]+(?:\.[0-9]+){1,2})",
        zstd_cmake,
        flags=re.IGNORECASE,
    )
    if minimum_match is None:
        # Some packaged zstd snapshots omit the minimum-version declaration.
        # CMake 4.x then applies its legacy-policy compatibility check to the
        # first project() call. Add an explicit baseline before that call.
        zstd_cmake = "cmake_minimum_required(VERSION 3.5)\\n" + zstd_cmake
        zstd_cmake_path.write_text(zstd_cmake)
    else:
        current_version = tuple(int(part) for part in minimum_match.group(1).split("."))
        if current_version < (3, 5):
            zstd_cmake = (
                zstd_cmake[:minimum_match.start(1)]
                + "3.5"
                + zstd_cmake[minimum_match.end(1):]
            )
            zstd_cmake_path.write_text(zstd_cmake)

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
