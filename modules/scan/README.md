# OFFYNEX Scan — implementation and completion specification

## Current implemented foundation
- Android uses Google ML Kit Document Scanner for automatic capture, edge detection/crop, perspective correction, rotation, filters/cleanup and multi-page PDF output (up to 50 pages per session).
- Saved PDF validation and staged/atomic storage, PDF Reader handoff, sharing and confirmed deletion exist.
- Bengali/English OCR, scan history, Writer handoff and OCR correction synchronization foundations exist.
- Existing PDFs can be imported as scan records without rewriting their original pages; selectable text is extracted first and image-only pages use Bengali/English OCR. Original PDF bytes are retained in the scan archive with a sanitized source filename.\n- OCR language can be selected as Bengali + English, Bengali only or English only. Scan records support editable names, up to 20 tags, and search across tags, title and OCR text.
- Non-Android currently uses image-picker/OCR fallback; native scanner parity is not implemented.

## Remaining implementation
- Verify scanner availability, first-run component download, cancellation, permissions and failure behavior across supported Android devices.
- Add/complete manual crop, rotate, reorder/delete page, brightness/contrast, shadow/glare removal and filter presets where native SDK does not provide required controls.
- Improve OCR review with page-by-page confidence, text correction, language selection and reliable Writer synchronization.
- Add page-level OCR confidence/review and a dedicated cross-platform page editor. Android's native scanner already provides its own crop, perspective, rotation, filter and page-management UI; equivalent custom controls are not yet available on other platforms.
- Ensure source images/PDFs are preserved until user confirms deletion; handle interrupted writes and storage-full errors. Scan PDF writes use a staged file and atomic rename, and Writer-linked PDFs are retained when a scan record is deleted.
- Evaluate native iOS/desktop capture separately; do not label Android-only ML Kit support as cross-platform.
- Benchmark Bengali/English OCR for clean, skewed, low-light, multi-column and small-print samples on physical devices.

## Acceptance gates
- Camera/capture/crop/multipage/PDF lifecycle tests on physical Android devices.
- OCR quality samples, correction persistence and linked Writer document synchronization tests.
- Storage integrity, large-file, cancellation and low-storage tests.
- Analyze, full tests and signed Android build pass; platform parity documented independently.
