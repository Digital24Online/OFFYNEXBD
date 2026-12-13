# OFFYNEX Scan

OFFYNEXBD's document scanning, local scan-history and Bengali/English OCR workflow.

## Android native document capture

Android uses Google's ML Kit Document Scanner through
`google_mlkit_document_scanner` 0.4.1. Full scanner mode provides:

- Automatic document detection and capture
- Automatic edge detection, crop and perspective correction
- Rotation and scanner cleanup/filter controls
- Multi-page capture (up to 50 pages per session)
- PDF and JPEG page output
- Optional gallery import in the native scanner plus a separate image-import fallback button
- PDF saved under the app's private `OFFYNEXBD/Scans` documents directory
- Bengali + English OCR on captured page images
- Recognized text saved as a Writer document when OCR returns text
- OCR text can be reviewed/corrected in Scan history; reviewed text is synchronized to its linked Writer document
- Page images are retained locally to support page add, reorder, rotate, crop, replace and delete, with PDF regeneration after edits. Page cleanup includes brightness/contrast, black-and-white, shadow flattening and conservative small-glare reduction.
- Per-page OCR text is retained in capture order, including empty entries for pages whose OCR failed
- In-app PDF preview, system print dialog, PDF sharing and local Scan-history entries
- Selectable Bengali + English, Bengali-only or English-only OCR
- Import any existing PDF into Scan history with selectable-text extraction and best-effort Bengali/English OCR. All pages are locally rasterized at 120 DPI into bounded editable page images, with original page dimensions retained. The original PDF bytes remain unchanged until the user explicitly saves page edits; a confirmation warns that saving image-based edits can flatten selectable text/vector details.

The native scanner UI and image-processing resources are provided by Google
Play services. First use may require an internet connection to download scanner
components. This ML Kit flow does not require the app to request camera
permission directly.

## Other platforms

- iOS uses Apple's VisionKit document camera for native multi-page capture,
  automatic document detection/cropping and PDF output. iOS enforces the same
  50-page, 30 MB-per-page-image, 50 MB combined retained JPEG and 50 MB PDF
  bounds before returning scan data to Flutter.
- Windows and macOS support webcam capture through the desktop camera plugin,
  with manual capture and stability-based auto-capture. A conservative document
  edge detector attempts perspective correction; if it cannot confidently find
  the page, the original photo remains available. Webcam and imported pages can
  be cropped, rotated, brightened/darkened, contrast-adjusted, converted to
  black-and-white, and processed for paper shadows and small glare spots.
- Windows WIA and macOS ImageCaptureCore physical USB/flatbed scanner discovery
  and page capture are available through the desktop scanner plugin. Multiple
  pages can be captured in one session; gallery multi-image import is also
  supported on desktop.
- OCR uses the bundled Bengali and English Tesseract language data. Android and
  iOS use the Tesseract Flutter plugin. Windows and macOS use a locally installed
  Tesseract CLI; macOS checks common Homebrew/system locations and PATH, while
  Windows checks PATH. The executable itself is not bundled. The macOS app stays
  sandboxed, so process-launch and file-access behavior still needs real-device
  acceptance; a clear setup/runtime error is shown if local OCR cannot run.
- Android ML Kit and iOS VisionKit provide native document edge detection and
  perspective correction. Desktop webcam capture uses a conservative local
  document-boundary detector and stability-based auto-capture; physical scanner
  output depends on OS drivers, scanner support and permissions.

## Local history, files and backup

- Scan records are stored in the Scan workspace's versioned local preferences.
- Records can be searched, exported/imported as JSON, previewed, printed, shared, and deleted. JSON interchange carries history metadata only; local PDF/page-image paths are omitted from exports and any device-local paths supplied by an imported JSON are discarded.
- Use the Cloud workspace's portable .offynex backup to transfer Scan PDFs, editable page images, Scan history and Writer references. The current portable archive limit is 25 MB; larger archives fail explicitly rather than silently omitting scan assets.
- Captured PDFs and retained page images are included by the portable workspace backup service. Imported PDF page-size metadata is retained with the Scan record and backup.
- OCR-created Writer documents can reference the same saved scan PDF. Removing
  a Scan history entry must not delete a PDF that remains referenced by Writer.
- Cloud synchronization of scan PDFs/history is not implemented; do not present
  local backup/export as cloud sync.

## Limits and dependencies

- Native scanner PDF output is limited to 50 MB; the iOS native bridge enforces
  its output bounds before transferring image/PDF bytes to Flutter.
- Each OCR page image is limited to 30 MB and retained native page images are
  limited to 50 MB combined. Image editing and webcam correction are capped at 20 megapixels. Native PDF/JPEG signatures are checked before
  retaining files. File sizes are checked before reading selected images, page
  files, PDFs and backup assets into memory.
- Portable Scan page backups accept only JPG/JPEG/PNG/BMP page images supported
  by the in-app page editor; unsupported page formats are rejected.
- Native capture is limited to 50 pages per session.
- Scanner capabilities depend on Google Play services and device support.
- The first native scanner launch may need internet access for Google Play
  services to fetch its scanner component.

## Implementation status

Android ML Kit, iOS VisionKit, Windows/macOS webcam and physical-scanner capture,
cross-platform multi-image imports, local PDF persistence, selectable Bengali/
English OCR where supported, per-page OCR
retention, OCR review/correction, Writer handoff, Scan-history
search/export/import/share/delete, page add/reorder/rotate/crop/replace/delete, local brightness/contrast and
shadow/glare cleanup, existing-PDF import with full-page rasterization and
page-size preservation, and portable backup integration are
implemented in source. Edited pages are re-encoded as bounded JPEG files to keep
storage and OCR input sizes controlled. Windows OCR requires an
installed Tesseract CLI on Windows and macOS. Online Scan cloud synchronization remains unimplemented.
Manual physical-device validation is separate from source implementation.
