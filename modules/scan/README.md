# OFFYNEX Scan — implementation and completion specification

## Current implemented foundation
- Android uses Google ML Kit Document Scanner for automatic capture, edge detection/crop, perspective correction, rotation, filters/cleanup and multi-page PDF output (up to 50 pages per session).
- Saved PDF validation and staged/atomic storage, PDF Reader handoff, native PDF sharing and system print-dialog handoff (printing the original saved PDF bytes), and confirmed deletion exist.
- Bengali/English OCR, scan history, Writer handoff, whole-document OCR correction and page-by-page OCR correction are available for captured/imported image pages and imported PDFs; imported PDF OCR pages are persisted in the scan record and can be corrected individually. Page indexes remain aligned to the captured PDF page count even when OCR fails or a scanner page image is unavailable.
- Existing PDFs can be imported as scan records without rewriting their original pages; selectable text is preserved, and every page is independently rasterized for page-aligned Bengali/English OCR (including mixed PDFs with selectable-text and image-only pages). Page OCR is capped at the first 50 pages per import; remaining page slots stay aligned and blank. If no selectable text exists, page OCR supplies the Writer handoff text. Original PDF bytes are retained in the scan archive with a sanitized source filename. Windows OCR remains unsupported; the original PDF is still archived even when no OCR is available.
- OCR language can be selected as Bengali + English, Bengali only or English only. Scan records support editable names, up to 20 tags, and search across tags, title and OCR text.
- Android uses the native ML Kit Document Scanner. iOS offers Apple's VisionKit document camera for automatic document-boundary detection, perspective correction and multi-page capture, plus a separate Photos image-import option; both paths pass through the shared reorder/remove/crop/rotate and Bengali/English OCR-to-PDF pipeline. Other desktop platforms retain ordered image/PDF import without native camera scanning or the mobile cropper. Windows OCR is explicitly unsupported; verify Tesseract availability on each other desktop/mobile target before advertising parity.

## Remaining implementation
- Verify scanner availability, first-run component download, cancellation, permissions and failure behavior across supported Android devices.
- Add page-level OCR confidence scores and native macOS/Windows camera-document scanner parity. iOS VisionKit and Android ML Kit provide native document capture; macOS/Windows still use file import. Imported PDF page images are not yet exposed as independently editable source images; their original PDF remains preserved. The page-by-page text editor corrects OCR text only. Android's native scanner provides crop, perspective, rotation, filters and page management in its own UI. macOS OCR also needs a sandbox-compatible engine integration; App Sandbox must not be disabled merely to claim support.
- Ensure source images/PDFs are preserved until user confirms deletion; handle interrupted writes and storage-full errors. Scan PDF writes use a staged file and atomic rename, and Writer-linked PDFs are retained when a scan record is deleted.
- Benchmark Bengali/English OCR for clean, skewed, low-light, multi-column and small-print samples on physical devices.

## Acceptance gates
- Camera/capture/crop/multipage/PDF lifecycle tests on physical Android devices.
- OCR quality samples, correction persistence and linked Writer document synchronization tests.
- Storage integrity, large-file, cancellation and low-storage tests.
- Analyze, full tests and signed Android build pass; platform parity documented independently.
