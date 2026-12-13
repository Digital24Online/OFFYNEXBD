# OFFYNEX Scan — implementation and completion specification

## Current implemented foundation
- Android uses Google ML Kit Document Scanner for automatic capture, edge detection/crop, perspective correction, rotation, filters/cleanup and multi-page PDF output (up to 50 pages per session). Captured page images are also copied into the managed Scan image folder so each page remains independently editable after the capture session.
- iOS offers Apple's VisionKit document camera for automatic document-boundary detection, perspective correction and multi-page capture, plus a separate Photos image-import option.
- Windows and macOS now expose both desktop webcam capture and physical USB/flatbed scanner discovery/capture. Webcam capture uses the desktop camera plugin; physical scanners use Windows WIA and macOS ImageCaptureCore. macOS camera and USB entitlements are enabled while App Sandbox remains enabled.
- Windows, macOS and iOS OCR use in-process Tesseract FFI rather than a shell command. Bengali and English trained-data files are copied into the app-owned documents container. The same FFI engine supplies page-level word-confidence averages from hOCR; confidence is left unavailable when the engine does not return valid word scores. Android retains its existing OCR engine to preserve minSdk 24 because the published FFI plugin declares minSdk 31; Android confidence is therefore unavailable rather than fabricated.
- Imported PDFs are preserved byte-for-byte as the archived source. Selectable text is retained, and the first 50 pages are rasterized independently for page-aligned Bengali/English OCR and separate editable page-image copies. Image-based capture paths (Android native scans, iOS VisionKit/Photos, desktop webcam/physical scanner and imported images) also preserve available pages as separate managed PNG copies. Each available page image can be rotated, cropped and enhanced independently; edited images are stored as derived copies and OCR is refreshed. When every page image is available, the active PDF is regenerated from the edited page order while the first source PDF remains byte-for-byte preserved and separately accessible. Missing page-image slots remain aligned when capture or rasterization is unavailable.
- Saved PDF validation and staged/atomic storage, PDF Reader handoff, native PDF sharing and system print-dialog handoff (printing the current saved PDF bytes), and confirmed deletion exist.
- Bengali/English OCR, scan history, Writer handoff, whole-document OCR correction and page-by-page OCR correction are available. Page indexes remain aligned to the captured PDF page count even when OCR fails or a scanner page image is unavailable.
- The page editor provides optional small specular-highlight reduction when nearby darker pixels allow a conservative local estimate; large or fully clipped glare regions cannot be reconstructed.
- OCR language can be selected as Bengali + English, Bengali only or English only. Scan records support editable names, up to 20 tags, and search across tags, title and OCR text.

## Desktop webcam implementation and remaining acceptance
- Desktop webcam capture now attempts conservative document-edge detection and four-corner perspective rectification before the shared page editor. Low-contrast, incomplete or ambiguous frames are preserved unchanged and continue through the existing manual crop/rotation path.
- Desktop webcam capture now offers both a manual shutter and optional continuous BGRA frame-stability auto-capture. Auto mode waits for 24 consecutive low-motion frames sustained for at least 900 ms before taking a still; the still then enters the existing edge-detection/perspective-correction path and falls back to manual crop when no reliable page boundary is found. Camera backends without BGRA image-stream support retain the manual shutter. Verify this behavior on real Windows/macOS webcams.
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

Windows and macOS provide separate webcam and physical-scanner capture paths. Webcam pages can be captured one by one and are automatically checked for a document quadrilateral before perspective rectification; uncertain frames remain unchanged for manual crop/rotation. Physical scanners are discovered through the platform scanner bridge (Windows WIA / macOS ImageCaptureCore).

Imported PDFs are retained byte-for-byte. Their pages are independently rasterized into managed PNG copies for page-level crop/rotation and OCR refresh. Portable workspace backup includes those page-image copies and restores them into the managed Scan image folder. Removing a Scan record or replacing an edited page image only removes files inside that managed folder.

The in-process Flusseract engine uses bundled Bengali and English traineddata in the app-owned documents container for Windows and macOS. macOS App Sandbox stays enabled; no external Tesseract CLI process is launched. Before a local Windows/macOS/Linux desktop build, run `bash tool/patch_tesseract_desktop.sh`; it excludes the unused desktop `tesseract_ocr` adapters from Flutter plugin registration while preserving Android/iOS adapters. OCR confidence is calculated from real hOCR word scores where the engine exposes them; unsupported engines/pages report no score rather than a fabricated value.


## Integrated Scan integrity hardening — 2026-12-12

- Imported PDFs are structurally validated and their real page count is read before the page-image/OCR pipeline. The pipeline is capped at the supported 50-page limit before allocating per-page image slots or rasterizing pages; the conversion page count is cross-checked against the source count.
- Android OCR iterates only over available page images up to the PDF's actual page count. Returned page text and confidence arrays are normalized to exactly the PDF page count, and combined text is built from the normalized list. Native scanner page images are preserved as separate managed PNG copies for subsequent per-page editing.
- Desktop physical-scanner output is checked for non-zero dimensions, maximum dimensions/pixel count and the 30 MB encoded-page limit before it enters the shared Scan flow.
- Failed page-image edits remove newly generated replacement images when the Scan record was not committed. Once committed, new images are retained and superseded originals are deleted only after linked Writer synchronization succeeds.
- Managed Scan PDF cleanup now has a path-containment guard: only canonical PDF files within OFFYNEXBD's managed Scans directory are eligible for deletion; external paths and symlink escapes are retained.

## Remaining device acceptance

Desktop webcam edge detection, perspective rectification, manual fallback and optional frame-stability auto-capture are implemented. Real Windows WIA and macOS ImageCaptureCore device discovery, disconnect/cancel handling, permissions, auto-capture behavior across webcam models, physical image quality, and Bengali/English OCR accuracy still require hardware acceptance. These cannot be truthfully marked complete by source inspection alone.

- Camera/image Scan and imported-PDF Scan now sequence linked Writer persistence before committing the Scan record. If the Scan metadata commit fails, the previous Writer records are restored where possible and newly created managed PDF/page-image files are cleaned safely.
- Page-image edit rollback removes only uncommitted replacement images; once the Scan record references the new image paths, those files are retained even if a later linked Writer update reports an error.

- Whole-text OCR review, page-by-page OCR correction and page-image editing synchronize linked Writer content before committing Scan metadata. Failed Scan commits attempt to restore the previous Writer record set; newly generated page images are removed only when they were never committed.
- Scan correction dialogs validate stored page counts against the 1–50 page limit and normalize confidence values, preventing corrupt workspace metadata from allocating unbounded page-editor state or showing invalid confidence.

- Desktop webcam and imported PDF page-image editing now expose per-page brightness, contrast and monochrome document enhancement alongside crop and rotation. Values are range-checked and applied before the edited PNG is archived and OCR is refreshed. Android/iOS native capture retains platform document-scanner filters/crop behavior.
- Manual broad-shadow flattening is available using a blurred paper-background estimate, and isolated small glare spots can be reduced when nearby detail is available. Large/fully clipped glare reconstruction and robust uneven-light correction remain limitations. Desktop webcam edge detection and perspective correction have a conservative automatic path with manual-crop fallback.

- The manual shadow correction keeps the original page dimensions and is applied only to the derived edited image; the archived source PDF remains byte-for-byte unchanged.

- The shared crop/adjustment stage is now used after native cropper selection on Android/iOS as well as desktop webcam/imported-image paths. Brightness, contrast, monochrome and shadow flattening therefore use one validated transform across the supported platforms.

- Desktop webcam and physical-scanner page paths are added to the temporary cleanup list immediately after capture/file creation, before size checks or further I/O, so partial multi-page sessions clean up correctly when a later page fails.


- Desktop webcam frames are downsampled for bounded edge analysis, checked for a plausible convex page quadrilateral, and rectified with a perspective homography. The full-resolution source capture remains in the temporary cleanup set; a corrected derivative is used only when detection succeeds. Frames without a reliable boundary are not destructively cropped and remain available to the manual crop editor.


- Android native document-scanner output now archives each available page image as an independent managed PNG copy, aligned to the actual PDF page count. OCR remains best-effort and the original scanner-generated PDF is saved first; a failed/oversized image derivative does not discard the PDF or block OCR.


- Non-PDF image capture now archives available source pages as separate managed PNG derivatives for later page-by-page crop, rotation, brightness/contrast and enhancement. This covers Android ML Kit output as well as iOS VisionKit, desktop webcam/physical scanner and gallery/file imports; missing or oversized derivatives do not discard the original saved PDF or OCR result.
## Scan persistence and page-edit follow-up — 2026-12-13

- Camera, native scanner, webcam, physical scanner and image-import Scan records now persist the page-image path list alongside page text/confidence metadata. This keeps the managed editable page derivatives reachable by the page editor and portable backup after the Scan record is saved.
- The per-page editor now treats a glare-reduction-only change as a real edit, so selecting only the small-glare option still creates and saves the corrected derivative and refreshes OCR.
- Portable archive restore asks for confirmation before extracting any asset files, avoiding orphaned restored images/PDFs when the user cancels the restore confirmation. The preference restore itself remains rollback-protected.
- These are source-level corrections; they have not been executed or hardware-verified. Desktop webcam frame-stability auto-capture is implemented in source; real webcam and physical-device acceptance remain outstanding.
- Portable backup ZIP input is preflighted from central-directory metadata before decompression, with entry-count, per-entry and total expanded-size limits; partially written restore assets are included in rollback cleanup.
- Portable restore rejects raw/unmanaged Scan PDF and page-image paths from archive manifests, and Scan library deletion uses a managed-directory guard so malformed metadata cannot delete arbitrary device files.
- Scan PDF open, print, share and delete operations resolve the canonical file path and reject files outside the managed Scans folder (including symlink escapes); malformed record paths cannot read or remove unrelated local files.
- Scan deletion now checks all remaining Scan records and linked Writer records before removing shared PDF/page-image assets, preserving files reused by another restored or duplicated record.

## Desktop webcam auto-capture follow-up — 2026-12-13

- The webcam preview can start a BGRA frame stream and arm a bounded stability analyzer. It triggers a still capture only after 24 consecutive low-motion frames sustained for at least 900 ms; users can stop auto mode, cancel, or use the manual shutter at any time.
- Unsupported image-stream formats or stream-start failures leave the manual shutter available. Captured stills continue through perspective correction and the manual-crop fallback.
- Frame analysis samples a fixed 12×9 grid with row-stride handling, keeping per-frame work bounded. Source regression tests cover stable frames, movement reset, padded row stride, truncated frames and reset behavior.
- This is source-level implementation. Real Windows/macOS webcam stream behavior and auto-capture quality still need physical-device acceptance.
- Desktop webcam capture now lets users choose among connected cameras instead of silently selecting the first device.
- Scan page-image cleanup now checks remaining Scan records and all Writer document content before deleting replaced or removed page copies; when Writer storage cannot be inspected, cleanup is skipped to preserve referenced files.
- Portable Scan backup now checks asset sizes before reading local files, validates PDF/image signatures on export and restore, normalizes local file URIs, and applies case-insensitive managed-path containment on Windows. Added regression-test source for corrupt PDF/page-image assets.
- Scan page-image editing now resolves each stored image to its canonical file inside the managed PageImages directory before reading it; missing, external or symlink-escaped paths are treated as unavailable pages.
- High-resolution Scan page crop/rotation/enhancement and webcam perspective correction now run in background isolates so image processing does not monopolize the Flutter UI thread.
- The iOS VisionKit bridge now releases its retained scanner coordinator after success, cancellation or failure, avoiding a stale coordinator being held for the rest of the app session.
- Shared Scan PDF/page-image reference detection now follows Windows case-insensitive filesystem semantics, preventing cleanup from removing a file still referenced with different path casing.
- Portable archive capacity is now 100 MB (with the existing 100 MB expanded-data bound and 25 MB manifest bound), allowing larger scanned PDFs to be backed up without changing the original source files.
- Backup-file import now applies the 25 MB JSON limit only to JSON backups and the 100 MB portable-archive limit to .offynex/.zip files, matching the export and archive decoder limits.
- Portable backup import now checks the selected file's reported length before reading its bytes and verifies the actual read length, preventing oversized or changing files from causing unnecessary memory allocation.
- Portable backup export and restore now enforce the same per-asset limits (50 MB per PDF, 30 MB per image) as the Scan import/editor pipeline, preventing creation of archives that the importer would later reject.
- Portable archive export preserves empty optional Scan path fields instead of treating them as filesystem paths; a regression test covers round-trip preservation of empty and null page-image slots.
- Scan PDF sharing now validates the saved PDF before handoff and sanitizes the suggested filename, matching the existing guarded open/print path.
- Portable backup export/restore now requires Scan PDFs to reside directly in Scans and page images directly in Scans/PageImages; both sides reject symlinked PageImages directories that resolve outside the managed Scan folder.
- Managed Scan file resolvers and cleanup now require direct child files with the expected extension (PDF in Scans, PNG in PageImages), not merely any nested file beneath those folders.
- Portable backup asset deduplication is scoped by canonical path and asset role; when Writer embeds a Scan page image, both records restore to the same managed PageImages copy without duplicate files.
- Writer handoff now validates both the canonical managed Scan PDF path and the actual PDF bytes before creating or updating the linked Writer record.
- ZIP import now checks manifest and per-asset uncompressed sizes from archive metadata before decompressing their contents (25 MB manifest, 50 MB PDF, 30 MB image, 100 MB total expanded), reducing memory exposure to oversized entries.
- When all page-image copies are available, crop/rotate/enhancement edits regenerate the active multi-page PDF from the edited page order. The first source PDF is retained as `sourceScanPdfPath` and remains accessible from the Scan card; intermediate edited PDFs are removed only when no Scan/Writer record references them. If any page image is unavailable, the edit remains page-image-only and the original PDF is not replaced.
- Portable backup/restore now includes both the current edited Scan PDF and the retained original source PDF; regression-test source covers byte-preserving round-trip of both paths.
- PDF regeneration preflights every page-image file and the aggregate image payload before reading all pages into memory; the combined page-image input is capped at the Scan PDF size limit.
- New PDFs generated from gallery/scanner images or edited page copies now select portrait/landscape A4 orientation per page based on the image dimensions instead of forcing every page to portrait.
- Portable restore validates the asset role as well as the token prefix: Scan PDF fields can only resolve `scan-pdfs` entries, and page-image slots can only resolve `scan-page-images` entries.
- The Scan card provides both View Original PDF and Restore Original PDF actions. Restoring switches the active Scan/linked Writer reference back to the preserved source and only removes the previous edited PDF after remaining references are checked.
- Restoring the original PDF requires explicit in-app confirmation and synchronizes the active PDF path back to the linked Writer document; the edited PDF is removed only after reference checks.
