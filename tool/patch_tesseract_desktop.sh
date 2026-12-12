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

    # The zstd archive is downloaded by ExternalProject after this script runs,
    # so patch its platform configure command to pass the CMake 4.x policy floor.
    zstd_darwin_script = cache / "hosted/pub.dev/flusseract-0.1.3/src/libzstd/cmake-darwin.sh"
    if not zstd_darwin_script.is_file():
        raise SystemExit(f"Flusseract zstd Darwin configure script not found: {zstd_darwin_script}")
    zstd_darwin = zstd_darwin_script.read_text()
    cmake_command = 'cmake -G"Unix Makefiles"'
    cmake_patched = 'cmake -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -G"Unix Makefiles"'
    if cmake_patched not in zstd_darwin:
        if zstd_darwin.count(cmake_command) != 1:
            raise SystemExit("Unexpected Flusseract zstd Darwin CMake command layout.")
        zstd_darwin_script.write_text(zstd_darwin.replace(cmake_command, cmake_patched, 1))

    flusseract_src = cache / "hosted/pub.dev/flusseract-0.1.3/src"

    # Leptonica is configured from a generated build-tree CMakeLists.txt,
    # so patch its configure script rather than only source CMakeLists files.
    leptonica_darwin_script = flusseract_src / "libleptonica" / "cmake-darwin.sh"
    if not leptonica_darwin_script.is_file():
        raise SystemExit(f"Flusseract Leptonica Darwin configure script not found: {leptonica_darwin_script}")
    leptonica_darwin = leptonica_darwin_script.read_text()
    policy_flag = "-DCMAKE_POLICY_VERSION_MINIMUM=3.5"
    if policy_flag not in leptonica_darwin:
        lines = leptonica_darwin.splitlines(keepends=True)
        cmake_lines = [
            i for i, line in enumerate(lines)
            if re.search(r"(?<![\w-])cmake\s", line)
            and not line.lstrip().startswith("#")
        ]
        if not cmake_lines:
            raise SystemExit("No active Leptonica Darwin CMake invocation found.")
        for i in cmake_lines:
            lines[i] = re.sub(
                r"(?<![\w-])cmake(?=\s)",
                "cmake " + policy_flag,
                lines[i],
                count=1,
            )
        leptonica_darwin_script.write_text("".join(lines))

    # CMake 4.x removed compatibility with projects declaring a policy
    # baseline older than 3.5. Flusseract vendors zstd with nested CMake
    # projects; patch every vendored CMakeLists that declares an older
    # baseline or omits one, including src/build/cmake/CMakeLists.txt.
    flusseract_src = cache / "hosted/pub.dev/flusseract-0.1.3/src"
    zstd_cmake_files = sorted(flusseract_src.rglob("CMakeLists.txt"))
    if not zstd_cmake_files:
        raise SystemExit(f"No Flusseract source CMakeLists.txt files found under {flusseract_src}.")
    patched_zstd_files = []
    for zstd_cmake_path in zstd_cmake_files:
        zstd_cmake = zstd_cmake_path.read_text()
        minimum_match = re.search(
            r"cmake_minimum_required\s*\(\s*VERSION\s+([0-9]+(?:\.[0-9]+){1,2})",
            zstd_cmake,
            flags=re.IGNORECASE,
        )
        if minimum_match is None:
            if re.search(r"\bproject\s*\(", zstd_cmake, flags=re.IGNORECASE):
                zstd_cmake = "cmake_minimum_required(VERSION 3.5)\n" + zstd_cmake
                zstd_cmake_path.write_text(zstd_cmake)
                patched_zstd_files.append(str(zstd_cmake_path))
        else:
            current_version = tuple(int(part) for part in minimum_match.group(1).split("."))
            if current_version < (3, 5):
                zstd_cmake = (
                    zstd_cmake[:minimum_match.start(1)]
                    + "3.5"
                    + zstd_cmake[minimum_match.end(1):]
                )
                zstd_cmake_path.write_text(zstd_cmake)
                patched_zstd_files.append(str(zstd_cmake_path))
    print(f"Checked {len(zstd_cmake_files)} vendored zstd CMake files; patched {len(patched_zstd_files)}.")

# Prevent CMake's default desktop build from compiling the plugin's unrelated
# Android/iOS/macOS cross-architecture ExternalProjects. The platform-specific
# aggregate targets remain explicitly buildable by the Apple podspec/toolchain.
build_functions_files = list(
    cache.glob("hosted/pub.dev/flusseract-0.1.3/src/cmake/BuildFunctions.cmake")
)
if len(build_functions_files) != 1:
    raise SystemExit(
        "Expected one Flusseract BuildFunctions.cmake, "
        f"found {len(build_functions_files)}."
    )
build_functions_path = build_functions_files[0]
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

# Apply the same safe caret-reveal guard used by the main Flutter/Android
# validation: desktop navigation can also detach Quill's RenderEditor before
# its deferred post-frame callback executes.
quill_candidates = list(
    cache.glob("hosted/pub.dev/flutter_quill-*/lib/src/editor/raw_editor/raw_editor_state.dart")
)
if len(quill_candidates) != 1:
    raise SystemExit(
        "Expected exactly one flutter_quill raw editor source, "
        f"found {len(quill_candidates)}."
    )
quill_path = quill_candidates[0]
quill_source = quill_path.read_text()
old_caret = """    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (widget.config.scrollable || _scrollController.hasClients) {
        _showCaretOnScreenScheduled = false;

        if (!mounted) {
          return;
        }

        final viewport = RenderAbstractViewport.of(renderEditor);
        final editorOffset = renderEditor.localToGlobal(
"""
new_caret = """    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (widget.config.scrollable || _scrollController.hasClients) {
        _showCaretOnScreenScheduled = false;
        if (!mounted) {
          return;
        }

        final editorContext = _editorKey.currentContext;
        final editorObject = editorContext?.findRenderObject();
        if (editorObject is! RenderEditor || !editorObject.attached) {
          return;
        }
        final editor = editorObject;
        final viewport = RenderAbstractViewport.maybeOf(editor);
        if (viewport == null) {
          return;
        }
        final editorOffset = editor.localToGlobal(
"""
if old_caret in quill_source:
    quill_source = quill_source.replace(old_caret, new_caret, 1)
    reveal_call = "final offset = renderEditor.getOffsetToRevealCursor("
    if quill_source.count(reveal_call) != 1:
        raise SystemExit("Unexpected flutter_quill caret-reveal call count.")
    quill_source = quill_source.replace(
        reveal_call, "final offset = editor.getOffsetToRevealCursor(", 1
    )
elif "final editorObject = editorContext?.findRenderObject();" not in quill_source:
    raise SystemExit(
        "Unexpected flutter_quill _showCaretOnScreen layout; refusing an unsafe patch."
    )
quill_path.write_text(quill_source)
print("Patched flutter_quill caret reveal against detached desktop render objects.")

# Flusseract's Windows target expects system Tesseract/Leptonica libraries.
# Resolve those from the vcpkg installation and keep its headers discoverable.
if os.name == "nt":
    # Flusseract's wrapper includes POSIX unistd.h, but this translation unit
    # does not use any symbols from it. MSVC has no unistd.h; keep the include
    # only on POSIX hosts instead of adding an unnecessary compatibility shim.
    flusseract_cpp = cache / "hosted/pub.dev/flusseract-0.1.3/src/flusseract.cpp"
    if not flusseract_cpp.is_file():
        raise SystemExit(f"Flusseract C++ source not found: {flusseract_cpp}")
    cpp_source = flusseract_cpp.read_text()
    posix_include = "#include <unistd.h>\n"
    guarded_include = "#ifndef _WIN32\n#include <unistd.h>\n#endif"
    if guarded_include not in cpp_source:
        if cpp_source.count(posix_include) != 1:
            raise SystemExit("Unexpected Flusseract unistd.h include; refusing an unsafe Windows patch.")
        cpp_source = cpp_source.replace(posix_include, guarded_include + "\n", 1)

    # The plugin captures native Tesseract output with POSIX descriptor calls.
    # Map those calls to the Microsoft CRT equivalents; unlike merely hiding
    # unistd.h, this preserves the capture behavior on Windows.
    windows_compat = """#ifdef _WIN32
#include <BaseTsd.h>
#include <fcntl.h>
#include <io.h>
#ifndef _SSIZE_T_DEFINED
typedef SSIZE_T ssize_t;
#define _SSIZE_T_DEFINED
#endif
static int offynex_pipe(int descriptors[2]) {
  return _pipe(descriptors, 4096, _O_BINARY);
}
#define dup _dup
#define dup2 _dup2
#define close _close
#define read _read
#define pipe offynex_pipe
#endif
"""
    if "static int offynex_pipe(int descriptors[2])" not in cpp_source:
        include_anchor = guarded_include + "\n"
        if cpp_source.count(include_anchor) != 1:
            raise SystemExit("Unexpected Flusseract Windows include layout.")
        cpp_source = cpp_source.replace(include_anchor, include_anchor + windows_compat, 1)
        flusseract_cpp.write_text(cpp_source)
    print("Excluded unused POSIX unistd.h from the Windows Flusseract build.")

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
    # The plugin checks PLATFORM_NAME before checking the host OS. CI images may
    # expose that variable globally; Windows must use its vcpkg host-library path,
    # never the Apple cross-architecture aggregate target.
    apple_branch = "elseif(DEFINED ENV{PLATFORM_NAME})"
    windows_safe_branch = 'elseif(DEFINED ENV{PLATFORM_NAME} AND NOT WIN32)'
    if windows_safe_branch not in cmake:
        if cmake.count(apple_branch) != 1:
            raise SystemExit("Unexpected Flusseract platform-selection CMake layout.")
        cmake = cmake.replace(apple_branch, windows_safe_branch, 1)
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
