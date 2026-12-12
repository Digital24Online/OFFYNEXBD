# OFFYNEX PDF — implementation and completion specification

## Implemented PDF workflow
- Validate imported PDF signatures and size limits before parsing.
- Open the original PDF in a print/share preview; the source bytes remain unchanged.
- Compare two PDFs in synchronized side-by-side or overlay mode with word-level difference navigation.
- Read, create, rename, retarget and delete hierarchical PDF bookmarks/outlines.
- Edit standard document metadata (title, author, subject, keywords, creator and producer) from the editor.
- Open the full PDF editing workspace from the Reader.
- Open encrypted PDFs from the Reader using a password prompt; edit and save encrypted revisions through the password-aware editor controller.
- Edit page content and annotations; select, move, resize and rotate editable objects.
- Page thumbnails and page navigation; duplicate, insert, delete, reorder, rotate and crop pages.
- Insert/merge another PDF, export selected page ranges and split a document into separate PDFs.
- Search and select PDF text; add highlights, underlines, strike-through, freehand ink, shapes, free text, notes, stamps, hyperlinks and images.
- Crop/reposition placed images; undo and redo edits.
- Fill and administer supported interactive form fields; add and manage signatures.
- Create self-signed PDF identities and store private signing material and password-field secrets in the platform Keychain/Keystore; apply PAdES B-B digital signatures through the editor.
- Import unencrypted RSA PEM/DER private keys with PEM/DER X.509 certificate files (including a PEM certificate chain) for certificate-backed PAdES B-B signatures; imported key bytes are held in memory only.
- Apply actual content redaction through the editor engine rather than drawing a black rectangle over text.
- Save edited documents, page exports and split outputs as separate user-selected copies. Opening or editing never silently overwrites the imported source.
- Validate imported PDF, image and font bytes before passing them to the editor. The font picker includes bundled Noto Sans Bengali, Noto Serif Bengali and Noto Sans, plus external TTF/OTF fonts.
- Convert password-protected and unencrypted PDF text, recognized tables and embedded images into Writer Delta/DOCX; prefer Bangla-aware extraction for Bijoy/ANSI-encoded unencrypted PDFs.
- Convert image files to editable Writer documents; preserve the original PDF when conversion is used.
- Print and share through the existing native PDF preview.
- Detect scanned pages individually in mixed text/image PDFs; Bengali/English OCR uses the configured mobile engine or desktop Flusseract, and page text/confidence is appended to Writer and DOCX without discarding original PDF text, tables or image embeds.
- Show per-page OCR confidence and live progress; allow cancellation during page or embedded-image OCR.
- Let users select OCR page ranges (for example, 1-3,5); reject malformed, reversed, out-of-range and over-limit selections.
- Review and manually correct OCR text before DOCX export; corrections update the Writer Delta and rebuild the DOCX OCR appendix from the untouched original conversion, preserving original tables and embedded images.

## Remaining implementation
- Improve preservation of complex multi-column reading order, mixed text/image layouts, and tables across DOCX and Writer Delta.
- Batch merge of multiple validated PDFs, independent batch compression (lossless, screen, eBook and print presets), and multi-file batch splitting by a shared one-based page-range expression are available. Each output is independently validated, source files are never modified, and page counts are preserved. PDF/A-2b structural preflight reports errors/warnings, but is not formal certification; expand PDF/A profile coverage.
- Add rendered before/after page-quality preview; current lossless, screen, eBook and print presets show original/compressed file sizes and savings before saving a separate compressed copy.
- Extend encrypted PDF-to-Writer OCR and add an explicit encrypted export/password-change workflow.
- Add PKCS#12 and encrypted-private-key import, plus configurable trusted-root/revocation policy for signature verification.
- Add fixtures and acceptance coverage for malformed, encrypted, mixed-content, multi-column, large and Bangla/English PDFs.
- Verify real-device editing, file-picker save behavior, printer output and source-file immutability on Android, iOS, Windows and macOS.

## Source and acceptance areas
- `pdf_reader_screen.dart`, `pdf_editor_screen.dart`, `pdf_to_document_screen.dart`, `pdf_to_document_service.dart`
- `writer_pdf_export_service.dart`, `scan_document_service.dart`, and PDF/Writer import-export tests.

## Validation gates
Run Analyze, the PDF and full test suites, signing-key verification, CI, Android Release Build, APK signature verification and APK package verification only after the remaining non-validation implementation work is complete.
