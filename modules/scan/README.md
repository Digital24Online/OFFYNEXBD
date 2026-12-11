# OFFYNEX Scan — implementation and completion specification

## Current implemented foundation
- Android uses Google ML Kit Document Scanner for automatic capture, edge detection/crop, perspective correction, rotation, filters/cleanup and multi-page PDF output (up to 50 pages per session).
- iOS offers Apple's VisionKit document camera for automatic document-boundary detection, perspective correction and multi-page capture, plus a separate Photos image-import option.
- Windows and macOS now expose both desktop webcam capture and physical USB/flatbed scanner discovery/capture. Webcam capture uses the desktop camera plugin; physical scanners use Windows WIA and macOS ImageCaptureCore. macOS camera and USB entitlements are enabled while App Sandbox remains enabled.
- Windows, macOS and iOS OCR use in-process Tesseract FFI rather than a shell command. Bengali and English trained-data files are copied into the app-owned documents container. The same FFI engine supplies page-level word-confidence averages from hOCR; confidence is left unavailable when the engine does not return valid word scores. Android retains its existing OCR engine to preserve minSdk 24 because the published FFI plugin declares minSdk 31; Android confidence is therefore unavailable rather than fabricated.
- Imported PDFs are preserved byte-for-byte as the archived source. Selectable text is retained, and the first 50 pages are rasterized independently for page-aligned Bengali/English OCR and separate editable page-image copies. Each available page image can be rotated and cropped independently; edited images are stored as derived copies and OCR is refreshed without rewriting the original PDF. Remaining page slots stay aligned when OCR or rasterization is unavailable.
- Saved PDF validation and staged/atomic storage, PDF Reader handoff, native PDF sharing and system print-dialog handoff (printing the original saved PDF bytes), and confirmed deletion exist.
- Bengali/English OCR, scan history, Writer handoff, whole-document OCR correction and page-by-page OCR correction are available. Page indexes remain aligned to the captured PDF page count even when OCR fails or a scanner page image is unavailable.
- OCR language can be selected as Bengali + English, Bengali only or English only. Scan records support editable names, up to 20 tags, and search across tags, title and OCR text.

## Remaining implementation
- Add automatic document-edge detection and perspective correction to desktop webcam capture; desktop webcam pages currently use camera capture followed by manual page crop/rotation. Physical scanner drivers and output quality vary by device.
- Verify scanner discovery, first-run permissions, cancellation, device disconnection and failure behavior on real Windows WIA and macOS ImageCaptureCore scanners, plus real desktop webcams.
- Confirm FFI OCR initialization and Bengali/English quality on physical Android, iOS, Windows and macOS devices. The fallback OCR path may return text without a confidence score.
- Benchmark Bengali/English OCR for clean, skewed, low-light, multi-column and small-print samples on physical devices; tune confidence display and image processing from measured samples.
- Ensure source images/PDFs are preserved until user confirms deletion; test interrupted writes, storage-full errors, large files and cleanup of derived page images. Scan PDF writes use staged files and atomic rename, and Writer-linked PDFs are retained when a scan record is deleted.

## Acceptance gates
- Camera/capture/crop/multipage/PDF lifecycle tests on physical Android and iOS devices.
- Webcam and WIA/ImageCaptureCore scanner acceptance on physical Windows and macOS hardware.
- OCR quality samples, confidence-score validity, correction persistence and linked Writer synchronization tests.
- Storage integrity, large-file, cancellation and low-storage tests.
- Analyze, full tests and signed Android build pass; Windows/macOS builds and platform parity are verified independently.

## Desktop capture and page-image preservation

Windows and macOS provide separate webcam and physical-scanner capture paths. Webcam pages can be captured one by one; physical scanners are discovered through the platform scanner bridge (Windows WIA / macOS ImageCaptureCore). Captured desktop pages can be cropped and rotated before PDF creation.

Imported PDFs are retained byte-for-byte. Their pages are independently rasterized into managed PNG copies for page-level crop/rotation and OCR refresh. Portable workspace backup includes those page-image copies and restores them into the managed Scan image folder. Removing a Scan record or replacing an edited page image only removes files inside that managed folder.

The in-process Flusseract engine uses bundled Bengali and English traineddata in the app-owned documents container for Windows and macOS. macOS App Sandbox stays enabled; no external Tesseract CLI process is launched. Before a local Windows/macOS/Linux desktop build, run `bash tool/patch_tesseract_desktop.sh`; it excludes the unused desktop `tesseract_ocr` adapters from Flutter plugin registration while preserving Android/iOS adapters. OCR confidence is calculated from real hOCR word scores where the engine exposes them; unsupported engines/pages report no score rather than a fabricated value.
