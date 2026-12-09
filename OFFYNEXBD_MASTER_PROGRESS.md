# OFFYNEXBD MASTER PROJECT

## Brand
- Name: OFFYNEXBD
- Tagline: The Future of Office Productivity

## Platforms
- Android
- iPhone
- Windows
- macOS

## Main Modules
1. OFFYNEX Writer
2. OFFYNEX Sheets
3. OFFYNEX Slides
4. OFFYNEX PDF
5. OFFYNEX Fonts
6. OFFYNEX AI
7. OFFYNEX Cloud
8. OFFYNEX Forms
9. OFFYNEX Scan
10. OFFYNEX Database

## Project Requirements
- Desktop-class office features
- Bengali and international font support
- DOCX, XLSX, PPTX, ODT, ODS, ODP and PDF
- Offline-first with online synchronization
- Security, backup and accessibility
- Prefer free/open-source technology where practical

## User Working Rules
- User works from Android phone and does not code.
- Do not ask the user to upload documents or images.
- Give one simple instruction at a time in easy Bangla.
- Avoid repeating completed work.
- Preserve existing features, data, and compatibility.
- Do not ask the user to install APK unless explicitly requested.
- Keep OFFYNEXBD separate from Digital 24 Online and INAB BD.

## Repository
- GitHub: https://github.com/Digital24Online/OFFYNEXBD
- Branch: main
- Repository is separate and active.
- Automatic Android build triggers on relevant source changes.

## Repository Structure — corrected implementation status
- [x] Separate Flutter repository and Android build workflow exist.
- [x] Platform project folders exist for Android, iPhone, Windows and macOS.
- [x] Home Screen displays the ten planned module names.
- [x] Initial Writer, Sheets and PDF-to-Document source implementations exist.
- [x] Partial offline functionality exists across Slides, Fonts, AI Assistant, Cloud backup, Forms, Scan and Database; these are not yet complete office-grade or production modules.
- [ ] Production backend, cloud authentication/synchronization, shared online Forms, live AI services, and complete database/security architecture remain unimplemented.
- Note: module names, README files, planned folders or UI tiles do not count as completed functional modules. See the 2026-11-18 integrated repository audit below.

## Verified Development Checkpoint — 2026-11-16

### Android Build
- Latest workflow run: #35
- Run ID: 43929157157
- Commit: c3fe68efa052b8b985cde623dc62e768656754e9
- Result: SUCCESS
- Verified all job steps succeeded: Analyze Project, Run Tests, Build Android APK, signing-file cleanup, source save, and APK upload.
- APK artifact: OFFYNEXBD-Android-APK (28,573,909 bytes; available until 2026-11-23).
- Run URL: https://github.com/Digital24Online/OFFYNEXBD/actions/runs/43929157157
- Do not ask the user to install the APK; development continues.

### OFFYNEX Writer
- [x] Writer editor and local autosave foundation.
- [x] Formatting foundation.
- [x] Table embed and editing foundation.
- [x] Serial 14.6 — Image Support: Insert Image, image file selection and validation, local image persistence, Quill image embed rendering and preview.
- [x] Serial 15 — Layout Tab: A4/A5/Letter/Legal, Portrait/Landscape, margin presets, custom margins, reset, responsive page display and per-document layout autosave.
- [x] Serial 16 — References, Review and View: citation source manager with individual source deletion; bibliography sorted by author/year/title; footnotes/endnotes and captions; table of contents; review comments with improved text-location recovery; Find/Replace; revision history restore/delete/clear; zoom, ruler, page border, status bar and focus mode controls. Android build #35, Analyze and Tests all passed.

### OFFYNEX Sheets
- [x] Initial offline-first Sheets screen added at lib/lib/modules/sheets/sheets_screen.dart.
- [x] Sheets connected to the app home.
- [x] Formula parser fix for repeated cell references committed.
- [ ] Continue feature audit and enhancement; verify cell editing, formula recalculation, persistence, row/column operations, and workbook import/export before marking Sheets complete.

### Important Technical Notes
- Writer screen: lib/lib/modules/writer/writer_screen.dart
- Writer table embed: lib/lib/modules/writer/writer_table.dart
- Preserve table embed identifier: offynexbd-writer-table.
- Writer images currently use the app-private offynexbd_images directory. Portable document export/import must package images; local paths are not portable.
- Preserve compatibility with existing Quill Delta documents, tables, images, autosave, page layout, comments, citations and revisions.
- App must support Bangla and English.
- Keep Android-first workflow while preserving cross-platform architecture.

## Next Development Tasks
1. Continue OFFYNEX Sheets verification and enhancements without breaking its current data or formulas.
2. Verify every source change with GitHub Actions analysis, tests, and Android build.
3. Expand document format support and other modules in the planned order.
4. Maintain this progress file after verified milestones.


## Verified Development Checkpoint — 2026-11-17

### OFFYNEX Sheets — Formula Engine and Grid
- [x] Formula engine aggregate ranges now propagate formula errors and circular references instead of silently skipping them; text values remain ignored by numeric aggregate functions.
- [x] Formula tests cover SUM, AVERAGE, MIN error propagation and text handling.
- [x] Replaced eager DataTable rendering with a lazy `ListView.builder` grid; distant rows are created only when scrolled into view.
- [x] Kept the column header fixed during vertical scrolling and preserved horizontal/vertical scrolling, cell selection, editing, formulas and formatting.
- [x] Added a widget test that scrolls to row 1000 and verifies that the distant cell is built on demand.
- [x] Build #108 (run ID 44106861497; commit e6b11b28d059a953a3682c350beafbee4268cdcf) — Analyze, Tests, Android APK build and APK upload all SUCCESS.
- [x] APK artifact: OFFYNEXBD-Android-APK (30,627,520 bytes; available until 2026-11-24).
- [ ] Cell-alignment and editing lifecycle fixes are committed; latest Build #114 is queued for Analyze, Tests, Android APK build and upload.

### Latest Sheets Alignment Correction — 2026-11-17
- Commit `53ac055872c032547553066218221f8d3851dc01`: cell horizontal and vertical alignment are now combined, so Top/Middle/Bottom alignment works even when Wrap Text is off.
- Commit `a33b39a0ae31bf4c81f260f60f6ccae42e3e59f0`: widget test added for vertical alignment without Wrap Text.
- Commit `39c4a3a210d7514907ad1ddd599323210495cc93`: widget test added for cell editing, formula recalculation and save/reload persistence.
- Commit `a1c12bcaea3b5395bc4a17fa0f898a85ab97fabb`: widget test added to verify populated edge rows/columns are protected and add-row/add-column operations preserve existing data.
- Build #112 (run ID 44113043865) failed during widget tests: the cell editor disposed its TextEditingController while the dialog was still animating out; the alignment test searched for an ancestor Container instead of the cell's child Container. The lazy-grid test also reported a dirty build-scope assertion after test teardown.
- Commit `aba60c426ac838ba33937946397edaf6bf9b23cc`: moved the edit TextEditingController into a dedicated StatefulDialog so it is disposed with the dialog lifecycle.
- Commit `3e912bc4b1880bf5b269924d831a28fb260e010f`: corrected the alignment test to inspect the Container inside the keyed cell.
- Latest Build #114 (run ID 44114359226) includes these fixes and must pass Analyze, Tests, Android APK build and APK upload before these changes are considered verified.

## Next Development Tasks
1. Verify the latest cell-alignment correction with GitHub Actions Analyze, Tests and Android APK build/upload.
2. Continue the OFFYNEX Sheets audit and tests for cell editing, formula recalculation, persistence, row/column operations and XLSX import/export. Do not mark Sheets complete until these are verified.
3. Update this file after each verified milestone.
4. Continue Writer completion and then the remaining modules in the planned order.


## Verified Development Checkpoint — 2026-11-17 (Build #123)

### Android Release Verification
- [x] Commit: `f3e3433806b5af25732ef4726630fbda62ddc6d0` — Add continuous multi-page Writer canvas.
- [x] Build #123 (run ID 44120494832) completed successfully.
- [x] Flutter Analyze — SUCCESS.
- [x] Automated Tests — SUCCESS.
- [x] Android Release APK — SUCCESS; artifact `OFFYNEXBD-Android-APK`, 33,463,935 bytes; available until 2026-11-24.
- [x] Signing files cleanup and generated-source save — SUCCESS.
- [ ] This build verifies the current source only; it does not mean all ten office modules are feature-complete.

### Full Repository Audit — Current Reality
- [x] Separate repository exists: `Digital24Online/OFFYNEXBD`, branch `main`.
- [x] Ten module names are visible on Home Screen.
- [ ] Slides, PDF, Fonts, AI, Cloud, Forms, Scan and Database remain incomplete; Home Screen currently shows a “coming soon” message for these modules.
- [ ] Writer continuous-page canvas is preliminary visual pagination; true rich-content page flow and full Word parity remain incomplete.
- [ ] Writer PDF generation currently needs rich formatting, image, table, header/footer and note preservation verification.
- [ ] Sheets still needs complete Excel feature parity, print system, advanced formulas, charts, pivot/data tools and compatibility testing.
- [ ] Shared print/preview, portable document packaging, offline/online sync, backup/restore and security architecture need implementation and verification.
- [ ] Branding: approved logo SVG is present and used on Home Screen. Platform App Icon files exist, but their visual match to approved logo #2 has not yet been confirmed.
- [x] Home Screen footer tagline corrected to the approved brand tagline: “The Future of Office Productivity”.

### Coordinated Development Rule
- Work across related modules in cohesive integrated batches; do not treat placeholder module tiles as completed modules.
- Preserve existing Writer Delta/table/image/autosave/layout/review data and Sheets formulas/workbook data.
- Run Analyze, automated tests and Android release build after each stable integrated batch; record only verified results here.


### Cross-platform Brand Consistency Batch — 2026-11-17
- [x] Android launcher display label standardized to OFFYNEXBD.
- [x] iPhone app display name and bundle name standardized to OFFYNEXBD.
- [x] macOS app bundle display name standardized to OFFYNEXBD.
- [x] Windows file description, internal name and product name standardized to OFFYNEXBD.
- [x] Home Screen widget test now checks the approved brand tagline.
- [ ] Build and tests for this batch are pending GitHub Actions verification.

## Required Feature Added — PDF to Editable Document — 2026-11-17

- [x] Product requirement confirmed: users must be able to convert an existing PDF into an editable Writer document.
- [x] Add an explicit **PDF to Document / PDF to DOCX** workflow in OFFYNEX PDF, with the resulting editable document opened in OFFYNEX Writer.
- [ ] Text-based PDF extraction must preserve reading order, paragraphs, page breaks and supported formatting as accurately as possible.
- [ ] Extract images and tables where technically possible; retain page structure and provide a clear conversion-quality notice when exact layout reconstruction is not possible.
- [ ] Scanned/image-only PDFs must use OCR, with Bangla and English language support; users must be able to review and correct recognized text.
- [ ] Export converted content as editable DOCX and as Writer's native document format; allow PDF export again.
- [ ] Handle multi-page PDFs, mixed text/image pages, selectable output pages, progress/cancellation, password-protected PDFs (request password securely; never log it), and conversion errors.
- [ ] Preserve source PDF unchanged; conversion creates a separate document.
- [ ] Add automated tests for text extraction, page order, Bangla/English OCR integration boundary, image/table handling, malformed/encrypted PDFs and DOCX round-trip.
- Status: **Initial workflow implemented; full production parity remains incomplete.** Multi-page, scanned-PDF OCR reliability, password handling, layout fidelity and full round-trip tests remain pending.


## Integrated PDF-to-Writer Conversion Batch — 2026-11-17

- Added a real PDF module route from the Home Screen.
- Uses the MIT-licensed docx_creator PDF reader to parse PDF text, formatting, images, and detected tables, and to generate editable DOCX.
- Saves a separate native Writer document; the source PDF remains unchanged.
- Maps paragraphs, basic bold/italic/underline/font styling, extracted images, and detected tables into Writer-compatible Quill content.
- Adds Bengali + English Tesseract OCR for scanned/image-only PDFs when embedded page images are extractable. CI provisions ben/eng trained data.
- Adds PDF size/type validation, conversion progress, warnings, DOCX Save As, and Open in Writer.
- Adds automated helper tests and a Home Screen PDF-route test.
- Known limitations: complex multi-column positioning may shift; table detection is beta; password-protected PDFs are not supported yet; scanned PDFs whose page image cannot be extracted need a PDF renderer fallback; OCR native packaging/platform support still needs validation on iOS and Windows.
- Status remains pending until Analyze, tests, Android release build, and a real scanned Bangla/English PDF test pass.


## Integrated Image-to-Document Batch — 2026-11-17

- Added an explicit Image to Document action beside PDF conversion in the PDF workspace.
- Supports JPG, JPEG, PNG, WEBP, BMP and TIFF file selection (30 MB limit).
- Runs Bengali + English Tesseract OCR on the selected image, then creates a multi-page intermediate PDF using the bundled Noto Sans Bengali font and exports editable DOCX through the same PDF-to-DOCX pipeline.
- Saves a separate native Writer document and offers Open in Writer / Save DOCX; source image remains unchanged.
- Added supported-image-extension validation test.
- OCR native support remains unverified on iOS; Windows OCR is explicitly reported unsupported rather than falsely showing success. OCR quality depends on image clarity, angle, lighting and text size; the extracted document is text-first and does not preserve the original photo layout.
- Build and test status must be checked before marking this feature complete.


## Writer Bengali Font and PDF Preservation Batch — 2026-11-17

- Repaired the malformed image-to-document service source from its last known good PDF conversion implementation, then restored the Bengali/English OCR image workflow with correct filename validation and temporary-file cleanup.
- Replaced the Writer plain-text PDF export with a Quill Delta-based PDF export service. It embeds bundled Noto Sans Bengali and Noto Serif Bengali fonts and maps supported bold, italic, underline/strike, font size, text color, paragraph alignment, images and Writer table blocks into the generated PDF.
- Writer Save PDF/Print Preview/Print continue to use the same PDF generation callback, so the embedded-font output is passed to the printer pipeline.
- Added the Noto Serif Bengali asset to the app bundle and CI font provisioning; Writer font choices now identify the actual bundled Bengali fonts.
- Added a PDF export test for embedded font resources and supported rich-text formatting.
- Important validation limit: embedding fonts prevents external font substitution, but the PDF package's complex-script shaping and exact visual equivalence for every Bengali conjunct/ligature must still be checked with rendered PDFs on Android and desktop. No claim of perfect glyph-shape preservation is made until that visual test passes. Arbitrary user-installed fonts are not yet supported; only the bundled Bengali fonts are selectable.
- Status: source repair and implementation committed; CI analysis, automated tests, Android APK and real Bengali print/PDF visual verification pending.


## OFFYNEX Sheets PDF and Print Batch — 2026-11-17

- Added a dedicated Sheets PDF export service with bundled Noto Sans Bengali and Noto Serif Bengali fonts embedded in the PDF.
- Added Save as PDF and Print actions to the File ribbon; both use the same PDF builder and A4 landscape layout.
- PDF output includes the used cell range, displayed cell values/formula results, supported bold/italic/underline, font size/color, fill color and alignment, plus a sheet heading and page numbering.
- Existing workbook data, local autosave and XLSX import/export code are retained.
- Added an automated test for Bengali PDF font embedding and styled cell output.
- Analyze, automated tests, Android APK and visual print verification are pending; exact Bengali complex-glyph shaping must be checked on rendered output before claiming perfect visual fidelity.

## Build #142 Error Investigation — 2026-11-17

- Build #142 (run ID 44131903430; commit `998841ddb42696ad7a552da7927aaa220ffa1fd8`) failed at **Analyze Project**.
- Exact analyzer findings: two `prefer_interpolation_to_compose_strings` infos at `sheets_pdf_export_service.dart:71:11` and `:71:53`; workflow treats analyzer infos as a failing exit.
- Dependencies and font downloads succeeded; tests and Android build were skipped because Analyze failed.
- Corrected the page-number expression to Dart string interpolation. The next GitHub Actions run must still verify Analyze, tests, APK build and upload before this Sheets PDF/Print batch is marked successful.


## Integrated Bengali PDF Shaping and Sheets Print Fidelity Batch — 2026-11-17

- Build #143 (run ID `44133425598`, commit `53102cbf7f48d8c528ab233372d080457f570374`) was verified SUCCESS: Analyze, Tests, Android APK build, signing cleanup, generated-source save and APK upload all passed. APK artifact size: 47,931,757 bytes; expiry: 2026-11-24T17:14:05Z.
- Source audit found that the previous PDF implementation embedded Bengali fonts but used the base `pdf` text widgets without OpenType GSUB/GPOS shaping; embedding alone was not sufficient to guarantee Bengali conjuncts, reph and vowel-sign placement.
- Migrated Writer and Sheets PDF widget imports to `bangla_pdf` 1.9.2, which performs Unicode Bengali OpenType shaping and retains a Unicode text layer. The package reports HarfBuzz differential tests for Noto Sans Bengali and Noto Serif Bengali and supports Android, iOS, Windows, macOS and web.
- Updated the `pdf` dependency to 3.13.1 to meet the shaping package's dependency requirements.
- Expanded Sheets PDF rendering to respect the workbook's gridline visibility, individual cell borders, wrap/ellipsis behavior and vertical alignment, in addition to existing font, color, fill and horizontal alignment.
- Expanded Writer and Sheets PDF tests with complex Bengali conjunct/reph/matra samples and PDF text extraction checks.
- Current batch status: source changes prepared; GitHub Analyze, automated tests and Android APK verification are pending. Visual print inspection on actual Android/printer devices remains a separate final acceptance check; no claim is made about every third-party font or printer.


## Build #144–#146 Failure Analysis and Mixed-script PDF Fix — 2026-11-17

- Build #144 failed at Analyze: the PDF TextOverflow enum in this package has no `ellipsis`; Build #145 repeated that same failure because it started before the correction reached the branch.
- Build #146 passed Flutter Analyze but failed one Writer PDF test (25 passed, 1 failed). Sheets Bengali PDF test passed.
- Exact failure: Writer mixed English text was extracted as Bengali-looking mojibake (`ঊহমষরংয সরীবফ ঃবীঃ`) instead of `English mixed text`.
- Root cause: the embedded Noto Sans Bengali / Noto Serif Bengali fonts do not cover every Latin/Unicode symbol; a Bengali font alone is not a complete fallback chain. The PDF package documentation explicitly requires fallback fonts for characters not covered by Bengali faces.
- Corrective batch: add Helvetica as a Latin/symbol fallback to Writer title, rich-text spans and table cells, and to Sheets cells/header/footer. Keep Noto Bengali as the primary font for Bengali shaping. Expand Writer and Sheets tests to assert mixed Bengali/English round-trip and a regression check against the mojibake string.
- Current verification status: changes committed; a new GitHub Actions run must pass Analyze, all tests and Android APK build/upload. Actual Android printer/viewer visual inspection remains pending.


## Build #147 Failure Analysis and Unicode Latin Fallback Correction — 2026-11-17

- Build #147 (run ID `44137173358`, commit `29b04f2b1a95d800fb142437f409cdfa7439ef46`) passed Flutter Analyze but failed 2 PDF tests (24 passed, 2 failed); Android APK build was skipped.
- Both Writer and Sheets extracted English text as Bengali-looking mojibake. The prior Helvetica fallback was not a safe Unicode fallback; the PDF runtime warned that Helvetica has no Unicode support.
- Corrective integrated batch: provision a real Google Noto Sans variable TrueType font as `assets/fonts/NotoSans.ttf`; use it as the Unicode Latin/symbol fallback in Writer title, rich-text spans, tables and Sheets cells/header/footer; pass the font data through both export services and their production callers; update PDF tests to load the same fallback asset.
- Bengali primary faces (Noto Sans Bengali and Noto Serif Bengali), existing styles, workbook data and Writer content remain unchanged.
- Verification pending: the next GitHub Actions run must pass Analyze, all tests, Android APK build and artifact upload. Device/printer visual inspection remains a separate acceptance step.


## Build #148 Failure and PDF Fallback Scope Check — 2026-11-17

- Build #148 (run ID 44138032704) failed during Flutter Analyze at `writer_pdf_export_service.dart:186:36`: `latinFont` was referenced inside the Writer table renderer without being passed into that helper.
- Corrected the helper signature and call site so the already-loaded Noto Sans Unicode fallback is passed into Writer table-cell styles. This retains Noto Sans Bengali/Serif Bengali as primary faces and uses the bundled Noto Sans font only for missing Latin/Unicode glyphs.
- User confirmed OFFYNEXBD must support both Unicode Bengali fonts and legacy Bijoy ANSI fonts such as SutonnyMJ.
- Font system audit: current Writer picker only exposes two generic aliases (`sans-serif`, `serif`); arbitrary TTF/OTF installation, persistent font identities, document-level font metadata, font preview/management and ANSI↔Unicode conversion are not implemented. OFFYNEX Fonts remains a planned module. This is a major required feature, not satisfied by the current two bundled fonts.
- Next validation: GitHub Actions must verify Analyze, tests, Android APK build and artifact upload after this fix. The full font manager and Bijoy ANSI conversion require a dedicated integrated implementation and licensed/user-supplied font assets; do not bundle proprietary SutonnyMJ without a redistribution licence.


## PDF Mixed-Script Font Routing Correction — 2026-11-17

- Build #149 (run ID 44138838447; commit 50af431631612cf7024841dba81238ef29d32ea5) — Analyze passed, but 2 PDF export tests failed because English-only content was routed through the Bengali font and extracted as mojibake.
- Updated Writer PDF font selection to use the selected Bengali sans/serif face only for text containing Bengali; English-only runs use the bundled Noto Sans Latin font. Bengali-containing runs retain the Latin fallback for unsupported characters.
- Updated Writer table cells and title routing with the same script-aware rule.
- Updated Sheets PDF cells, sheet heading and page numbering to select Latin or Bengali fonts according to their text.
- Added mixed Bengali/English extraction assertions to both Writer and Sheets PDF tests.
- Status: correction committed; Build verification pending. Do not claim fixed until Analyze, all tests, Android APK build and artifact upload pass.


## OFFYNEX Sheets Formula Engine Expansion — 2026-11-17

- Source audit confirmed the current Sheets module has a working cell grid, local autosave, XLSX import/export, basic formatting, PDF/print entry points and a limited formula parser; this is not Excel parity.
- Expanded the formula engine from 13 to 31 supported functions: added MEDIAN, LARGE, SMALL, ROUNDUP, ROUNDDOWN, CEILING, FLOOR, PI, EXP, LN, LOG, LOG10, SIN, COS, TAN, ASIN, ACOS and ATAN.
- Added ribbon access and argument examples for the new functions; PI inserts directly as `=PI()` because it takes no arguments.
- Added automated tests for valid calculations, invalid ranks, invalid math domains and wrong argument counts.
- This batch is pending GitHub Actions Analyze, complete tests, Android release APK and artifact upload. Formula compatibility remains partial; logical, text, date/time, lookup, conditional aggregate and array/dynamic functions are not yet implemented.


### CI error correction — 2026-11-17
- Build #151 failed at Analyze Project, not in formula tests: lint prefer_is_empty at sheets_formula_engine.dart LOG argument validation.
- Corrected the empty-list check to values.isEmpty; the full LOG argument/domain validation remains intact.
- Build #152 was started before this lint correction and must not be treated as verification of the corrected code. A new integrated validation run is required.


## Sheets Formula Validation — Build #153 Failure and LARGE/SMALL Correction — 2026-11-17

- Build #153 (run ID `44142906724`, commit `b0c29af86d2092f9aa66ea4fdb592c984d21de07`) passed Flutter Analyze (`No issues found`) but automated tests reported 27 passed and 1 failed; Android APK build/upload did not run.
- Exact failing assertion: `LARGE(1,3,5,7,2)` returned null instead of 5. Root cause: the parser correctly collects multiple data values plus the final rank, but the implementation incorrectly validated LARGE/SMALL as requiring exactly two flattened values.
- Corrected validation to require at least two values (one or more data values plus rank), preserving rank/domain validation. Added coverage for both LARGE and SMALL with multi-value arguments and cell ranges.
- Analyze, the full test suite, Android APK build and artifact upload remain pending; do not mark the formula expansion verified until all pass.


## Sheets Formula Engine — Build #154 Failure Analysis and LOG10 Parser Correction — 2026-11-18

- Build #154 (run ID `44143652589`, commit `3b066c02522c0c5f790c2e875ba534c307627425`) passed Flutter Analyze but failed one formula-engine test; the remaining tests passed, including Bengali PDF shaping and XLSX round-trip tests. Android APK build/upload were skipped after the test failure.
- Exact failing assertion: `=LOG10(1000)` returned null instead of 3. Root cause: the tokenizer's cell-reference pattern also matches the identifier `LOG10`; the parser classified it as a cell reference before checking whether it was a function call.
- Corrected parser precedence: an identifier immediately followed by `(` is parsed as a function call first; ordinary cell references remain supported. Added a regression assertion that a cell reference named `LOG10` still resolves when it is not followed by `(`.
- Verification pending: Analyze, full tests, Android APK build and artifact upload must all pass before the 31-function expansion is marked verified.

### Build #156 verification and correction
- Build #156 (`44144984847`, commit `3d29b5ba`) completed with Analyze successful; tests failed on an overly strict exact floating-point assertion for `LOG10(1000)`: actual `2.9999999999999996` versus expected `3`.
- Updated the regression test to use a `1e-12` tolerance for this floating-point result. No formula-engine behavior was changed for this precision-only test issue.
- Re-run verification pending; APK build is not yet verified.


## Sheets Formula Engine — Build #157 Verified — 2026-11-17

- [x] Build #157 (run ID `44145977349`, commit `0ca238de5612640932307661169b50ee5ee890f1`) completed with SUCCESS.
- [x] Flutter Analyze — SUCCESS.
- [x] Automated Tests — SUCCESS, including the LOG10 floating-point tolerance regression test.
- [x] Android APK build — SUCCESS.
- [x] Signing-file cleanup, generated-source save and APK upload — SUCCESS.
- [x] Artifact: `OFFYNEXBD-Android-APK`, 49,983,747 bytes; available until 2026-11-24T18:22:27Z.
- [x] The 31-function formula-engine batch and LOG10 parser regression are now CI-verified. This does not imply full Excel formula compatibility; the remaining function families and edge cases listed in the project audit are still pending.
- Run URL: https://github.com/Digital24Online/OFFYNEXBD/actions/runs/44145977349
- Artifact download: https://api.github.com/repos/Digital24Online/OFFYNEXBD/actions/artifacts/14355609677/zip


## OFFYNEX Sheets — Formula Semantics and Regression Audit — 2026-11-18

### Implemented corrections
- [x] Corrected MOD remainder sign to follow spreadsheet divisor-sign behavior for positive and negative inputs.
- [x] Aggregate functions now ignore direct blank/text cell references as well as blanks/text inside ranges; formula errors and circular references remain errors.
- [x] Empty MIN/MAX return zero; empty AVERAGE/MEDIAN/LARGE remain invalid.
- [x] ROUND, ROUNDUP and ROUNDDOWN now handle negative precision, negative values, non-integer precision rejection and finite-range safeguards.
- [x] CEILING/FLOOR now handle negative-number/significance combinations and reject positive numbers with negative significance.
- [x] Scientific notation such as 1E3 and 2.5e-1 is parsed.
- [x] Nested LOG10 function calls inside aggregate functions are parsed without mistaking LOG10 for a cell reference.
- [x] Non-finite text values such as NaN/Infinity are not treated as numeric cell values.
- [x] General number display no longer truncates calculated values to four decimal places.
- [x] Row removal no longer mistakes a LOG10 function name for a row-10 reference, while real references such as A10 still protect the row.
- [x] Added regression tests for all above behaviors, invalid domains, overflow, empty aggregates, formula range-size limits, and row-removal/data-display widgets.
- [x] Updated modules/sheets/README.md to describe current implemented foundations and explicitly list major features that remain incomplete.

### Latest CI verification
- [x] Build #167 (run ID 44150323330; commit 7aa0136db371fac061a2d6f6df2fee7e7330c1d6): Flutter Analyze — SUCCESS.
- [x] Build #167: complete automated Test Suite — SUCCESS.
- [ ] Build #167: Android Release APK build and artifact upload — IN PROGRESS at checkpoint update; do not claim APK success until both steps complete.
- Run URL: https://github.com/Digital24Online/OFFYNEXBD/actions/runs/44150323330

### Scope limits
- The 31 supported functions are not full Excel formula parity. Logical, text, date/time, lookup, conditional aggregate, array/dynamic and financial functions remain unimplemented.
- Multi-worksheet workbooks, charts, sorting/filtering, pivot tables, data validation, conditional formatting, ODS/CSV and advanced print-preview controls remain incomplete.
- Physical Android/device and printer visual verification remains separate from CI.


### Android APK verification for the audited application source
- [x] Build #166 (run ID `44150127443`, commit `3e63aaf5b9dc0b7986b9e42a8ed43d5a906f5222`) — Analyze, Tests, Android Release APK build, signing-file cleanup, generated-source save and artifact upload all SUCCESS.
- [x] Artifact: `OFFYNEXBD-Android-APK`, 49,987,088 bytes; available until 2026-11-24T18:45:21Z.
- [x] Artifact download: https://api.github.com/repos/Digital24Online/OFFYNEXBD/actions/artifacts/14358866885/zip
- [x] Build #167 adds only further formula edge-case tests; the application source is unchanged from Build #166. Build #167 Analyze and all Tests also passed. Its redundant APK step was still running at this checkpoint.
- [x] Therefore the current application source has a verified successful Android APK build; Build #167's additional test-only commit remains under final workflow confirmation.

## OFFYNEX Sheets — XLSX Import Safeguards Verified — 2026-11-18

- [x] Multi-worksheet XLSX imports now explicitly let the user select one worksheet.
- [x] The import flow clearly states that only the selected worksheet is imported; other worksheets remain in the original XLSX and are not silently merged or discarded.
- [x] Added a pre-import workbook-size guard: worksheets exceeding 1,000 rows or 100 columns are rejected before the current workbook is replaced.
- [x] Added automated boundary, over-limit and invalid-dimension tests.
- [x] Build #170 (run ID 44156020614; commit `be700e6fed9639798297f6aa957b00c4c4cef3d6`) completed SUCCESS.
- [x] Flutter Analyze — SUCCESS.
- [x] Full automated test suite — SUCCESS.
- [x] Android APK build, signing-file cleanup, generated-source save and APK upload — SUCCESS.
- [x] Artifact: `OFFYNEXBD-Android-APK`, 50,005,546 bytes; available until 2026-11-24T19:20:57Z.
- Run URL: https://github.com/Digital24Online/OFFYNEXBD/actions/runs/44156020614
- Artifact download: https://api.github.com/repos/Digital24Online/OFFYNEXBD/actions/artifacts/14360978705/zip
- [ ] Remaining Sheets features are not complete: multi-sheet workbook management, charts, sorting/filtering, pivot tables, data validation, conditional formatting, ODS/CSV import/export, advanced print-preview controls, larger-workbook performance and physical Android/printer visual verification.

## OFFYNEX Sheets — CSV Import/Export Verified — 2026-11-18

- [x] Added a dedicated CSV codec with UTF-8/BOM handling and correct parsing/encoding for commas, escaped quotes, CRLF/LF, quoted multiline cells and Bengali text.
- [x] Added Import CSV and Export CSV actions in the Sheets File and Data ribbons; labels support Bangla and English.
- [x] CSV import validates the 1,000-row × 100-column workbook limit before replacing the current sheet and asks for confirmation; it explains that CSV does not preserve formatting.
- [x] CSV export writes the used worksheet range; formula contents are exported as formula text.
- [x] Added automated CSV codec tests for Bengali, quoted values, commas, multiline cells, BOM, trailing newline, malformed quoting and round-trip behavior.
- [x] Updated `modules/sheets/README.md` with CSV behavior and known limitations. CSV does not preserve cell formatting; imported cells are unformatted. ODS import/export remains unimplemented.
- [x] Build #178 (run ID `44160413539`; commit `ef7d4a62efb68d78ab14e96bcf51f3d5ee0ad6e8`) completed SUCCESS.
- [x] Flutter Analyze — SUCCESS.
- [x] Full automated test suite — SUCCESS.
- [x] Android APK build, signing-file cleanup, generated-source save and APK upload — SUCCESS.
- [x] Artifact: `OFFYNEXBD-Android-APK`, 50,028,708 bytes; artifact ID `14363800988`; available until 2026-11-24T19:42:58Z.
- Run URL: https://github.com/Digital24Online/OFFYNEXBD/actions/runs/44160413539
- [ ] Remaining Sheets features: multi-sheet workbook management, charts, pivot tables, data validation, conditional formatting, ODS import/export, advanced print-preview controls, larger-workbook performance and physical Android/printer visual verification.


## OFFYNEX Sheets — Display-only Sorting and Filtering Verified — 2026-11-18

- [x] Added selected-column A→Z / Z→A sorting; selecting the same column toggles direction.
- [x] Added case-insensitive substring filtering and combined sort + filter.
- [x] Blank cells remain at the bottom; equal values retain their original row order.
- [x] Sorting/filtering changes only the displayed row order. Underlying worksheet cells, formulas, styles and formula references remain in their original positions.
- [x] Clear sort/filter restores the original row order. CSV import, XLSX import and Clear Sheet reset the view state.
- [x] Bangla and English ribbon labels are provided.
- [x] Automated tests cover alphabetical/numeric sorting, blank-last, case-insensitive filtering, combined operations, original-order restoration and selected-cell column parsing.
- [x] Build #193 (run ID `44247321633`; commit `66c8d1caa8bc702d77c8b70d4a62bc9c5257e5d9`) completed SUCCESS.
- [x] Flutter Analyze — SUCCESS.
- [x] Full automated test suite — SUCCESS.
- [x] Android APK build, signing-file cleanup, generated-source save and APK upload — SUCCESS.
- [x] Artifact: `OFFYNEXBD-Android-APK`, 50,036,028 bytes; artifact ID `14402816557`; available until 2026-11-25T05:59:46Z.
- Run URL: https://github.com/Digital24Online/OFFYNEXBD/actions/runs/44247321633
- [ ] Physical Android/device and printer visual verification remains separate from CI. This feature does not imply full Excel sorting/filtering parity or completion of the Sheets module.

## OFFYNEXBD — Integrated 10-Module Restart and Repository Audit — 2026-11-18

### Binding development instruction
- The development target is the complete OFFYNEXBD product across all ten modules in one coordinated project-wide programme: Writer, Sheets, Slides, PDF, Fonts, AI Assistant, Cloud, Forms, Scan and Database.
- Do not return to one-feature-at-a-time work or ask the user to repeat this instruction.
- Audit and plan all ten modules together; preserve all existing source code, user data, formulas, Writer Quill Delta/table/image records, workbook records and document metadata.
- A module tile, README plan or placeholder screen is not a completed module. Never report planned or placeholder functionality as implemented.
- Bangla and English support is required throughout the app. Keep the Android-first workflow and cross-platform architecture.
- The user works from an Android phone and does not provide source uploads or screenshots. Do not ask for old completed work to be repeated.

### Repository and CI checkpoint
- Repository: `Digital24Online/OFFYNEXBD`, branch `main`.
- Repository head at audit start: `56f803f3b29fbb56eb242a3cbda8aed0b0c26d9c`.
- Build #194 (run ID `44248269429`, source commit `3e2d2cdec22041abd98f533f1dd586a26d5ed98e`) — SUCCESS.
- Build #194 Analyze, automated tests, Android APK build, signing cleanup, generated-source save and APK upload all succeeded.
- Artifact: `OFFYNEXBD-Android-APK`, artifact ID `14402527828`, 50,036,037 bytes; not expired at audit time.
- Build #194 URL: https://github.com/Digital24Online/OFFYNEXBD/actions/runs/44248269429
- This verifies the source at the build commit only; it does not mean all ten modules are complete.

### Source audit — current implemented reality
- Home screen lists all ten modules, but `lib/main.dart` routes only Writer, Sheets and PDF. The other seven tiles display a “coming soon” message.
- Actual module source currently exists for Writer, Sheets and PDF-to-Document conversion. No dedicated production Dart module implementation currently exists for Slides, Fonts, AI Assistant, Cloud, Forms, Scan camera workflow or Database.
- Writer has a substantial Quill editor, local autosave, page layout, table/image embeds, references, review/comments/revisions, view controls and shaped PDF export foundations. Its README is stale and still says “Planned”; full DOCX/ODT import/export, portable image packaging, real page fidelity, font management and remaining cross-platform verification are not complete.
- Sheets has a working single-sheet grid, local autosave, cell formatting, XLSX/CSV import/export, 31 formula functions, display-only sort/filter and PDF/print foundations. Multi-sheet management, cross-sheet formulas, charts, pivot tables, data validation, conditional formatting, ODS, advanced print preview and large-workbook performance remain incomplete.
- PDF currently provides PDF-to-Writer/DOCX conversion and image-to-document OCR workflows. It is not yet a complete PDF reader/editor/organizer; page operations, annotations, signatures, compression, encryption/password handling and full scanned-PDF renderer/OCR coverage remain incomplete.
- Slides, Fonts, AI, Cloud, Forms, Scan and Database are still planned-only according to their module READMEs.
- Current dependencies include Flutter, SharedPreferences, Quill, file picker, XLSX, PDF/printing, DOCX reader/export and Tesseract OCR. The current dependency manifest does not yet include a presentation engine, ODS engine, camera/document-edge scanner, local relational database engine or cloud sync/auth backend. Select dependencies only after compatibility/licensing/platform review; do not add pretend online sync or AI without a real configured service.

### Coordinated implementation scope
- Shared application foundation: persistent Bangla/English language setting, module navigation, shared file/document handling, common storage/backup interfaces, error/progress handling, accessibility and cross-module document handoff.
- Writer: finish portable editable-document import/export and page/print fidelity while retaining old Quill documents and embeds.
- Sheets: finish multi-sheet workbook architecture and the remaining spreadsheet/data/print features without changing the existing workbook schema incompatibly.
- Slides: editable presentation/deck model, layouts/themes, text/images/shapes, notes, transitions/slideshow and supported PPTX/ODP/PDF import/export.
- PDF: reader/viewer, page management, annotations, forms/signatures where supported, merge/split/compress/protect/print, OCR and conversion.
- Fonts: real font catalogue/preview/management, supported font import and licensing-safe embedding, Unicode Bengali/English and legacy Bijoy ANSI conversion workflow. Never redistribute proprietary fonts without permission.
- AI Assistant: Bangla/English writing, translation, summary, formula/data and presentation assistance; disclose online service requirements and privacy. Do not claim offline AI unless a real on-device model is integrated.
- Cloud: authenticated storage, sync, versioning, sharing, encryption and conflict recovery; do not label local-only storage as cloud sync.
- Forms: builder, field types, validation, save/edit responses, PDF/CSV/XLSX export and secure sharing.
- Scan: camera capture, automatic document boundary detection, perspective correction, enhancement, multi-page PDF and Bengali/English OCR with correction/review.
- Database: offline relational data model, tables/fields/relations, CRUD, query/filter/report, import/export and backup/restore.
- Cross-module integration: Writer/Sheets/Slides/PDF/Forms/Scan/Fonts/AI/Cloud/Database handoff and shared file formats.
- Complete automated tests, Analyze, Android release APK/artifact and platform-specific verification must be recorded accurately. Physical device/camera/printer checks must remain explicitly pending until actually performed.

### Audit status
- [x] Confirmed separate repository and current main branch.
- [x] Confirmed latest successful Build #194 and its APK artifact.
- [x] Inspected Home Screen routing, dependency manifest, CI workflow, all ten module READMEs, and current Writer/Sheets/PDF source/test inventory.
- [ ] Project-wide implementation and integration of all ten modules — NOT COMPLETE.
- [ ] End-to-end cross-module and platform verification — NOT COMPLETE.

## Integrated 10-Module Workspace Foundation — 2026-11-18

### Implemented in the coordinated batch
- [x] Added shared offline-first workspace source: `lib/lib/modules/workspace/office_workspace_screen.dart`.
- [x] Connected Slides, Fonts, AI Assistant, Cloud, Forms, Scan and Database from Home Screen. Existing Writer, Sheets and PDF routes remain intact.
- [x] Added per-module versioned local draft storage using separate SharedPreferences keys; create, edit and delete operations do not overwrite Writer or Sheets storage.
- [x] Slides workspace stores presentation titles and slide text drafts.
- [x] Fonts workspace stores font catalogue entries and notes. Dynamic font installation and editor-wide font activation are not implemented yet.
- [x] AI Assistant workspace stores Bangla/English prompts and drafts. It does not claim to generate AI answers; a secure AI provider connection remains pending.
- [x] Cloud workspace creates a JSON backup of OFFYNEXBD SharedPreferences data and restores compatible OFFYNEXBD keys after confirmation. This is local backup/restore, not online Cloud Sync.
- [x] Forms workspace stores form titles and question drafts. Response collection, validation and sharing remain pending.
- [x] Scan workspace accepts an image file, uses the existing Bengali/English OCR conversion service and saves recognized content as a Writer document. Camera capture, automatic edge detection and perspective correction remain pending.
- [x] Database workspace stores table/schema notes. A relational database engine, query runner and data editor remain pending.
- [x] Home Screen Bangla/English choice is now persisted with `offynex_language_bangla_v1`.
- [x] Added widget tests for Forms draft persistence, Database schema editing and local Cloud backup generation.
- [x] Flutter Analyze passed on source commit `dd63993b412fe097248df0d1e3f6e17339ec3927`.
- [x] Build run `44250644711`: Flutter Analyze — SUCCESS; full automated test suite — SUCCESS (including the new workspace tests).
- [ ] Android NDK installation, release APK build and artifact upload are still running in Build run `44250644711`.
- [ ] Physical Android, camera, printer and desktop acceptance tests remain pending.

### Test correction
- Initial integrated workspace tests exposed dialog TextEditingController disposal before the reverse route animation finished.
- Replaced parent-owned dialog controllers with a dedicated Stateful dialog that disposes controllers with its own widget lifecycle.
- The corrected source is commit `b69e17d4faade43cd6128eb6ffdf97f572ade489`; verify via Build run `44250644711` before marking the batch CI-verified.

### Remaining coordinated product work
- The seven new workspaces are functional local foundations, not complete commercial-grade modules.
- Continue coordinated implementation across all ten modules: real Slides/PPTX, complete PDF tools, installable and activatable font management plus Bijoy conversion, configured AI service, authenticated cloud sync, interactive Forms and responses, camera-based advanced scanner, relational Database, and richer Writer/Sheets format and feature coverage.


## Verified Integrated Workspace Foundation — 2026-11-18 (Build #200)

### Shared module workspace batch
- [x] All seven previously missing Home Screen routes now open dedicated offline-first workspaces: Slides, Fonts, AI Assistant, Cloud, Forms, Scan and Database.
- [x] Each workspace uses its own versioned SharedPreferences key; create/edit/delete draft records are available without overwriting Writer or Sheets storage.
- [x] Scan image OCR reuses the existing Bengali/English OCR conversion service and saves recognized text as a Writer document.
- [x] Cloud local backup/restore includes OFFYNEXBD-prefixed SharedPreferences values only. This is local/file backup, not online cloud synchronization.
- [x] Bangla/English preference is persisted.
- [ ] These are foundational workspaces, not completed full-featured modules. Slides rendering/PPTX export, dynamic font activation, secure AI service, online cloud sync, Forms responses/sharing, camera scanning enhancements and relational database engine remain future work.
- [x] Build #200 (run ID 44250644711; source commit b69e17d4faade43cd6128eb6ffdf97f572ade489): Flutter Analyze SUCCESS, complete automated test suite SUCCESS, Android APK build SUCCESS, signing cleanup SUCCESS, generated source save SUCCESS and APK upload SUCCESS.
- [x] APK artifact: OFFYNEXBD-Android-APK (50,111,069 bytes; artifact ID 14403333452; available until 2026-11-25).
- [x] Run: https://github.com/Digital24Online/OFFYNEXBD/actions/runs/44250644711

### Portable Cloud backup improvement — validation pending
- [x] Added a versioned backup codec with strict format/version checks, OFFYNEXBD-only key validation and supported SharedPreferences value validation.
- [x] Added JSON file export and import using the existing file picker; restore remains confirmation-gated.
- [x] Added codec tests for supported-value round trip, unsupported versions, foreign keys and invalid value types.
- [ ] Workflow #203 (run ID 44251489785) exposed two curly-brace lint findings in the new backup error handlers; both were corrected in commit `0f94cb4f78b6fd892071dedb47f36e94cc8660ba`.
- [ ] Latest validation is running in workflow #204 (run ID 44251710031). Do not mark this improvement verified until Analyze, all tests and Android APK build/upload pass.
- [ ] Online cloud sync remains unimplemented; do not describe local backup as cloud sync.

### Integrated development rule
Continue development as coordinated batches across Writer, Sheets, Slides, PDF, Fonts, AI Assistant, Cloud, Forms, Scan and Database. Audit shared dependencies and data compatibility before edits; preserve existing user data and features; add regression tests; run Analyze, full tests and Android APK build before marking any batch verified.


## Coordinated Workspace Data Portability — 2026-11-18 (validation pending)

- [x] Added a module-scoped JSON record format for Slides, Fonts, AI Assistant, Forms and Database.
- [x] Added strict format/version/module checks, record field validation, duplicate-ID rejection and a 10,000-record safety ceiling.
- [x] Added JSON Export and Import actions to the five draft workspaces.
- [x] Import is additive: records whose IDs already exist are skipped; existing records are never replaced. Import is capped at 10 MB.
- [x] Added automated codec tests for round-trip, cross-module rejection, duplicate/invalid records and unsupported module names.
- [ ] Run #207 (ID 44252236191) validates this source batch. Do not mark it verified until Analyze, all tests and Android APK build/upload succeed.
- [ ] These JSON files are an app-specific interchange format, not PPTX, ODT, DOCX, XLSX or an installable font package. Native formats and full module functionality remain in the coordinated roadmap.


## Shared Workspace Search and Import Safety — 2026-11-18 (validation pending)

- [x] Added case-insensitive search across saved titles and content in Slides, Fonts, AI Assistant, Forms and Database workspaces.
- [x] Search is non-destructive and only filters the visible list; stored records are not changed.
- [x] Added a widget regression test confirming title/content filtering.
- [x] CI exposed an async BuildContext lint issue after the workspace JSON file read; added a mounted guard immediately after the await.
- [ ] Latest source after the mounted-guard correction is commit `5a6512be200f49023f1d311af1f6106679fa8938`; wait for its own workflow to pass before marking the search/import batch verified.


### Portable Cloud backup validation result — Build #204
- [x] Corrected backup file export/import source commit `0f94cb4f78b6fd892071dedb47f36e94cc8660ba` passed Flutter Analyze and the full automated test suite.
- [x] Android APK build and upload succeeded.
- [x] Artifact: `OFFYNEXBD-Android-APK`, ID `14403898235`, 50,116,699 bytes; run `44251710031`.
- [x] Run: https://github.com/Digital24Online/OFFYNEXBD/actions/runs/44251710031
- [ ] This artifact validates the backup feature only; later workspace record import/export and search commits are being tested separately.


### Search UI regression test correction
- [x] Build #210 Flutter Analyze passed. The test suite found that adding the workspace search box changed TextField ordering in two older widget tests; the product UI behaved as intended, but tests still targeted the old field indices.
- [x] Updated the Forms test to target dialog title/content fields after the search field, and the Database test to target the dialog content field explicitly.
- [ ] Re-run validation for commit `bbc6bd7a2cc9e81eb250515b6815388391e880d6`; full tests and APK build are still pending.


### Build #211 Forms test finding and correction
- [x] Flutter Analyze passed.
- [x] Search regression test passed.
- [x] The Forms widget test still used field indices from before the search field was added. Corrected it to target dialog title/content fields (indices 1 and 2 after the search field).
- [ ] Revalidate commit `fccd1f4006b52f6d004734d6bdadcc71a1e4dc6d` in the next workflow; Build #211 test failure was limited to the stale Forms test selector.


## Writer Document Portability — 2026-11-18 (validation pending)

- [x] Added a dedicated versioned Writer archive codec; it preserves complete Writer records, including Quill Delta content, page layout, comments, citations, revisions and writer metadata.
- [x] Added Writer library JSON Export and Import actions.
- [x] Import is additive and skips existing IDs; it never replaces an existing document. Invalid versions, malformed records and duplicate IDs are rejected.
- [x] Archive file size is capped at 20 MB and the archive is capped at 10,000 documents.
- [x] Added codec round-trip, metadata-preservation and invalid/duplicate-record tests.
- [ ] Validate commits `83d5a447`, `1356f67b`, `6841b92d`, and `6b38028a` in the latest CI run before marking this Writer feature verified.


### Writer archive static analysis correction
- [x] The first Writer archive Analyze run found one redundant `dart:typed_data` import (the existing Flutter services import already exposes `Uint8List`). Removed it in commit `9a8600c39a357b7fbcf65afa3473365c30d9e8c8`.
- [ ] Re-run Analyze, Writer codec tests, complete tests and APK build against the corrected source.


## Data Recovery Safety — Writer + Sheets (2026-11-18, validation pending)

- [x] Writer: malformed document-library JSON is copied to a timestamped `offynex_writer_documents_recovery_*` SharedPreferences key before the library is shown as empty; the user receives a warning.
- [x] Sheets: malformed workbook JSON is parsed into temporary collections first, preventing partial state mutation; on failure the original raw workbook is copied to `offynex_sheets_workbook_recovery_*` before a fresh sheet is shown.
- [x] Both recovery keys remain OFFYNEXBD-prefixed, so they are included in the local Cloud backup.
- [x] Added tests proving the original raw data remains stored and a recovery copy is created.
- [ ] Revalidate all Writer archive and recovery changes plus Sheets recovery changes in CI before marking complete.


### Workspace JSON Import/Export + Search — Build #212 verified
- [x] Build #212 (run ID `44253188504`, commit `fccd1f4006b52f6d004734d6bdadcc71a1e4dc6d`) passed Flutter Analyze, the complete automated test suite, Android signing setup, NDK setup, APK build and artifact upload.
- [x] Artifact `OFFYNEXBD-Android-APK`: ID `14405660426`, size 50,151,865 bytes.
- [x] Run: https://github.com/Digital24Online/OFFYNEXBD/actions/runs/44253188504
- [x] This validated the five workspace modules' module-scoped JSON import/export and search, including corrected Forms/Database regression tests.
- [ ] Writer archive and Writer/Sheets data-recovery safeguards are newer changes and remain pending validation in Builds #217–#221.


## Verified Writer/Sheets recovery and archive batches — 2026-11-18

- [x] Build #217 / run `44253702842`: Writer archive codec, round-trip tests, and Writer archive import/export passed Analyze, full tests and APK build/upload. Artifact ID `14405506006`, size 50,156,776 bytes.
- [x] Build #218 / run `44253995059`: Writer recovery-copy safeguard passed Analyze, full tests and APK build/upload. Artifact ID `14405566194`, size 50,158,665 bytes.
- [x] Build #219 / run `44254056707`: Sheets damaged-workbook recovery safeguard passed Analyze, full tests and APK build/upload. Artifact ID `14405142125`, size 50,158,659 bytes.
- [x] Build #220 / run `44254121323`: Writer recovery test and complete source batch passed Analyze, full tests and APK build/upload. Artifact ID `14406130479`, size 50,159,788 bytes.
- [ ] Build #221 / run `44254160203`: Writer recovery test source commit `5bcd2500c261b7498615811cf26ec5dd2c0363a9`; Analyze/tests passed, Android APK build still running at last check.
- [ ] Forms response collection is implemented locally: one question per line, response form, additive saved responses, response viewer, and recovery copy for malformed response archives. Online form sharing is not implemented.
- [ ] Corrected Forms newline splitting to handle actual LF/CRLF lines and updated module guidance. Added widget test for multi-question response collection, local persistence and response viewer. Commits after Build #222 started require a fresh CI run.


### Forms response test correction + general workspace recovery
- [x] Build #221 / run `44254160203` completed successfully: Writer recovery-copy tests passed, Android APK build and upload succeeded.
- [x] Forms response collection test now exercises three newline-separated questions, saves all answers locally and checks the Responses viewer. Build #226 (`44255228472`) has passed Analyze and the complete test suite; APK build was still running at the last check.
- [x] Fixed the Forms question split expression to support LF/CRLF and corrected the widget test fixture/assertions.
- [x] Added common recovery-copy handling for malformed Slides, Fonts, AI Assistant, Forms and Database workspace record files. Original raw JSON is preserved under a module-specific `_recovery_*` SharedPreferences key before the workspace shows an empty list.
- [x] Added a widget test proving malformed workspace JSON remains intact and is copied to recovery storage.
- [ ] Latest commits `e9f2f0bc9d0c92507318c4409674fda83be7858e`, `8f31c781d61ccf724d76227df30f98eb700d3e09`, and `715031c6e97b114edd24ba58a3489dc7b05e7527` need their own successful Analyze, full tests and APK build/upload before these newest changes are marked verified.


### Forms response collection — Build #226 verified
- [x] Build #226 / run `44255228472` passed Analyze, all tests, Android APK build and artifact upload. Artifact ID `14405858046`, size 50,178,349 bytes.
- [x] Validated three-question Forms response collection, local response persistence and response viewer.
- [x] Forms response data is stored under an `offynex_` key and included in the local Cloud backup.
- [x] Added JSON export of collected responses, separate from the form-definition archive.
- [ ] New response-export implementation in commit `985dbf1e29d0e751d7349a47c6241dd85118e3cd` still needs CI verification.

### PDF conversion navigation integrity — validation pending
- [x] PDF/Image conversion screen now retains the exact record it just created and opens that record in Writer. It no longer searches by filename, which could open an older conversion with the same name.
- [x] Removed obsolete filename-matching state.
- [ ] Validate commits `54b8802044c234d4c288c5e01d7df52be0145484` and `644a35d822d03365a964b9cb1d3d697f409dee51` with Analyze, full tests and APK build/upload.


### Additional coordinated module work — 2026-11-18 (validation pending)
- [x] Forms response viewer now has a separate JSON export for collected submissions, including format/version and export timestamp. Existing form definitions and responses remain separate; all remain included in the local Cloud backup.
- [x] PDF-to-Writer navigation now opens the exact record created by the current conversion rather than searching by filename, preventing duplicate-filename collisions.
- [x] Slides now has a landscape PDF export: one non-empty content line becomes one slide page; Bangla font is embedded; export is capped at 200 slides.
- [x] Extracted PDF generation into `slides_pdf_export_service.dart` and added tests for Bangla/English PDF output and slide-count limits.
- [ ] Validate latest Forms response export, PDF navigation and Slides PDF export commits with Flutter Analyze, full test suite and Android APK build/upload. No claim of PPTX or full slideshow support: those remain future work.


### Slides PDF service lint correction
- [x] First Analyze runs for the extracted Slides PDF service identified one redundant `dart:typed_data` import (Flutter services already exposes `Uint8List`). Removed in commit `05274986d428301a38046e48e69e78645ebd6ffb`.
- [ ] Revalidate the corrected Slides PDF service and test in the next CI workflow; do not mark Slides PDF export complete until the full Android build succeeds.


### Forms + workspace recovery — Build #229 verified
- [x] Build #229 / run `44255669985` passed Flutter Analyze, full tests, Android APK build and upload. Artifact ID `14405983212`, size 50,177,256 bytes.
- [x] This verifies Forms response collection test assertions and the Forms question parsing correction present in that source commit.
- [ ] Workspace-wide damaged-record recovery and the newest Forms response export still require the later Build #227/#228/#231+ source runs to finish successfully; do not use #229 as proof for later commits.


### General workspace recovery + PDF navigation — verified builds
- [x] Build #227 / run `44255537457`: module-wide damaged workspace record recovery passed Analyze, all tests, APK build/upload. Artifact ID `14406396484`, size 50,177,257 bytes.
- [x] Build #228 / run `44255575772`: added regression test proving original malformed workspace JSON is preserved before showing an empty workspace; Analyze, all tests and APK build/upload passed. Artifact ID `14406357390`, size 50,177,251 bytes.
- [x] Build #230 / run `44256035950`: PDF/Image conversion now opens the exact newly created Writer document; Analyze, full tests and APK build/upload passed. Artifact ID `14405254164`, size 50,181,529 bytes.
- [ ] Forms response JSON export and Slides PDF export are newer changes and remain pending their own successful CI run.


### PDF conversion follow-up — Build #232 verified
- [x] Build #232 / run `44256236814` passed Flutter Analyze, all tests, Android APK build and artifact upload after removing obsolete PDF conversion state. Artifact ID `14405399366`, size 50,178,601 bytes.


### Slides PDF export CI checkpoint
- [x] Build #238 / run `44256863470` on corrected source commit `05274986d428301a38046e48e69e78645ebd6ffb`: Flutter Analyze passed; complete test suite passed, including the new Bangla/English Slides PDF export and slide-count validation tests.
- [ ] Android APK build and artifact upload were still running at the last check; wait for final success before marking Slides PDF export fully verified.


### Database offline row CRUD — 2026-11-18 (validation pending)
- [x] Added a dedicated table-row editor for Database workspace tables.
- [x] Supports creating, editing and deleting rows with field/value mapping; row data is stored per stable table ID in `offynex_database_rows_v1`.
- [x] Supports 1–40 comma-separated fields per table; malformed database-row JSON is copied to a timestamped recovery key before recovery.
- [x] Added widget test for creating a customer row and editing its values while preserving the other field.
- [x] Updated Database help text to distinguish offline row CRUD from the still-unimplemented SQL/relational query engine.
- [ ] Validate commits `1f1a41945bd28e23a74db63a4b3ff14a32ae1367`, `307d3ffdd6bfae6e4ef49739a35e029d7376331f`, `9c9533fb7f20c17c755f5f2881d627be977493fa`, and `7e26c33081e465d4b99c40243e2abea61c486961` in CI before marking verified.


### Forms response export + Slides PDF UI — verified base builds
- [x] Build #233 / run `44256457158` passed Analyze, complete tests, Android APK build/upload. Artifact ID `14407125344`, size 50,205,363 bytes. This source includes Forms response JSON export, exact PDF conversion record navigation, and initial Slides PDF export UI.
- [x] Build #234 / run `44256512065` passed Analyze, complete tests, Android APK build/upload. Artifact ID `14406243473`, size 50,204,851 bytes.
- [ ] Later refactor of Slides PDF generation into a separately tested service initially exposed one redundant import lint; corrected in commit `05274986d428301a38046e48e69e78645ebd6ffb`. Build #238 passed Analyze and tests; APK build still pending.


### Database row CRUD analyzer correction
- [x] First Analyze run for Database row CRUD found a BuildContext async-gap warning before opening the row editor. Added a mounted guard after asynchronous preference/recovery work in commit `8564cb71b42724be374550b6bf3b4bdf1e427af3`.
- [ ] Revalidate Database row CRUD and tests in the next CI run.


### Forms response JSON export — Build #231 verified
- [x] Build #231 / run `44256187962` passed Analyze, full tests, Android APK build and upload. Artifact ID `14405339663`, size 50,178,656 bytes.
- [x] This validates the separate versioned JSON export of locally collected Forms responses.


### Slides PDF export — Build #238 verified
- [x] Build #238 / run `44256863470` passed Flutter Analyze, complete tests (including Bangla/English Slides PDF generation and 200-slide limit checks), Android APK build and upload.
- [x] Artifact `OFFYNEXBD-Android-APK`: ID `14407300215`, size 50,205,409 bytes.
- [x] Slides export currently creates a landscape PDF, one content line per slide; this is PDF output, not PPTX.


### Database row editor lifecycle correction
- [x] Build #243 passed Analyze but the new Database CRUD widget test exposed a controller-lifecycle bug: controllers were disposed immediately after the nested dialog began its closing animation.
- [x] Moved row-editor controllers into a dedicated stateful dialog so they are disposed only when the dialog widget is actually removed. Fix commit: `24e69adbc861e0f0cd5bd1882de176ee089442a2`.
- [ ] Re-run the complete tests and Android build for Database row CRUD; do not mark this feature verified until successful.


### Database CRUD corrected test checkpoint
- [x] Build #244 / run `44258247618` passed Flutter Analyze and the complete test suite after moving TextEditingControllers into the nested row-editor widget.
- [ ] Android NDK setup and APK build were still running at the last check. Wait for artifact upload before marking Database row CRUD fully verified.


### Database row CRUD — Build #244 verified (2026-11-18)
- [x] Build #244 / run `44258247618`, source commit `24e69adbc861e0f0cd5bd1882de176ee089442a2`: Flutter Analyze passed, full test suite passed, Android APK build passed, artifact upload passed.
- [x] Artifact `OFFYNEXBD-Android-APK`: ID `14406877998`, size 50,231,735 bytes.
- [x] Database offline row create/edit/delete workflow and controller-lifecycle regression test are verified by this build.
- [x] Build #239 / run `44257520506`, source commit `1f1a41945bd28e23a74db63a4b3ff14a32ae1367`, also passed all CI stages; artifact ID `14406612497`, size 50,205,416 bytes.


### Sheets destructive XLSX import safety — validation pending (2026-11-18)
- [x] Before replacing the active Sheets workbook with an imported XLSX worksheet, the app now saves the exact previous workbook JSON under a timestamped `offynex_sheets_import_backup_*` SharedPreferences key.
- [x] If the backup cannot be saved, the import is cancelled before the in-memory workbook is replaced. The original primary workbook key is left intact until the normal save after import.
- [x] XLSX import now rejects files larger than 20 MB before decoding; the existing workbook remains unchanged.
- [x] Added unit tests for exact backup preservation, no-existing-workbook behavior, and the 20 MB boundary.
- [x] Build #252 / run `44260743427`, source commit `cc1d2677eebd134279213479ca776584fc0e37d2`, passed Flutter Analyze, complete test suite, Android release APK build and artifact upload. Artifact `OFFYNEXBD-Android-APK`: ID `14408226617`, size 50,234,182 bytes. The corrected XLSX import backup integration is verified.
- [ ] Multi-worksheet editing inside OFFYNEX Sheets remains future work; current import still imports one selected worksheet at a time.

- [x] Follow-up safety refinement: XLSX replacement now waits for the pending save queue before reading the current workbook, ensuring the backup includes the latest edits (commit `8f51750409b0d139310adb34de8c9a12757ab585`).


### Sheets XLSX import safety integration correction — 2026-11-18
- [x] CI runs #249–#251 exposed that the first automated edit placed the backup block in the CSV import method and left its variable out of scope in XLSX import. Those runs failed at Flutter Analyze; no APK was produced from those source revisions.
- [x] Corrected the code in commit `cc1d2677eebd134279213479ca776584fc0e37d2`: CSV import restored to its original flow; backup logic now lives only in XLSX replacement and the backup key is used in its success message.
- [x] Manually inspected both import paths and confirmed the XLSX path waits for pending saves, preserves the previous workbook, then replaces the active worksheet.
- [x] Build #252 / run `44260743427` completed successfully on the corrected integration commit; Analyze, full tests, Android APK and artifact upload all passed.


### Native Android Document Scanner — implementation pending CI (2026-11-18)
- [x] Added `google_mlkit_document_scanner: ^0.4.1`, selected because its documented requirements match the existing Android compile/target SDK 35 baseline and the current Flutter/Dart toolchain. The package provides Android-native automatic document capture, edge detection, crop/perspective correction, rotation, filter/cleanup UI, and PDF/JPEG output. It is Android-only in this version; other platforms retain the existing image-picker OCR path.
- [x] Added `lib/lib/modules/workspace/scan_document_service.dart`: full scanner mode, gallery import, up to 50 pages, JPEG + PDF output, 50 MB PDF cap, per-page 30 MB OCR input cap, saved PDF under app documents, and Bengali+English OCR for each captured page.
- [x] Native scanner cancellation is handled without an error alert. The Android plugin returns local filesystem paths for PDF and page images; the integration uses those paths directly.
- [x] Extracted reusable `PdfToDocumentService.recognizeImageBytes` so native multi-page scanning can OCR each page without creating a throwaway DOCX for every page. Existing single-image conversion now uses the same helper.
- [x] Scan screen saves recognized text as a Writer document with scan PDF path/page metadata and provides a PDF share action. If OCR finds no text, the captured PDF is still saved and can be shared.
- [x] Added tests for ordered multi-page OCR text aggregation and updated `modules/scan/README.md` with platform support and limits.
- [ ] Full Analyze, tests, Android release APK and artifact upload remain pending for the scanner integration. Do not mark it verified until the latest-source workflow succeeds.
- [x] Added workflow concurrency control so rapid source commits cancel superseded builds and preserve resources for validating the newest main-branch source.

Key commits: `94a7934f5b745f2517d6501d7ae4b9eecccbef99` (dependency), `3eea3832466fa15dcb73804b4cc626591695d743` (scanner service), `613ca21812ef23fafe4ecd028ce84b2a60ce9c97` (reusable OCR), `df1e074d12c49d050a62a05631868e68d99bb578` (screen integration), `324cd19aec79219a71594fcf8671eb9a28330d8a` (cancellation/path correction), `d3e82d4b4c559f1b4addd59216137f2d77b53c78` (tests), `aa9b8a1936ed0663df8616c7d853abcda9fa4149` (CI concurrency).


### Sheets XLSX import safety — Build #252 verified
- [x] Build #252 / run `44260743427`, source `cc1d2677eebd134279213479ca776584fc0e37d2`: Analyze, full tests, Android APK and artifact upload passed.
- [x] Artifact `OFFYNEXBD-Android-APK`: ID `14408226617`, size 50,234,182 bytes.
- [x] The pre-import backup, pending-save queue ordering, backup failure abort behavior, and 20 MB XLSX file-size boundary are now covered by the verified source/test suite.

### Scan integration corrections after first CI attempt
- [x] Build #257 exposed a malformed source splice in the workspace screen; the duplicate tail was removed and the Scan method was restored as one bounded method in commit `c7dec759456f7b232608a95d3d9f8b5f0a38b860`, then interpolation and extension regex were corrected in `8552a0f2922480cdc4ea694adf0fe7506c1ffd2f`.
- [x] Native scanner service now handles Android cancellation and uses the local file paths returned by the plugin. The native Android plugin returns filesystem paths for the PDF and page images.
- [x] Multi-page OCR separators now use real newline characters. The scanned PDF is saved to app documents before OCR begins, so OCR failure cannot discard the captured PDF (commit `b06e579c11edfe3e61f086ac912feb4589ee9617`).
- [ ] Latest-source Build #267 / run `44261674201` is pending; its Analyze, full tests, Android APK and artifact upload must all pass before the native scanner is marked verified.

- [x] Build #267 / run `44261674201` reached Analyze but failed only on one lint: redundant `dart:typed_data` import in the new Scan service (the import is already re-exported by Flutter services). Removed the redundant import in commit `f7c862dec623613b48e107242d6def03b65b2ff4`.
- [ ] Build #268 / run `44261927870` validates that lint correction and the latest native Scan source; Analyze, full tests, Android APK and artifact upload remain pending.
## Writer integrated completion batch — 2026-11-18 (CI validation pending)

- Re-audited the existing Writer source and progress history. Serials 14.6 (Images), 15 (Layout), and 16 (References/Review/View) were already implemented; Serial 16 had passed Build #35. They were preserved rather than repeated.
- Passed the app's selected Bangla/English language setting into Writer and localized the Writer library shell, editor shell, ribbon tabs, common status labels and document menu.
- Added per-document Header and Footer metadata with `{page}` and `{pages}` placeholders. Writer PDF/print output now renders repeating headers, footers and dynamic page numbering.
- Added Save as DOCX using the existing `docx_creator` dependency. Export converts supported rich text/headings and Writer table blocks; image bytes are embedded rather than exporting private local file paths.
- Added DOCX export regression tests, missing-image safety test and PDF header/footer/page-number test.
- Replaced the stale Writer README that incorrectly said the module was only planned. It now records implemented functionality and explicitly documents outstanding format/fidelity boundaries.
- Relevant commits in this batch: `0fec434`, `bd5af56`, `10ed908`, `cb265eb`, `c876708`, `2f622d9`, `214d346`, `9fa34bc`, `d13bf09`, `931527d`, `c889f2f`, `5f71d0d`.
- [ ] Validate the integrated Writer batch with Flutter Analyze, all tests, Android release APK build and artifact upload. Do not mark this batch verified until all stages pass on the final source commit.
- [ ] Remaining product-level Writer gaps: native DOCX import into Quill, ODT import/export, full rich-content on-screen pagination, Word-grade DOCX fidelity for every Quill embed, native spell-check dictionary integration, font management/user font installation, and physical device/printer verification. The current Writer implementation must not be described as complete Microsoft Word parity.


## Latest Integrated Verification — 2026-11-18 (Build #310)

- [x] Repository confirmed active: `Digital24Online/OFFYNEXBD`, default branch `main`; separate repository creation is complete and must not be repeated.
- [x] Latest source commit: `7c028eb4cdb100b728be8420984f34d18172a66e` — Prepare OFFYNEXBD test release update 1.0.1.
- [x] App version: `1.0.1+3`.
- [x] Build #310 / run ID `44274169447` completed successfully on the latest source commit.
- [x] Flutter Analyze — SUCCESS.
- [x] Full automated test suite — SUCCESS.
- [x] Android NDK setup and Android release APK build — SUCCESS.
- [x] Signing-file cleanup and generated-source save — SUCCESS.
- [x] APK artifact upload — SUCCESS; artifact `OFFYNEXBD-Android-APK`, 51,135,413 bytes, created 2026-11-18 and not expired at verification.
- [x] The integrated Writer batch (Bangla/English localization, document Header/Footer metadata, dynamic PDF page numbering, DOCX export with embedded images, and associated regression tests) is validated by this successful latest-source Analyze/test/build workflow.
- [x] The current Sheets recovery/workbook test changes included in this source revision passed Analyze and the full automated test suite.
- [x] Native Android Document Scanner implementation and its included tests are present in the source revision that passed the full workflow.
- [ ] Physical Android device verification of scanner capture, OCR, PDF sharing, Writer editing/export and update installation remains outstanding; automated CI success is not a substitute for device testing.
- [ ] Writer product gaps listed above remain open (native DOCX import, ODT import/export, complete rich-content pagination and full Word-grade fidelity, spell-check dictionary integration, font management and physical printer verification).
- [ ] Continue the next planned product task from the current repository state; do not recreate the repository or redo verified work.


## Professional Design System rollout — 2026-11-18

- [x] Added shared OFFYNEXBD visual tokens and Material 3 theme in `lib/lib/theme/offynex_theme.dart`.
- [x] Redesigned the home dashboard with responsive module cards, refined branding, consistent color, spacing and typography in commit `50d127f7c5cf3b72243a35b24f61e123416267d2`.
- [x] CI Build #312 / run `44283498612`: Flutter Analyze passed, but full tests failed because the redesigned dashboard moved module cards below the automated test viewport and the visible hero tagline no longer matched the established test text. APK build was correctly skipped; do not treat Build #312 as release-ready.
- [x] Corrected dashboard breakpoints and restored the exact visible tagline expected by existing widget tests.
- [x] Redesigned Writer document library as a responsive document-card workspace with a professional empty state, while retaining existing import/export, create, rename, delete, open and local storage behavior.
- [x] Restyled Writer ribbon tabs, editor title surface, app canvas and status strip using the shared theme. Existing Quill controller, autosave, document model, toolbar actions, page layout, tables, images, PDF and DOCX workflows are retained.
- [ ] Validate the dashboard and Writer visual batch with Flutter Analyze, full automated tests, Android release APK build and artifact upload. Do not mark verified until the final source commit passes every CI stage.
- [ ] Continue shared design rollout to Sheets, Slides, PDF, Fonts, AI Assistant, Cloud, Forms, Scan and Database only after this batch passes CI.


- [x] Writer empty-state duplicate create action removed after CI #314 exposed a widget-test ambiguity; create remains available from the persistent New Document action.
- [x] Sheets UI refresh: shared OFFYNEX theme applied to Ribbon tabs/commands, formula bar, grid headers/selection, status area and worksheet tabs. Existing formulas, workbook data, XLSX/CSV import/export, PDF/print, sorting/filtering, formatting and multi-sheet actions are unchanged.
- [ ] Validate latest Writer + Sheets UI batch with Flutter Analyze, complete tests and Android release APK build before calling it verified.

- [x] CI #316 identified a Sheets status/worksheet-bar Container color+decoration assertion. Corrected by moving white surface color into BoxDecoration; Analyze had already passed, and full regression tests are being rerun. No test was removed or weakened.


- [x] Unified shared workspace shell styling for Slides, Fonts, AI Assistant, Cloud, Forms, Scan and Database: canvas, app bar, module identity panel, record cards, search field and primary action now use OFFYNEX theme tokens. Existing module-specific actions and local records are unchanged.
- [x] PDF-to-Document conversion screen uses the shared professional app shell and clean card surfaces. PDF/image selection, OCR conversion, Writer handoff and DOCX export logic remain unchanged.
- [ ] Run Analyze, all tests and Android release build for the expanded workspace/PDF visual batch before marking it verified.


## Writer Office Ribbon refinement — 2026-11-18
- [x] Applied classic green Microsoft Office-inspired tab bar and a compact icon-and-label ribbon to Writer while preserving existing editor actions and document workflows.
- [x] Build #320 (commit 251082b1341c9a654df9e67677c71080f24f964f) passed Flutter Analyze but failed an existing Writer Header/Footer widget test because the ribbon panel Container specified both color and decoration; the test could not complete its UI interaction.
- [x] Corrected the Container by moving its surface color into BoxDecoration and widened ribbon commands to improve Bangla label visibility. Existing tests were preserved unchanged.
- [ ] Re-run Analyze, all automated tests and Android APK build for the correction commit; do not call the Writer redesign verified until CI succeeds.
- [ ] Physical Android visual and interaction checks remain outstanding.


## Writer Editable Print Preview — implementation in progress (2026-11-18)

- [x] Rechecked the current main branch and confirmed the existing Print Preview was a read-only `PdfPreview`; the original Quill document editor remained separate.
- [x] Added an Edit action inside the Print Preview screen. It opens the same live Quill document controller, so text and existing table/image embeds can be edited without leaving the preview route.
- [x] Added Save and Preview actions. Saving writes through the existing document save queue before rebuilding the PDF preview, so edits are retained in the original Writer document.
- [ ] Validate Flutter Analyze, all automated tests, Android APK build and artifact upload on the final commit.
- [ ] Improve phone page-fit behavior after checking actual layout constraints; do not shrink the A4 page to unreadable size merely to show its full height.
- [ ] Physical phone and printer verification remains outstanding.


### Database damaged-row preservation safety — validation pending (2026-11-18)
- [x] Database row loading now validates the entire stored row collection before opening the editor: table collections, row IDs, row values maps, and text field values.
- [x] If any stored row is malformed, the original JSON is copied to a timestamped recovery key and the editor stops; it no longer silently filters malformed rows and overwrites the original database store.
- [x] Added widget regression tests for malformed table row collections and malformed field values, asserting that both the original data and recovery copy remain unchanged.
- [x] Build #328 / run `44304003563` on commit `84feaa34e1682c672324b5ba3f9010d2dddd7b42` passed Flutter Analyze, the complete automated test suite, Android release APK build and artifact upload.


## Database damaged-row preservation — Build #328 verified (2026-11-18)

- [x] Commit: `84feaa34e1682c672324b5ba3f9010d2dddd7b42` — Preserve damaged database rows before editing.
- [x] Build #328 / run ID `44304003563` completed successfully on this exact commit.
- [x] Flutter Analyze — SUCCESS; full automated test suite — SUCCESS; Android release APK build — SUCCESS; signing cleanup and APK upload — SUCCESS.
- [x] Regression tests confirm malformed row collections and malformed field values are copied to a recovery key, original stored JSON remains unchanged, and editing is stopped.
- [x] APK artifact: `OFFYNEXBD-Android-APK`, ID `14428305759`, size 51,174,989 bytes; expires 2026-11-25T12:35:52Z.
- [ ] Physical Android device validation remains outstanding; CI success does not replace real-device verification.



## Integrated Data Integrity and Import Safety Batch — 2026-11-18

- [x] Forms response archive validation: malformed or partially malformed response archives are copied to a recovery key; save, export and response viewing are blocked rather than silently dropping records. Build #331 / run `44308240635` completed successfully on commit `8c242979bcbd69fb0980e6cda2f01987ff0ae2a6`; Analyze, full tests, Android release APK and artifact upload passed. Artifact `OFFYNEXBD-Android-APK`, ID `14430310243`, size 51,198,289 bytes; expires 2026-11-25T13:00:25Z.
- [x] Writer library safety: malformed archive data now sets a write-block state; creating, importing, renaming, deleting and exporting are guarded so a recovery-only empty view cannot overwrite the original library. The shared store helper also refuses writes while blocked. Regression coverage verifies the original raw archive remains unchanged.
- [x] Sheets recovery safety: malformed workbook data is preserved as a recovery copy; the primary workbook is no longer replaced with a blank workbook, and editing is blocked until recovery. Regression test verifies the original raw workbook remains unchanged.
- [x] Workspace mutation safety: Slides, Fonts, AI Assistant, Cloud, Forms and Database record create/edit/import/delete operations now persist a candidate collection before changing in-memory state; failed persistence cannot leave a misleading changed UI state.
- [x] Sheets CSV import: rejects empty or larger-than-20-MB files, waits for pending saves, creates a full-workbook backup before replacement, and reports save failures rather than claiming success.
- [ ] Latest combined source validation: Build #334 / run `44310287107`, commit `43e63414b3d69758bef3b9e4c6dae34f3c5df2dd`. Flutter Analyze and the complete automated test suite passed; Android release APK build was still running at this checkpoint. Do not mark this batch release-verified until APK build, signing cleanup, source save and artifact upload complete.

### Product-level work still open (not to be marked complete)
- Writer: native DOCX import into Quill, ODT import/export, full rich-content pagination and fidelity, spell-check dictionary, font management, device/printer verification.
- Sheets: advanced Excel compatibility, charts, pivot tables, data validation, conditional formatting, ODS import/export, print-preview controls and large-workbook/device testing.
- Slides: full slide editor, PPTX import/export and slideshow rendering; current export is text-based PDF.
- PDF: scanned/malformed/encrypted edge cases, OCR accuracy and source-layout fidelity.
- Fonts: actual installable font library and system font management; current workspace is not a complete font manager.
- AI Assistant: secure backend/API integration; do not expose secrets in the client or simulate a live AI service.
- Cloud: production online authentication, sync and conflict resolution; current backup/restore is local only.
- Forms: online publishing, share links, remote response collection and access controls; current forms are local.
- Scan: physical Android camera, edge detection, OCR and PDF sharing verification; other-platform scanner parity.
- Database: advanced schema/query/relationship functionality and device-level performance/security validation.
- Cross-platform: iPhone, Windows and macOS build/interaction testing. Android CI does not verify these platforms.
- Physical printer and real-device validation remain outstanding across relevant modules.


## Integrated project-wide continuation — Build #341 verified and shared workspace corrections (2026-11-18)

- [x] Verified Build #341 / run `44314759299` against exact source commit `9c22acf9124eb6598d16449f83268531579ce99b`: Flutter Analyze, complete automated test suite, Android release APK, signing cleanup, generated-source save and artifact upload all succeeded. Artifact `OFFYNEXBD-Android-APK`, ID `14432326906`, size 51,198,591 bytes; expires 2026-11-25.
- [x] Re-audited the shared workspace paths used by Slides, Fonts, AI Assistant, Cloud, Forms, Scan and Database, plus the central local backup/restore flow.
- [x] Fixed a backup completeness defect: the workspace screen previously filtered preference values before calling the strict backup codec, which could silently omit an unsupported OFFYNEXBD preference. It now passes every OFFYNEXBD key to the codec, allowing the codec to reject unsupported values instead of exporting an incomplete backup.
- [x] Enabled module-scoped record export/import for Cloud and Scan as well as the previously supported record modules. Unknown module names remain rejected.
- [x] Added regression coverage that round-trips portable records for every record-based workspace module and retains rejection of unknown modules.
- [ ] Validate this follow-up batch with Flutter Analyze, the complete test suite, Android release APK build and artifact upload before marking it CI-verified.
- [ ] Product gaps remain open across Writer (native DOCX import, ODT, advanced pagination/fidelity, spell-check and font management), Sheets (charts, pivots, validation, conditional formatting, ODS and advanced Excel compatibility), Slides (real slide editor, PPTX import/export and slideshow), PDF (layout fidelity and difficult/encrypted/scanned files), Fonts (installable font management), AI (secure live backend), Cloud (online sync/auth/conflict resolution), Forms (online publishing and remote collection), Scan (real-device and cross-platform validation), and Database (advanced schema/query/relationships).
- [ ] Physical Android device, iPhone, Windows, macOS and printer validation remain separate from CI and have not been claimed complete.


## Coordinated cross-module resource and import/export hardening — source batch committed (2026-11-18)

- [x] Sheets workbook JSON: 20 MB import/export ceiling; existing legacy workbook migration remains intact.
- [x] Sheets formulas: 4,096-character and 2,048-token ceilings to reject pathological input.
- [x] PDF conversion: 50 MB source-file ceiling and 1,000-page ceiling.
- [x] Slides PDF export: 200-slide and 5 MB combined text ceilings.
- [x] Shared module record interchange: 10 MB import/export ceiling.
- [x] Writer document archive: 25 MB import/export ceiling.
- [x] Regression tests added for these boundaries; final test syntax correction included before final verification.
- [ ] GitHub Actions full Analyze, test suite, Android APK build and artifact upload remain pending for the final integrated source commit.
- [ ] These protections are not a claim of office-suite feature completion. PPTX/DOCX/ODT/ODS parity, chart/pivot features, full slide editor, production Cloud sync, live AI backend, online Forms, full font manager, advanced Database and physical/cross-platform checks remain outstanding.


## Build #345 analyzer correction — 2026-11-18

- [x] Build #345 reached Flutter Analyze; the only reported issue was an unnecessary string-interpolation brace in Slides PDF text-size calculation.
- [x] Removed the redundant brace without changing export behavior.
- [ ] Re-run Analyze, complete tests, Android release APK build and artifact upload on the corrected integrated commit.


## Build #346 test declaration correction — 2026-11-18

- [x] Build #346 / run `44318916415` on commit `3219c1913de92a137694e73559e875a8181bef99`: Flutter Analyze passed; test stage reported 106 passed and 3 failed; APK build/upload were skipped.
- [x] Root cause isolated to three newly extended test files: size-limit test declarations were accidentally nested inside preceding tests due to missing closing braces in Writer document codec, workspace record codec and Slides PDF export tests.
- [x] Corrected test declaration boundaries only; all assertions and cases are retained.
- [ ] Re-run Analyze, complete tests, Android APK build and artifact upload on this correction commit.


## Build #347 syntax correction — 2026-11-18

- [x] Build #347 / run `44319688458` on commit `cf0721a9f151c26d6302b605d2dd986b138890ae` failed at Flutter Analyze before tests could run.
- [x] Exact issue: the final size-limit test in each of `test/slides_pdf_export_test.dart`, `test/workspace_record_codec_test.dart` and `test/writer_document_codec_test.dart` was missing its closing `});`.
- [x] Restored the three test-block closures; no test or assertion was removed.
- [ ] Re-run Flutter Analyze, full automated tests, Android release APK build and artifact upload on the corrected commit.
- [ ] Do not mark the resource-hardening batch verified until all CI stages pass.


## Forms response dashboard search and filter — 2026-11-18 (CI pending)

- [x] Build #350 / run `44322462331` verified on exact commit `c2f4ded0b82b2b24a1a8cd6504b8afe2a52a96ed`: Flutter Analyze, full automated tests, Android APK build, signing cleanup, generated-source save and APK upload all passed.
- [x] Forms CSV export is present in that verified source; Bengali UTF-8 BOM, quoting/escaping and multi-form question separation are covered by tests. Existing JSON export is retained.
- [x] Added response-dashboard search across form title, question, answer and submission timestamp. The dashboard shows total response/form counts and a matching-result count without changing stored response data.
- [x] Added pure filtering regression tests for Bangla form titles, question labels, answers, date search, empty matches and blank search.
- [ ] Validate this dashboard batch with Flutter Analyze, all automated tests, Android release APK build and artifact upload on its final commit.
- [ ] Online Forms publishing, share links, remote response collection and access controls remain product-level work; local response search does not imply online Forms support.


## Database CSV interchange — integrated feature batch (2026-11-18)

- [x] Added schema-aware CSV export for offline Database table rows, including Bengali UTF-8 BOM and correct quoting for commas, double quotes and multiline cells.
- [x] Added CSV import that checks exact column order, rejects malformed quotes/row widths and appends rows without replacing existing data.
- [x] Import/export enforce a 10 MB file limit and a 100,000-row ceiling; the existing database JSON store and recovery path remain unchanged.
- [x] Added regression tests for Bengali round-trip, quoted/multiline cells, schema mismatch, malformed CSV and invalid rows.
- [ ] Flutter Analyze, complete automated tests, Android APK build and artifact upload must pass on this integrated commit before this batch is marked CI-verified.


## Scan workspace structural repair — Build #357 failure corrected (2026-11-18)

- [x] Build #357 / run `44332125755` on commit `d627f41bae991e4831db6c08370b451a28459911` failed at Flutter Analyze. The Scan UI patch had accidentally duplicated approximately 1,149 lines of the workspace screen, causing duplicate classes and cascading analyzer errors.
- [x] Restored the workspace screen from the last successful source baseline `46ccbad5303609dd1102e3c7d567d4e741d47b0c` and reapplied the Scan library changes as focused edits, preserving the previous Forms, Database and workspace features.
- [x] Scan PDFs are stored in the Scan workspace list even if OCR returns no text; share/delete actions operate on the saved PDF path; recognized text is also stored as an editable Writer document.
- [ ] Build #358 / run `44333893480` on commit `14bc74a78b2b2e986d493da986b11f03a6e873bc` must pass Flutter Analyze, all tests, Android APK build and artifact upload before this repair is CI-verified.
- [ ] Android physical camera/scanner behavior, PDF persistence after app restart, sharing, deletion and OCR remain unverified on a real device.


## Correction to Scan status after Build #358 (2026-11-18)

- [x] Build #358 / run `44333893480` also failed at Flutter Analyze. The duplicate workspace tail remained in the resulting file because the attempted replacement was not a safe, bounded edit.
- [x] Reverted the entire workspace screen to the exact last successful Build #355 version (`46ccbad5303609dd1102e3c7d567d4e741d47b0c`) in commit `cf0bb22b5b273eafa62c31d5b595dbaaa57d15f9`. This removes the faulty duplicate code and restores the previously verified Forms, Database, and other workspace functionality.
- [ ] Scan PDF library listing/share/delete enhancement is NOT present in the restored source and remains incomplete. Do not describe it as implemented until a clean focused patch passes CI.
- [ ] Build #359 / run `44334365915` validates the restored source; Analyze, full tests, APK build and upload are pending.


## Scan workspace focused repair — Build #363 verified (2026-11-18)

- [x] Final main commit: `efae8609c10912c485319bba4f4b61fd01105f6c`.
- [x] Build #363 / run `44336065714` completed with overall conclusion `success`.
- [x] Flutter Analyze passed; full automated tests passed; Android release APK build passed; signing-file cleanup passed; generated source save passed; Android APK artifact upload passed.
- [x] Static source verification on the exact main commit confirms Scan list visibility, saved PDF path persistence, PDF share handler, PDF delete handler and Scan list actions are present.
- [x] APK artifact: `OFFYNEXBD-Android-APK`, artifact ID `14441588470`, 51,264,578 bytes, SHA-256 `658772d794e635a57588d0aa727e518fc75b6e455dc0e3b5383f1e4b989fb1ea`, expires 2026-11-25 15:35:58 UTC.
- [ ] Real Android device checks are still required for camera permission, auto edge detection, multi-page capture, OCR accuracy, saved PDF persistence after app restart, share and delete behavior. CI success does not prove physical-device behavior.
- [ ] This verifies the Scan workspace repair only; it does not mean all OFFYNEXBD modules or all previously listed product gaps are complete.


## Integrated Sheets Find & Replace — source batch (2026-11-18)

- [x] Added literal Find & Replace across every worksheet, with optional case-sensitive matching and empty replacement support.
- [x] The operation preserves cell formatting and worksheet metadata, treats regex symbols and replacement dollar signs literally, and reports the number of replacements.
- [x] Added a Home ribbon command and Bangla/English dialog labels.
- [x] Added regression tests for multi-worksheet replacement, case sensitivity, formatting preservation, regex-safe literal matching and empty search rejection.
- [ ] Flutter Analyze, complete automated tests, Android release APK build and artifact upload are pending for this source commit.
- [ ] This batch does not close the remaining Sheets gaps: charts, pivot tables, data validation, conditional formatting, ODS, advanced Excel compatibility, freeze panes and large-workbook/device testing.


## Sheets Find & Replace formula safety — integrated correction (2026-11-18)

- [x] Find & Replace now excludes formula cells by default, preventing accidental formula corruption during ordinary text replacement.
- [x] Added an explicit “Include formulas” option for users who intentionally need formula text changed.
- [x] Added regression coverage for default formula protection and opt-in formula replacement across worksheet cells.
- [ ] Flutter Analyze, full tests, Android APK build and upload must pass on this correction commit before CI verification.


## Sheets Freeze Top Row — implementation batch (2026-11-18)

- [x] Added a View-ribbon Freeze Top Row / Unfreeze Top Row toggle for the active worksheet.
- [x] The first currently visible row remains pinned below the column headers while the remaining rows scroll; horizontal scrolling remains shared.
- [x] Freeze state is saved per worksheet and round-trips through the existing workbook format without changing its version; old and legacy workbooks default to unfrozen.
- [x] Added codec validation and regression tests for persistence, legacy defaults, invalid metadata and the ribbon toggle.
- [ ] Flutter Analyze, full automated tests, Android APK build and artifact upload are pending on this source batch.
- [ ] Physical-device scrolling and imported/exported XLSX freeze-pane compatibility remain to be validated; this feature currently applies to the OFFYNEXBD Sheets workspace view.


## Sheets formula and freeze-pane reliability batch (2026-11-18)

- [x] Added Excel-style numeric comparison operators: =, <>, >, <, >= and <=, with chained comparisons rejected safely.
- [x] Added numeric IF, AND, OR and NOT functions to the formula engine and formula ribbon picker; formula values remain numeric in this version.
- [x] Added regression coverage for comparisons, nested arithmetic, logical combinations and invalid argument/comparison syntax.
- [x] Corrected Freeze Top Row to pin physical worksheet row 1, rather than the first row after sorting/filtering; filtered/sorted row order remains view-only.
- [ ] Flutter Analyze, full tests, Android APK build and upload pending on this combined batch.
- [ ] Remaining Sheets work still includes charts, pivot tables, data validation, conditional formatting, ODS, advanced Excel fidelity and performance/device testing.


## Sheets data validation — integrated dropdown batch (2026-11-18)

- [x] Added per-cell dropdown list rules, persisted independently for every worksheet.
- [x] Added Data-tab rule editor and a formula-bar dropdown picker for the selected cell.
- [x] Manual cell edits and formula-bar commits now reject values outside the configured list; blank values remain allowed.
- [x] Clear-sheet and CSV replacement remove obsolete validation rules; row/column shrink is blocked if it would discard a rule.
- [x] Added bounded option parsing, duplicate/length checks, codec validation, persistence and widget regression tests.
- [ ] XLSX native data-validation import/export, CI Analyze/tests/APK and physical-device verification remain pending.


## Sheets interactive cell-write integrity — integrated correction (2026-11-18)

- [x] Cell editor, formula bar, dropdown selection and formula picker now share one guarded interactive write path.
- [x] Formula picker functions, including the direct PI() shortcut, cannot bypass an existing exact-value Dropdown Validation rule.
- [x] Rejected writes leave the stored cell value unchanged and display the same Bangla/English validation message; blank values remain allowed.
- [x] Added regression assertions for formula strings against dropdown options.
- [ ] Flutter Analyze, complete automated tests, Android APK build and artifact upload are pending for this integrated correction.
- [ ] Native XLSX data-validation import/export remains unsupported by the current mapping; not claimed complete.
- [ ] Charts, pivot tables, conditional formatting, named ranges, ODS import/export, advanced print setup, freeze columns/panes, large-workbook performance and physical-device validation remain open.


## Sheets XLSX dropdown-validation interoperability — integrated batch (2026-11-18)

- [x] XLSX import reads native fixed-list dropdown validations and expands each supported range into the worksheet's per-cell validation model.
- [x] Worksheet dimensions grow to include imported validation ranges, even when the validated cells contain no values.
- [x] XLSX export writes per-cell dropdown rules back as native Excel data-validation ranges, coalescing adjacent cells with identical options.
- [x] Multi-area ranges and absolute cell references are handled; unsupported non-list and formula/range-backed validations are rejected rather than silently discarded.
- [x] Import/export enforces the existing 1,000-row × 100-column grid and a 10,000-cell validation expansion ceiling.
- [x] Export/import explicitly rejects fixed-list options Excel cannot represent faithfully (commas, quotes, line breaks, or more than 255 joined characters).
- [x] Added regression coverage for multi-cell/multi-area import, unsupported rules, grid/expansion limits, grouped export and XLSX save/reopen round-trip.
- [ ] Flutter Analyze, full automated tests, Android release APK build and artifact upload must pass on the integrated commit before CI verification.
- [ ] Formula/range-backed dropdowns and non-list Excel validation types remain unsupported; they are rejected with an explicit import error, not silently dropped.


## Writer mobile page viewport and touch zoom — implementation batch (2026-11-18)

- [x] Added a shared, testable viewport scale calculator for Full Page, Page Width and Actual (100%) modes; layout recalculates when device/window dimensions change.
- [x] Added a mobile-visible zoom strip with zoom-out, zoom-in, slider, percentage, Full Page, Page Width and 100% controls.
- [x] Added two-finger pinch zoom and pan to the Writer page canvas using InteractiveViewer; pinch scale is committed to the per-document saved zoom setting while preserving pan translation.
- [x] Expanded the saved zoom range to 50%–300%; existing legacy zoom values remain readable and are safely clamped.
- [x] Kept the existing Quill Delta, table/image embeds, autosave, PDF generation and print-preview callbacks in place.
- [x] Added five viewport unit tests for phone Full Page fit, Page Width, 100% scale, zoom limits and invalid page dimensions.
- [ ] Flutter Analyze, complete automated test suite, Android release APK build and artifact upload must pass on the integrated commit before merge.
- [ ] This viewport change does not yet provide true rich-content pagination: the existing continuous Quill editor and estimated page backgrounds remain a limitation for exact page breaks around tables/images.
- [ ] DOCX import, ODT import/export, full-fidelity portable image packaging, advanced pagination, spellcheck and installable font management remain open Writer tasks.
- [ ] Physical Android pinch/scroll, small-screen and accessibility checks remain pending.


## Writer document format interchange — integrated implementation batch (2026-11-18)

- [x] Added bounded DOCX and ODT import (25 MB source, 60 MB expanded archive, 2,000 archive entries, 15 MB per image).
- [x] DOCX import maps paragraphs, common text formatting, headings, alignment, lists, editable Writer tables and embedded images into the existing Quill Delta/table/image model.
- [x] ODT import maps paragraphs, headings, common span styles, lists, editable tables and embedded images into the existing document model.
- [x] ODT export writes an OpenDocument ZIP package with text styles, headings, lists, editable tables, packaged images, page size/orientation/margins and header/footer content.
- [x] Added File ribbon commands for DOCX/ODT import and ODT export; imports create a new library document and leave the open source document unchanged.
- [x] Added three regression tests for DOCX formatting import, ODT text/style/table round-trip and unsupported/oversized file rejection.
- [ ] Flutter Analyze, complete tests, Android release APK and real-device checks are pending; do not claim full format fidelity before validation.
- [ ] Advanced automatic pagination, spellcheck and installable user-font management remain open Writer tasks.


## Writer interchange CI readiness — 2026-11-18

- [x] Enabled GitHub Actions pull-request validation for source, tests, dependencies and asset changes; the existing main-branch and manual triggers remain enabled.
- [x] ODT package now includes its document title metadata and lists the metadata file in the package manifest.
- [ ] Pull-request Analyze, full test suite and Android APK build have not yet reported a result; merge remains blocked until the run passes.


## Writer CI dependency-resolution correction — 2026-11-18

- Build #378 (run ID 44362647172) reached dependency resolution and failed before Analyze because pdf ^3.13.1 requires xml ^7.0.1 while Writer initially pinned xml ^6.5.0.
- [x] Updated the direct XML dependency to ^7.0.1 to satisfy the existing PDF package constraint.
- [ ] Re-run dependency resolution, Analyze, full tests and Android APK build on the corrected branch.


## Writer format-import integration correction — 2026-11-18

- Build #381 reached Flutter Analyze but failed because the first DOCX/ODT import/export method insertion was truncated at a raw filename regular expression, producing cascading Dart parser errors.
- [x] Replaced the entire import/export method region with complete, bounded methods; removed the fragile extension regular expression and used the selected file's extension/name fields.
- [ ] Re-run Analyze, all tests and Android APK build; no feature is considered verified until the full run passes.


## Writer source restoration and DOCX/ODT integration — 2026-11-18

- [x] Restored the complete Writer screen from the last intact mobile-viewport commit, preserving its ribbon, references, review, print preview, table/image editor, autosave and page controls.
- [x] Reinserted DOCX/ODT import and ODT export as complete class methods at the correct scope; imports create a separate document and preserve the current one.
- [x] Re-added File ribbon commands and Bangla/English labels.
- [ ] Analyze, tests and Android APK build must pass before the Writer format changes are merged.


## Writer ZIP encoder API compatibility — 2026-11-18

- [x] Archive 4.x renamed ZIP encoding from `encode` to `encodeBytes`; corrected the ODT exporter and its DOCX fixture test to use the current API.
- [ ] Re-run Analyze and tests to catch any further API mismatches before building the Android APK.


## Writer ODT package ordering and import metadata — 2026-11-18

- [x] Corrected ODT package assembly so the uncompressed `mimetype` entry is the first ZIP member, as required by the OpenDocument package format; image files are now queued and appended after it.
- [x] Corrected PlatformFile size checking to use the repository-supported lengthSync()/length() methods.
- [x] Replaced all unresolved UI interpolation placeholders with explicit Dart string/path operations.
- [x] Added a regression assertion that ODT `mimetype` is the first archive entry.
- [ ] Analyze, tests and Android APK build remain pending for the corrected commit.


## Writer Analyze cleanup — 2026-11-18

- Build #385 installed dependencies successfully, then Analyze identified a nullable PlatformFile length, an async BuildContext lint, string-composition lints and a deprecated Matrix4.translate call.
- [x] Added a zero fallback for nullable file length, separated the mounted guard, converted string composition to interpolation and replaced deprecated matrix translation with translateByDouble.
- [x] Removed the remaining unnecessary interpolation braces in ODT image names.
- [ ] Re-run Analyze, full tests and Android APK build on the corrected commit.


## Writer viewport Matrix4 API correction — 2026-11-18

- Build #386 reduced Analyze findings to one Matrix4 API signature mismatch: translateByDouble requires x, y, z and w.
- [x] Added the homogeneous w=1 argument; no other Analyze errors or lints were reported in Build #386.
- [ ] Re-run Analyze, tests and Android APK build.


## Writer final Analyze lint correction — 2026-11-18

- Build #387 narrowed Analyze findings to two informational lints: a missing mounted guard after the asynchronous file-size read, and unnecessary interpolation braces in the ODT filename.
- [x] Added the post-await mounted guard and simplified the filename interpolation.
- [ ] Re-run Analyze, tests and Android APK build.


## Writer document import title test correction — 2026-11-18

- Build #388: Flutter Analyze SUCCESS; 150 tests passed and one DOCX import test failed because the service retained the source extension in the imported title.
- [x] DOCX/ODT import title normalization now removes only the supported .docx/.odt suffix and preserves other periods in the document title.
- [ ] Re-run all tests and Android APK build.


## Writer CI artifact publication repair — 2026-11-18

- Build #389: Flutter Analyze SUCCESS; all 151 tests SUCCESS; Android Release APK compiled successfully (108.0 MB).
- The workflow then failed in "Save Generated Source" because GitHub Actions checked out a detached HEAD and the step used a bare `git push`; this caused the APK upload step to be skipped.
- [x] Updated the source-save step to push explicitly to the triggering branch (`HEAD:${GITHUB_REF_NAME}`) and skip source pushes on pull-request runs.
- [ ] Re-run workflow to verify artifact upload and final job success.
- [ ] Physical Android device validation and complete Writer parity checks remain open.


## Writer Interchange Fidelity Batch — 2026-11-19

- Added safe external hyperlink preservation to DOCX import by resolving external relationship targets and mapping supported HTTP, HTTPS and mailto links into Quill link attributes.
- Added ODT hyperlink import/export through standard text hyperlink elements.
- Link targets are restricted to safe supported schemes; unsupported, malformed, oversized and non-web schemes are discarded rather than made clickable.
- Added DOCX and ODT hyperlink regression coverage alongside the existing paragraph, formatting, table and package checks.
- This batch does not claim complete DOCX/ODT fidelity: headers/footers and section/page setup import, numbering fidelity, merged tables, floating images, advanced styles, comments/track changes and real-world round-trip compatibility remain open.
- Build #390 (run ID 44367606027; commit 08ec234f733c4e537859233f6b72319dfb05d3c8) verified Analyze, 151 automated tests, Android Release APK build and APK artifact upload successfully. Artifact ID 14457907066; expires 2026-11-25. Physical Android gesture, editing and printer testing remain pending.


### Writer hyperlink batch CI correction — 2026-11-19
- CI run #394 identified two Dart analyzer style diagnostics in the new DOCX/ODT hyperlink map literals. Replaced nullable checks with null-check patterns; no functional behavior change.
- Hyperlink import/export test coverage remains in the same Writer interchange batch. CI must be rerun and pass before considering this batch verified.


### Writer ODT inline-format fidelity — 2026-11-19
- ODT style import/export now covers strike-through, foreground/background colors, font size (pt/px normalization), and serif/sans-serif font family in addition to bold, italic and underline.
- ODT export generates named inline styles from validated Quill attributes instead of dropping those formats.
- Added ODT round-trip assertions for all newly supported inline attributes.
- This remains a standards-interoperability implementation, not a claim of pixel-perfect fidelity across every office suite. Page layout/header/footer import, advanced numbering, complex table merges and floating objects remain to be verified/implemented.


### Writer CI lint follow-up — 2026-11-19
- Applied the null-check pattern consistently to both DOCX and ODT hyperlink attribute maps after CI surfaced the second instance.
- The ODT inline-style enhancement is queued for full analyzer, regression-test and Android build validation.


### Writer page setup and header/footer import — 2026-11-19
- DOCX section properties now import common paper sizes/orientation and page margins from Word twips.
- DOCX default header/footer parts are resolved through package relationships and their text is imported.
- ODT page dimensions/orientation/margins and master-page header/footer text are read from styles.xml.
- Imported page layout and header/footer are now applied to the new Writer document instead of silently resetting to A4 defaults/empty header-footer.
- Added round-trip/import assertions for DOCX and ODT page setup and header/footer.
- Limitations remain for section-specific layouts, multiple headers/footers, first/even page variants, complex fields/page-number fields, and exact pagination.


---

## New Chat Handoff — Verified checkpoint 2026-11-19

### Mandatory continuation rules
- Continue the existing OFFYNEXBD project; do not restart, scaffold a duplicate app, or ask the user to repeat prior requirements.
- User wants related tasks handled in coherent batches, not one tiny task per turn. Avoid repetitive progress dialogue; perform repository inspection, implementation, tests, and CI verification before reporting.
- Use simple Bangla for user-facing communication. Do not ask the user to upload files/images or write code.
- Do not claim a feature is complete merely because a screen, menu, or source file exists. Completion requires implementation plus appropriate tests and validation.
- Do not claim physical Android/printer validation based on CI.
- Keep OFFYNEXBD separate from Digital 24 Online and INAB BD.
- Writer is the active priority; do not move to another module until Writer's software work is complete and remaining device-only checks are explicitly identified.

### Repository and active work
- Repository: https://github.com/Digital24Online/OFFYNEXBD
- Active branch: `work/writer-mobile-page-viewport`
- Active PR: https://github.com/Digital24Online/OFFYNEXBD/pull/3
- Branch head at checkpoint: `160351fd365c18a94688b365cd621c8f000ee6bb`
- Main branch remains separate; do not assume the active PR is merged.

### Latest verified Android CI
- Workflow run #400, run ID `44381024091`.
- Commit: `160351fd365c18a94688b365cd621c8f000ee6bb`.
- Flutter Analyze: SUCCESS.
- Automated tests: SUCCESS.
- Android Release APK build: SUCCESS.
- APK artifact upload: SUCCESS.
- Artifact: `OFFYNEXBD-Android-APK`, artifact ID `14464681374`, size 51,491,506 bytes; expires 2026-11-25.
- Run: https://github.com/Digital24Online/OFFYNEXBD/actions/runs/44381024091
- APK artifact success does not establish real-device gesture, printer, or full office-suite compatibility.

### Latest Writer implementation checkpoint
- Mobile page viewport controls include Fit Page, Fit Width, 100% and pinch-zoom handling.
- DOCX/ODT import reads common page size, orientation, margins and default header/footer text.
- ODT import/export supports bold, italic, underline, strike-through, foreground/background color, font size, font family and hyperlinks.
- DOCX/ODT hyperlink import/export supports safe HTTP, HTTPS and mailto targets.
- Regression tests cover the supported import/export metadata and formatting.
- CI run #400 verifies Analyze, tests, APK build and upload for this checkpoint.

### Writer remaining work — do not mark complete yet
1. True document pagination and accurate page-break behavior.
2. Advanced DOCX/ODT fidelity: complex tables, merged cells, floating images, numbering/lists, paragraph styles and multiple sections.
3. Section-specific, first/even-page headers and footers; fields and page-number fields.
4. Confirm and extend DOCX export of page layout, headers and footers.
5. Spellcheck, including Bangla.
6. Font management/import and Bangla shaping/ligature tests.
7. Large-document performance, crash recovery and robust backup/restore with portable embedded images.
8. Complete Bangla/English UI localization and responsive mobile ribbon audit.
9. Expand widget tests for zoom, pinch, scrolling, editing and page display.
10. Android physical-device testing and printer/Print Preview integration checks.

### Other modules — incomplete
- Sheets: formula/grid foundation, lazy rendering, cell editing/persistence, find/replace, freeze top row and dropdown validation work exist. Still needs charts, pivot tables, conditional formatting, broader Excel fidelity, ODS, advanced print setup, large-workbook and device tests.
- Slides, PDF, Fonts, AI, Cloud, Forms, Scan and Database are only initial/partial implementations; none should be represented as complete office-grade modules.
- Production authentication/backend, online sync, shared cloud services, security architecture and cross-platform release validation remain open.

### Next batch to execute
1. Inspect Writer DOCX export service and ensure page layout/header/footer export is present and tested.
2. Audit portable image packaging in Writer backup/restore and document import/export.
3. Fix font-family classification so sans-serif is not misclassified as serif.
4. Complete Bangla/English localization audit for Writer ribbons and controls.
5. Add/extend automated tests for the above as one coherent batch.
6. Update this progress file, run Analyze + full tests + Android Release build + artifact upload, and only then report verified status.
7. Keep device-only checks clearly separated from CI-verified work.

### New-chat continuation prompt
“OFFYNEXBD MASTER PROJECT চালু করো। GitHub-এর OFFYNEXBD_MASTER_PROGRESS.md-এর সর্বশেষ ‘New Chat Handoff’ এবং active PR #3/branch-এর বর্তমান অবস্থা পড়ে ঠিক সেখান থেকে কাজ চালাও। আগের কোনো কাজ পুনরায় শুরু বা আমাকে আবার নির্দেশনা দিতে বলবে না। Writer-এর বাকি কাজগুলো একসঙ্গে অডিট, বাস্তবায়ন, পরীক্ষা ও CI যাচাই করো। সহজ বাংলায় কথা বলবে; কাজ যাচাই না করে সম্পন্ন বলবে না।”


---

## Writer Reliability Batch — DOCX export, portable backup, fonts and localization (2026-11-19)

- [x] DOCX export now receives the current page size, orientation, four margins, and header/footer text from the active Writer document.
- [x] DOCX package writer adds Word section page dimensions/margins and separate header/footer parts with relationships and content-type declarations.
- [x] Added archive-level regression coverage for A5 landscape dimensions, margins, and exported header/footer parts.
- [x] Fixed DOCX/ODT font family detection: sans-serif is checked before generic serif matching, preventing the substring collision in `sans-serif`.
- [x] Added DOCX and ODT regression tests for sans-serif and serif classification.
- [x] Added a portable `.offynex` Writer backup format that packages referenced images with the document library and restores image files to the destination app storage.
- [x] Writer backup import retains legacy JSON import compatibility; new backup export uses the portable archive format.
- [x] Localized the Writer View ribbon controls for Bangla and English.
- [x] Corrected relationship ID allocation in DOCX package post-processing to avoid collisions with existing image relationships.
- [x] Added a 60 MB expanded-archive safety bound for portable Writer backup import/export, restricted image packaging to the app's Writer image directory, and aligned the screen import limit with the 25 MB archive limit.
- [x] DOCX section replacement now handles both existing paired and self-closing section-property XML forms.
- [ ] Run Flutter Analyze, complete automated tests, Android Release APK build and artifact upload on this batch.
- [ ] Real Microsoft Word / LibreOffice opening and print output must still be checked; CI archive tests do not replace external office application testing.
- [ ] Remaining Writer gaps: true live pagination, complex DOCX/ODT fidelity, spellcheck, full font management, comprehensive ribbon localization, large-document performance and Android physical-device/printing validation.

- CI trigger note (2026-11-19): source commit `e5e5f33f4691fbe3a326579f47ae61dc07567ac6` is the current Writer implementation checkpoint; run Analyze, all tests, Android release build and artifact upload against the latest PR head before considering this batch verified.

- Latest source branch head at 2026-11-19 checkpoint: `53f9cca97fbb4c7580a4275163fae8229248beab` (Writer backup path guard and CI-trigger marker).
- Current PR #3 still points to this branch. Build #401 (`44383179935`) analyzed and tested commit `3a92f365db04f4e1cc31c177ad1f2fc6dcd283f4`, which predates the Writer reliability batch; Android APK build is still in progress. No CI result is yet available for the current source head, so do not mark this batch verified.


## Integrated Portable Backup — All Modules, Writer Assets and Scan PDFs (2026-11-19)

- [x] Replaced Cloud workspace's primary backup export with a portable `.offynex` ZIP archive containing all supported `offynex_*` preferences used by Writer, Sheets and the other module workspaces.
- [x] Writer embedded image files are packaged from the app-managed `offynexbd_images` directory and their paths are rewritten in the backup manifest.
- [x] Scan PDF files are packaged from the app-managed `OFFYNEXBD/Scans` directory; Scan workspace records and Writer references are rewritten and restored to new device-local paths.
- [x] Legacy JSON backup import and manual JSON copy/paste restore remain supported.
- [x] Import validates the app-specific manifest, archive size/file count/expanded size, asset paths and managed storage roots; extraction is rolled back if restore preparation fails.
- [x] Added regression tests for Writer image + Scan PDF cross-device restoration, unrelated local-path rejection and invalid archive rejection.
- [ ] Current source branch CI Analyze/tests/Android APK/artifact verification is pending.
- [ ] This is portable offline backup/restore, not online Cloud Sync. Authentication, remote storage, encryption-at-rest, sharing and conflict resolution remain incomplete.

- CI correction note: Build #402 (run ID 44383735233, source commit `c411f9b8aa226fd105558cde4da28488a222bcb7`) failed at Analyze because of two DOCX string-style infos, one missing mounted guard after an async Writer import, and one unused test import. These findings are being corrected in the integrated batch; no APK was produced by that run.

- Build #405 (run ID 44385365644, source commit `5cedf1b9f27504410c3ba675fb28228d005a0169`) — Analyze SUCCESS; tests 157 passed / 1 failed. The failing regression exposed that the ODT font-family branch still used the old substring check even though the DOCX helper was fixed. Correcting ODT to use the shared sans-first classifier; APK build was skipped because tests failed.
- Portable backup export/import size accounting now applies the same 100 MB expanded limit including the manifest, and asset extensions are constrained to their matching folder type.

---

## Writer integrated audit follow-up — 2026-11-19

- [x] Audited the current Writer mobile viewport implementation: Full Page, Page Width, Actual 100%, slider zoom and pinch/pan controls are present. The page background count is still estimated from plain-text height; this is not true rich-content pagination and remains open.
- [x] Audited DOCX export page setup/header/footer generation and the archive-level regression test for page size, margins, and header/footer parts.
- [x] Audited portable Writer image backup/restore: app-managed image-root checks, missing-image rejection, archive limits, embedded image packaging and restore-to-new-path test are present.
- [x] Corrected DOCX nested-list import to store Quill indent as a numeric level and aligned its regression assertion.
- [x] Corrected the DOCX nested-list export fixture to use actual newline characters rather than literal backslash-n text, so the test exercises separate list paragraphs.
- [ ] Run Flutter Analyze, full tests, Android release build and artifact upload against the latest branch head; no fresh CI verification is claimed for these latest commits yet.
- [ ] True rich-content pagination, complex DOCX/ODT fidelity, section-specific/first/even headers and fields, Bangla spellcheck, full font management/shaping, comprehensive localization, large-document stress/recovery and physical Android/printer validation remain open.

---

## Branding and App Info work — 2026-11-19

- [x] Confirmed the user's selected logo is Option 2 (Productivity), featuring the document, four productivity tiles and white orbit/swoosh with the tagline “Work Smart, Be Productive”.
- [x] Replaced the previous generic placeholder SVG with an Option 2-inspired OFFYNEXBD brand mark used by the Home app bar and App Info.
- [x] Added an App Info entry point on the Home app bar; creator attribution is inside App Info, not a separate About menu.
- [x] Added the creator attribution content: MD PIYARUL ISLAM; Founder & Original Creator; Rajshahi, Bangladesh; creator statement; “Work Smart, Be Productive”; © 2026 OFFYNEXBD. All Rights Reserved.
- [x] Embedded the selected founder portrait in the App Info screen source to avoid a missing external asset dependency.
- [x] Added an Android vector launcher icon and updated the Android manifest to use it instead of the old mipmap icon.
- [x] Updated the Android launch background to show OFFYNEXBD branding.
- [x] Added CI generation of the same approved logo into Android, iOS, Windows and macOS launcher icon resources using `flutter_launcher_icons`; CI creates a 1024px PNG from the checked-in SVG before icon generation. Cross-platform builds and rendered icon appearance still require verification.
- [x] Added an App Info widget regression test for creator attribution and founder portrait rendering; CI must pass it before verification is complete.
- [ ] Latest branding changes add a CI step to rasterize the SVG and generate platform launcher icons, then run Analyze, tests and Android APK upload; the latest run is pending verification.
- Note: the in-app creator statement is an attribution record; it is not, by itself, a legal certificate of ownership. GitHub commit history and release records remain outside the app as requested.

- Added `test/app_info_screen_test.dart` to check the creator statement, name, city, copyright and image decode fallback.
- The app icon generation workflow uses the same approved Option 2 SVG as the single source of truth; Android splash uses the matching vector identity.

## Writer portable-image backup security follow-up — 2026-11-19

- Hardened Writer backup export path validation: image files are now resolved through filesystem symbolic links and must resolve inside the app-managed Writer image directory. A symlink pointing outside that directory is rejected.
- Made Writer backup image extraction transactional: if a later referenced image is missing/invalid or extraction otherwise fails, files extracted earlier in that import attempt are deleted on a best-effort basis while the original import error is preserved.
- Added regression tests for symlink escape rejection and cleanup after a partially failed import.
- [ ] Flutter Analyze, full tests, Android Release APK build, signing verification and artifact upload are pending for this security follow-up.
- Build #447 (run ID 44485996198; commit 6238248dd4dcaeced9418e39a51c0f336694d005) passed Analyze and the full test step, but the workflow was **cancelled during Android APK build**. Signature verification and APK upload were skipped; no new installable artifact was produced by #447.
- Writer still remains incomplete: true rich-content pagination, complex DOCX/ODT layout fidelity, advanced section/header/footer fields, Bangla spellcheck, user font management, large-document stress/recovery, full ribbon localization and physical Android/printer validation are not yet verified.


## CI verification and direct APK delivery correction — 2026-11-19

- Build #456 (run ID `44492934813`, PR #3 head `6ad999906aebf50131d641c998f3cd7d9553b210`) completed successfully: Flutter Analyze SUCCESS; all 170 automated tests passed; Android release APK build SUCCESS; APK signing fingerprint and package metadata verification SUCCESS; download package validation and artifact upload SUCCESS.
- Verified package ID: `com.offynexbd.offynexbd`; signing certificate SHA-256 matches the previously installed app certificate; generated APK size is approximately 104 MB.
- The user's Android file manager repeatedly reports “Couldn't extract file. Error unknown” for the 51 MB compressed Actions artifact. The artifact itself uploaded successfully; extraction is a delivery/usability failure, not a Flutter build failure.
- Added a main-branch-only GitHub Release asset publishing step so future validated main builds provide a directly downloadable `app-release.apk` (plus SHA-256 file), avoiding the need to extract the Actions artifact ZIP. This step must pass on the first main-branch release build before a direct APK link is offered.
- The DOCX page layout/header/footer export, sans-serif font classification, portable Writer image backup/restore, and View ribbon localization changes are included in the source verified by Build #456 and its 170 passing tests.
- Still open and not claimed complete: true rich-content pagination; advanced DOCX/ODT fidelity (merged/complex tables, floating images, section-specific headers/footers and fields); Bangla spellcheck; user font management; full ribbon localization; large-document performance/recovery; Android physical-device and printer/Word/LibreOffice visual acceptance.


## Latest chat continuation — Writer larger page and compact ribbon (2026-11-19)

- User reconfirmed the approved Writer design: retain the previously shown compact desktop-style ribbon and make the white document page larger; keep the zoom controls and status bar.
- User explicitly requested that all remaining work be audited, implemented and tested together, not as repeated one-at-a-time tasks.
- User reaffirmed the existing GitHub Actions Artifact ZIP delivery method. Do not switch to GitHub Releases/direct APK publishing. Preserve the installed app update identity and signing certificate.
- Latest completed baseline CI: Build #459, run ID `44507489031`, commit `91497af50dfd88442ea43dc974f23d083eb02b22`; Analyze, tests, Android release APK, signature/package validation and `OFFYNEXBD-Android-APK` artifact upload all succeeded. Artifact ID `14519534438`, expires 2026-12-03.
- New UI batch changes on this branch:
  - Reduced Writer ribbon action tiles from 96x72 to 84x56 and tightened Home ribbon padding/spacing.
  - Changed the secondary Quill toolbar to a single-row display to reduce vertical space used by controls.
  - Increased viewport usable width from viewport minus 24 px to viewport minus 8 px so the document page occupies more of the phone screen.
  - Updated viewport regression expectations for the wider Full Page and Page Width fit.
  - Added Bangla labels for Page Color, page color choices, Page Border, revision capture, custom size and common text formatting tooltips.
- These new changes are committed but are NOT yet verified by CI. Trigger and inspect a fresh PR workflow run against the latest branch head before calling them complete.
- Still open: true rich-content pagination/page breaks; advanced DOCX/ODT fidelity and section-specific headers/footers/fields; Bangla spellcheck; user font import/management and Bangla shaping validation; full dialog/control localization; large-document stress/recovery; expanded widget tests for editing/scroll/pinch; real Android device and physical printer/Word/LibreOffice acceptance.
- Keep the previously selected Option 2 logo, App Info creator attribution and portrait work intact. Do not add GitHub work history or release records inside App Info.


---

## Writer UI localization continuation — 2026-11-19

- [x] Expanded the Writer translation dictionary for page size, orientation, page margins, margin presets, custom margin fields, reset, and common review/document dialog actions.
- [x] Applied language-aware labels to the Layout ribbon and its margin menu; stored page-size/orientation/margin values remain unchanged for document compatibility.
- [x] Localized the custom margins dialog controls and the existing Writer review/document dialogs that use the shared label helper.
- [x] Added a widget regression test covering the Layout ribbon in Bangla and English.
- [ ] CI Analyze, full automated tests, Android Release APK build, signing validation and artifact upload must pass on the final latest branch head. Build #472 succeeded for its earlier Slides-preview commit; it does not verify these later Writer changes.
- [ ] Writer still requires further completion work: true rich-content pagination/page breaks; complex DOCX/ODT fidelity and section-specific headers/footers/fields; Bangla spellcheck; user font import/management and glyph-shaping checks; full localization of remaining validation/error messages; large-document stress/recovery; physical Android/printer and Word/LibreOffice acceptance.
- [ ] Do not call Writer complete until the remaining items above are implemented or explicitly scoped as platform-dependent, tested, and the final CI run is successful.


### Writer localization + View controls follow-up — 2026-11-19

- [x] Extended Bangla/English localization to the Writer library import/export/rename/delete dialogs and common editor fields.
- [x] Added a View ribbon widget test for Full Page, Page Width, zoom control presence and the interactive pinch/pan canvas.
- [x] Fixed the Symbols ribbon chip after converting its label to a runtime localized string.
- [ ] Latest source/test checkpoint: `f324340b7b3d9f1dab053f7bdee5f7187ea7bad4` (includes test commit `bcc24ce00021939af34d2beb65d2aad67abfa95e`). GitHub Actions Build #479 (run ID `44519427002`) is running against the latest source checkpoint; Analyze, full tests, Android release APK, signing verification and artifact upload are not yet confirmed.
- [ ] The new tests do not replace physical-device pinch/scroll acceptance. True rich-content pagination, advanced DOCX/ODT layout fidelity, spellcheck, full font manager, remaining message localization, large-document recovery and external Word/LibreOffice print verification remain open.


## Writer DOCX Title Fidelity Correction — 2026-11-19

- Prevented the DOCX exporter from adding a second visible document title when the first body paragraph already matches the Writer document title.
- Retained the automatic title heading when the body begins with different content, and when the document body is empty.
- Added regression tests for both cases. This is a targeted export-fidelity correction; it does not imply complete DOCX/Word compatibility.
- Verification: pending the next GitHub Actions Analyze, automated test and Android release run.

 
## Writer PDF title fidelity correction — 2026-11-19

- PDF export avoids adding a duplicate title when the first body paragraph already matches the document title.
- The metadata title remains visible when the body starts with different content; blank titles are not emitted as empty headings.
- Added PDF text-extraction regression tests for both cases.
- CI verification is pending; this correction is not complete until Analyze, full tests, Android release build, signature checks and artifact upload succeed.


## Writer PDF paragraph and list fidelity — 2026-11-19

- PDF export now renders Quill bullet and ordered-list markers, keeps ordered numbering within a consecutive list, and applies bounded indentation levels.
- Existing inline text styles and paragraph alignment remain intact; this change is limited to list markers and bounded indentation.
- Added PDF text-extraction regression coverage for bullet and numbered list output, including a nested indentation level.
- This is a focused PDF fidelity improvement; automatic rich-content page flow, full Word/ODT layout parity and physical print validation remain open.
- Verification: awaiting the next GitHub Actions Analyze, full test suite, Android release build, signing/package checks and artifact upload.


## Writer page fields and final localization pass — 2026-11-19

- Added live Microsoft Word PAGE and NUMPAGES fields to DOCX headers/footers when users enter the existing `{page}` and `{pages}` placeholders; surrounding text remains editable.
- Expanded DOCX export regression coverage to verify both fields in both header and footer parts.
- Localized remaining high-visibility Writer feedback and dialog text in Bangla/English: document statistics, margin validation, hyperlink selection/URL validation, image import outcomes, and Print Preview save errors.
- This does not yet implement section-specific/first/even-page headers or Writer's on-screen page-number field rendering. Analyze, full tests and Android release artifact verification are pending.


## Writer page-break persistence correction — 2026-11-19

- Fixed the Writer document codec allow-list so the existing `offynexbd-writer-page-break` Quill embed is accepted and preserved during library validation, portable backup encoding, and restore decoding.
- Added regression tests for a Bangla document containing a page break and for rejecting malformed page-break payloads.
- This fixes persistence/backup compatibility for explicit page breaks only. It does **not** implement automatic rich-content pagination, page-flow layout for images/tables, or section-specific page formatting.
- Build #495 (run ID `44540926439`) completed successfully on the previous checkpoint: Analyze, full configured test suite, Android release APK, signature/package validation, and artifact upload all succeeded.
- The page-break codec correction and its regression tests are new and require a fresh full CI run before verification.

---

## New Chat Handoff — 2026-11-19 (Writer / PR #3)

### Latest conversation decisions
- User reconfirmed that the Writer page should appear larger on the phone while retaining the compact desktop-style ribbon, zoom controls and status bar.
- User requires all remaining Writer tasks to be audited, implemented, tested and CI-verified as one integrated effort; do not return to one-change-at-a-time patching or claim completion from partial work.
- Keep the current GitHub Actions artifact ZIP delivery flow. Do not switch to GitHub Releases/direct APK links.
- Preserve the existing app ID and signing certificate. Do not merge PR #3 without the user's explicit approval.
- User expects work to continue from the latest branch state without asking them to repeat prior decisions.

### PR #3 latest verified checkpoint
- Repository: `Digital24Online/OFFYNEXBD`
- PR: #3, still OPEN and not merged.
- Head branch: `work/writer-mobile-page-viewport`
- Verified head commit before this handoff update: `4de36f6c9b06d943988bbde03c6e10c57b735e52`
- Build #502 / run ID `44545249771` completed SUCCESS on that exact commit.
- Flutter Analyze: SUCCESS — “No issues found”.
- Full automated test suite: **188 tests passed**.
- Android release APK: SUCCESS (built APK 108.7 MB).
- APK signature verified against the existing certificate SHA-256: `7a132720dbf3c991e75f530eb095fafa6ad9ccbbe8449283b005eb9367268677`.
- Package metadata validation and Actions artifact upload: SUCCESS.
- Artifact: `OFFYNEXBD-Android-APK`, ID `14541611392`, 51,809,876 bytes; expires 2026-12-03 14:42:09 UTC.
- Artifact ZIP SHA-256: `40a277750cedf449dda8f76995286ecd77b594bbe3bf9bd792d5a8747c1a8d6d`.
- APK SHA-256 from build log: `11f6bac0f92fa0588887801b6671691b5488b93f65bc9d2f35c6c50dd56d56fe`.

### Writer implementation confirmed on this branch
- Responsive Full Page, Page Width and Actual 100% viewport calculations.
- Zoom slider, percentage, zoom-in/out, fit controls and pinch/pan interaction.
- Compact ribbon spacing and larger usable page width.
- Explicit page-break embed persistence through the Writer document codec and portable backup.
- DOCX/ODT import/export foundations, Writer PDF export, Bengali font embedding/shaping work, headers/footers, PAGE/NUMPAGES DOCX fields, and localization improvements.
- Rich-content metrics estimate text, images, tables and explicit page breaks for a visual page-count estimate.

### Remaining Writer gaps — do not mark complete
- The current editor still uses one continuous QuillEditor inside painted page rectangles. `WriterContentMetrics` estimates page count; it does **not** provide true Word-like rich-content pagination or guarantee that images, tables and text flow across page boundaries with per-page margins.
- DOCX import currently reduces tables to plain text grids; merged cells, rich cell formatting, floating objects, and complex table layout are not preserved.
- DOCX/ODT import/export still needs section-specific, first-page and even-page headers/footers, richer section breaks and dynamic-field fidelity.
- ODT export currently uses one default master page; section-specific variants and advanced fields remain incomplete.
- Bangla spellcheck has not been proven against a real dictionary/engine.
- User font import/management and broad OpenType shaping/fallback validation remain incomplete.
- Remaining ribbon/dialog/error localization, long-document stress/recovery, and expanded editing/scroll/pinch tests remain open.
- Real Android-device interaction, Bangla PDF visual inspection, physical printer, and Word/LibreOffice interoperability checks remain outside CI and unverified.

### Next continuation actions
1. Continue a consolidated Writer source audit on the current PR head; preserve all existing Delta, table/image embeds, autosave, backup, page layout, review, citation and export behavior.
2. Implement only genuine supported behavior; do not disguise estimated pagination or flattened format import as full compatibility.
3. Add regression tests for each integrated correction and run Analyze, the complete test suite, Android release build, signature/package verification and Actions artifact upload on the final head.
4. Update this handoff with the exact new commit and CI evidence.
5. Keep PR #3 open until the user explicitly approves merging.

## Writer Master Requirements Contract — 2026-11-19

- Added `WRITER_MASTER_REQUIREMENTS.md` as the consolidated, binding A–Z Writer requirements and acceptance contract. It captures the user's requested desktop-style ribbon, mobile page viewport/zoom, true multi-page flow, rich text/tables/images, DOCX/ODT/PDF fidelity, Bangla fonts/spellcheck, storage/recovery, localization, accessibility, preservation rules and mandatory verification gates.
- The contract is a requirements baseline, **not** a claim that all features are implemented. In particular, current painted-page/continuous-Quill layout remains estimated pagination, not true page-flow pagination.
- Added a PDF export regression test covering explicit page-break content on both sides of the break.
- New commits: requirements contract `bd04b329b3ef6b1bd786081793e37abd5549e8a5`; PDF page-break test `d6e79b6eecdb49bd9f7bbeebbfee7b77b7e0d7f5`.
- These commits require a fresh CI run. Do not mark Writer complete until the full contract is implemented and all automated/manual acceptance gates have evidence. PR #3 remains open and must not be merged without explicit user approval.


## Branding and creator attribution refinement — 2026-11-19

- [x] Preserved the approved full OFFYNEXBD logo artwork and added a matching symbol-only SVG asset for small app-header and app-icon contexts, where the full wordmark would become unreadable.
- [x] Updated Home/App Info small logo placements and Android/iOS/Windows/macOS launcher-icon generation to use the symbol-only asset; the original full logo asset remains in the repository.
- [x] Standardized the App Info product tagline to the approved brand tagline: “The Future of Office Productivity”.
- [x] Kept the selected founder portrait, full creator name, Founder & Original Creator attribution, Rajshahi, Bangladesh location and copyright statement in App Info; no GitHub history or release records were added.
- [x] Added App Info regression assertions for the approved tagline and removal of the outdated tagline.
- [ ] Flutter Analyze, full tests, Android release build, icon generation and Actions artifact upload must pass on this commit before the branding batch is considered CI-verified.
- [ ] Visual inspection of launcher icons on a real Android device and cross-platform icon review remain pending.


---

## PR #3 Merge and Branding CI verification — 2026-11-19 (authoritative latest status)

- [x] User authorized the pending merge in the conversation; PR #3 was squash-merged successfully.
- [x] PR #3 is CLOSED and MERGED. Merge commit: `cb6888843763e592508146a644e87504da7fe942`; `main` points to this exact commit.
- [x] Final PR-head CI Build #510 / run ID `44557074087` completed SUCCESS on source commit `963089cf37f3404e73a7d37eb470ad90cb382f72`.
- [x] The Build #510 job completed Flutter Analyze, configured automated tests, Android release APK build, APK signature/install metadata verification, download package verification, and Actions artifact upload successfully.
- [x] Artifact: `OFFYNEXBD-Android-APK`, ID `14547445183`, size 51,778,220 bytes; not expired at verification time.
- [x] App branding and creator attribution changes in the merged commit passed the Build #510 CI checks. This confirms code/build checks, not visual inspection on a physical phone.
- [ ] Physical Android launcher/app-info visual inspection remains pending user-side device testing; iOS/Windows/macOS launcher appearance is not physically verified.
- [ ] Important Writer gap remains: editor still uses one continuous QuillEditor over painted page backgrounds, while page count is estimated from content metrics. True content-aware Word-style page-flow pagination with text/images/tables flowing between pages is NOT implemented or verified. Do not mark Writer complete.
- [ ] DOCX/ODT complex table fidelity, section-specific headers/footers, Bangla spellcheck and user font management, long-document recovery, physical printer checks and Word/LibreOffice interoperability remain outstanding as described in the requirements contract.
- PR #3 is merged; do not describe it as open or pending merge in future handoffs.


## Writer continuation audit and CI recovery — 2026-11-19 (latest)

- Current authoritative base: `main` commit `95278bf585af0b22387abc8b89a16a36ee1743e9`.
- PR #3 is CLOSED and MERGED at `cb6888843763e592508146a644e87504da7fe942`; the earlier New Chat Handoff text claiming it was open is stale and superseded by the authoritative merge section below it.
- PR #5 (`writer-mobile-page-zoom`) remains OPEN but is based on the pre-merge main commit `6cca1bb66b7f94e6265bc1a7d094141e7181c8e7`, is two commits behind current main, and GitHub reports it as dirty/non-mergeable. It is not the continuation base. Its zoom changes must be carried forward only after rebasing/revalidation; do not merge it as-is.
- Build #511 (run `44558963762`) on the PR #3 merge commit: Analyze SUCCESS, full configured Tests SUCCESS, Android APK build SUCCESS, signature/install metadata verification SUCCESS. The final Save Generated Source step failed because the workflow attempted to push a generated-source commit from an outdated checkout after main had advanced; package verification and artifact upload were skipped. This is a workflow push race, not a Dart Analyze/test/build failure.
- Updated the Save Generated Source workflow step to fetch and rebase the generated-source commit onto the latest branch before pushing, with bounded retries. This must be verified by a subsequent non-PR run; PR validation alone skips this step.
- Source audit confirms the current Writer canvas still hosts one continuous QuillEditor inside painted page rectangles. WriterContentMetrics estimates content height/page count; it is not an actual pagination/layout engine and does not reset page-specific content margins. Do not describe this as true Word-like pagination.
- Confirmed outstanding format limitations: DOCX table import currently flattens cells to strings (up to 20 rows × 10 columns), losing merged cells and cell/paragraph formatting; ODT table import similarly reduces cell content to plain text. DOCX/ODT section-specific first/even/default headers and footers and multiple section page settings are not fully represented. ODT export currently emits a single default page/master-page style. Existing DOCX PAGE/NUMPAGES and PDF page fields are narrower implementations, not full dynamic-field parity.
- Confirmed remaining acceptance work from the Writer contract: genuine editable rich-content page flow for text/images/tables; robust complex table model and round-trip; section-aware headers/footers and fields; real Bangla spellcheck; user font import/management; long-document recovery/stress; bottom toolbar overlap and full localization checks; visual Bangla PDF, physical Android/printer and Word/LibreOffice interoperability.
- Preserve Quill Delta, existing table/image/page-break embeds, autosave, backup/restore, layout metadata, comments, citations, revisions and export behavior during the next integrated implementation batch.
- This entry is an audit and CI recovery checkpoint, NOT a declaration that Writer is complete. Every pending acceptance gate remains pending until implemented and verified.


## Writer mobile zoom controls — integrated continuation (2026-11-19)

- Carried forward the useful direct Zoom In / Zoom Out controls from stale PR #5 onto the current main-based integrated branch, while preserving the current supported zoom range (50%–300%) rather than importing PR #5's narrower 50%–200% limit.
- Kept the existing Page / Page Width / Actual modes, persisted zoom, pinch/pan transform behavior and Quill content untouched.
- Added a Writer widget regression test for the zoom slider bounds and both direct zoom actions.
- This is a mobile usability improvement only; it does not solve true content-aware pagination or the other open Writer compatibility gaps.
- CI validation is pending for the integrated branch.


## DOCX/ODT table-grid import hardening — 2026-11-19

- DOCX import expands Word `gridSpan` cells into bounded logical grid slots. The first cell retains its text and extra spanned slots remain blank because the current Writer renderer does not yet support visual merged cells; later columns no longer shift left.
- ODT import expands `number-columns-repeated` and `number-rows-repeated` within the existing 20-row / 10-column safety limits. Covered ODT cells remain blank grid slots.
- Added focused DOCX and ODT archive-import regression tests.
- This improves grid alignment and repeated-cell fidelity; it does NOT implement visual merged cells, rich cell formatting, nested table editing, or full format round-trip.


## Writer compact header order correction — 2026-11-19

- Corrected the keyboard-open Writer header order to match the user's latest instruction: document name first, ribbon tabs second, compact formatting toolbar third.
- Ribbon tabs are now rendered once in the keyboard-open branch after the document-name field, and once in the keyboard-closed branch before the selected full ribbon. The AppBar remains hidden while the keyboard is open; nonessential ruler, zoom and status controls remain hidden in that state to preserve editing space.
- This is a targeted layout correction only. It does not claim true Word-style pagination or close the remaining DOCX/ODT, Bangla spellcheck/font-management, recovery, localization or physical-device acceptance gaps.
- Previous Build #525 / run `44578820556` succeeded on the parent commit `5b751bd6985979f551e851f52dba7cce4d0d24f8` (Analyze, tests, Android release APK, signing/package checks and `OFFYNEXBD-Android-APK` artifact upload). It does not verify this new correction; a fresh PR CI run is required.


## Writer header-order syntax correction — 2026-11-19

- Build #526 / run `44580491288` caught a missing closing collection bracket in the compact-header branch during Flutter Analyze; no test, APK or artifact was produced by that failed run.
- Corrected the nested collection structure while retaining the intended keyboard-open order (document name → ribbon tabs → compact formatting toolbar) and the normal keyboard-closed ribbon layout.
- A fresh CI run on this exact follow-up commit is required. The previous Build #525 result applies only to its earlier parent commit.


## Writer table localization correction — 2026-11-20

- [x] Passed the selected Bangla/English setting into the Insert Table dialog and the table embed editor in both the main Writer editor and editable Print Preview.
- [x] Localized table creation/edit titles, add/remove row and column actions, row/column count, border/fill color labels, cancel/apply actions, empty-table message and edit-table action.
- [x] Added a bilingual Writer widget regression test for the table editor.
- [x] Source committed on active PR #6 branch. Commits: `12f18a984d35983bd9f6bfd3f1539e36505495a0`, `61a91d73c4361da5948daec781d5666565cdea9c`, `2a4e8fe3a8c156bb82e4edb12a56cb9533cc19fe`.
- [x] Build #536 / run `44591359648`: Flutter Analyze SUCCESS and full automated Tests SUCCESS.
- [ ] Android release APK build, signing/package verification and Actions artifact upload are still running/pending at the time of this note.
- [ ] This localization fix does not close the major Writer requirements still open: true content-aware pagination, rich/merged DOCX/ODT tables, section-aware headers/footers, real Bangla spellcheck, user font management, long-document recovery, full ribbon/dialog localization, bottom-toolbar overlap and physical device/printer/interoperability checks.
- [ ] PR #6 remains OPEN and Draft. Do not merge without explicit user approval.
- [x] Build #534 artifact archive was independently downloaded and checked with `unzip -t`; all five entries passed CRC checks and archive SHA-256 matched GitHub artifact metadata. This proves the archive itself is valid, not the cause of Files by Google's device-specific extraction error.

---

## Integrated full-scope audit continuation — 2026-11-20

### Authoritative repository / CI state
- PR #3 remains CLOSED and MERGED; merge commit `cb6888843763e592508146a644e87504da7fe942`.
- PR #6 remains OPEN and Draft; do not merge without the user's explicit approval.
- Active branch: `work/writer-integrated-audit-ci-repair-20261119`.
- Current PR #6 head after the archive-safety regression test correction: `d08d31254d0448a84893115110473c22d113bc92`.
- Build #537 / run `44592317041` completed SUCCESS on `88dd9f53fc198db0a194d923095782b6f9295218`: Analyze, configured tests, Android release build, signing/install metadata, package verification and artifact upload all passed.
- Build #537 artifact: `OFFYNEXBD-Android-APK`, ID `14563559835`, size 51,820,701 bytes; expires 2026-12-03 19:00:50 UTC. Build #537 verifies its own source commit, not the later security patch.
- Archive relationship path hardening: commit `8f5896fedd17c833766ca151106a51d5c72a66de` now rejects DOCX/ODT relationship paths that traverse above the archive package root. Regression test added in `3da02ae8d53248cf3f9ab74c32c96b8c5713cf50`; test-file closure correction committed as `d08d31254d0448a84893115110473c22d113bc92`.
- Build #540 / run `44728176498` is the CI run for the final `d08d312...` head. At the time of this entry it is still in progress; no Analyze/test/APK/artifact success is claimed for the security correction until that run completes.

### Consolidated source audit — actual implementation boundaries
- Writer: rich text, local autosave, backup, basic table/image embeds, layout controls, review/reference tools and DOCX/ODT/PDF conversion foundations exist. The editor still hosts one continuous QuillEditor over painted page backgrounds; `WriterContentMetrics` estimates page count. This is NOT true content-aware page flow. Table cells are still plain strings; merged cells and rich per-cell formatting are not represented. Section-specific/first/even-page headers and footers, full section layout, real Bangla spellcheck, arbitrary user font management, large-document recovery/stress, remaining localization, bottom-toolbar overlap verification, and physical/interoperability acceptance remain open.
- Sheets: offline workbook/grid, formula engine, local persistence, CSV/XLSX subset import/export, validation, find/replace and PDF/print foundations exist. It is not full Excel parity: complete multi-sheet/cross-sheet behavior, advanced formulas, charts/pivots, conditional formatting, robust workbook collaboration and full external compatibility remain open.
- PDF: PDF-to-Writer and image-to-document conversion foundations with OCR exist. Full PDF text editing, merge/split/reorder/compression, annotations/forms/signatures, robust scanned-page rendering/OCR, password-protected input and full visual fidelity are not complete.
- Scan: Android ML Kit multi-page scan and Bengali/English OCR integration exist. Standalone scan-history management, broader platform parity and cloud synchronization remain open; device/Play-services behavior still needs physical-device verification.
- Slides: local slide records and PDF preview/export foundations exist; a full visual slide editor, layout/theme system, shapes/charts/animations, PPTX/ODP round-trip and slideshow feature set remain open.
- Fonts: the current workspace is not a real font manager. Font import, activation, preview/catalogue, license metadata, fallback and export embedding workflows remain open.
- AI Assistant: current workspace stores local prompts/records; no live or bundled AI inference/service integration is present. Provider, credentials, privacy controls and offline model decisions remain open.
- Cloud: local backup/restore utilities exist; there is no production account service, remote object storage, multi-device sync, conflict resolution or server-side version history.
- Forms: basic local form/question and response handling/export foundations exist; professional field types, validation/branching, templates, shareable hosted forms, permissions and multi-device response collection remain open.
- Database: local record/row and CSV workflows exist; relational tables, typed fields, indexes, query builder/SQL, relationships, reports and robust database migrations remain open.
- Backend/security: production authentication, hosted sync/storage, server API, encryption/key lifecycle, authorization and deployment/monitoring architecture are not implemented. Do not treat planned README folders as working backend services.

### Branding / creator proof
- Approved logo assets and App Info creator attribution are present in source; creator name, Founder & Original Creator, Rajshahi, Bangladesh and copyright are covered by widget assertions.
- CI verifies asset generation and app code; physical Android launcher icon / App Info visual inspection and iOS/Windows/macOS icon checks remain pending.

### Required continuation rules
- Continue integrated source changes across related modules while preserving existing saved data, document IDs, Delta embeds, formulas, workbooks, backups and branding.
- Do not call Writer or the ten-module suite complete based only on CI.
- Every manual/device/Word/LibreOffice/printer acceptance gate stays pending until actual evidence is recorded.
- Do not merge PR #6 or change the main branch without explicit user approval.

---

## User-approved PR merge and duplicate-control requirement — 2026-11-20

- User has now stated that merge permission was already granted. Treat this as current authorization for PR #6, superseding the earlier historical instruction to keep PR #6 Draft and unmerged. Merge only after the exact final head has passed required CI and the duplicate-option audit is clean.
- New permanent UX rule: the same command/action must not be exposed twice in the same context. Keep one authoritative control for each action; do not duplicate undo/redo, alignment, list, save, print, zoom or other commands across adjacent toolbars/tabs. Where a compact keyboard toolbar is necessary, avoid duplicating controls already displayed in the active ribbon.
- Audit found duplicate Home actions: Undo, Redo, paragraph alignment and list commands appeared in both the Home ribbon and the secondary Quill toolbar. The secondary toolbar now hides those duplicate commands while retaining indent actions.
- Added a widget regression assertion that each Home action icon is rendered exactly once.
- Restored Writer widget/editor constructor defaults to Bangla, consistent with the app's initial Bangla language setting; the main app continues to pass the explicit user-selected language.
- The user's approval does not waive the quality gate: no merge until latest PR head CI (Analyze, complete tests, signed Android build, signature/package verification and artifact upload) is successful. Recheck mergeability and exact head SHA immediately before merge.



## Integrated Sheets analytics port — 2026-11-20

- Ported the previously isolated Sheets charts / Pivot summaries / conditional-formatting feature batch onto a fresh branch based on the current `main`, rather than merging its stale, diverged PR branch.
- Added bounded cell-range parsing, conditional rules, chart data preparation, Pivot aggregation and validation helpers; added bilingual UI dialogs/widgets.
- Integrated persistent worksheet metadata and live-grid style/chart/Pivot actions into the current Sheets screen and workbook codec.
- Added focused analytics and workbook-codec regression tests.
- Source was ported by applying the reviewed PR #2 hunks to the current `main` files; every hunk matched exactly. Existing newer main-branch changes were retained.
- This is source integration only until a fresh CI run passes Analyze, all tests, signed Android build and artifact verification. XLSX native chart/conditional-rule round-trip and advanced Pivot filtering/drill-down remain known limitations.
- No merge to `main` was performed.


## Integrated Writer + Sheets batch — CI correction record — 2026-11-20

- Current integrated PR: #9, branch `work/integrated-sheets-analytics-20261120`.
- Writer mobile Page/Width/Actual fit modes, 50%–300% zoom slider, direct zoom controls and persisted zoom were verified in current main source; added a mobile widget regression test for zoom bounds/action/persistence.
- Sheets analytics from stale PR #2 was ported by exact-context patch application onto current main files: bounded range parsing, conditional formatting, bar/line chart previews and persisted specs, Pivot summary worksheets, workbook codec validation and tests. Existing current-main workbook code was retained.
- Build #557 / run `44737184125` reached Flutter Analyze and failed on 11 lint findings introduced by the port (deprecated DropdownButtonFormField.value, missing braces, string concatenation and unnecessary double underscore). Analyze failure correctly stopped tests and APK creation; no artifact was produced.
- Corrected all 11 reported lint findings in commits `40e0a77475462a6f4fcd27d55103878bf534b035` and `e12345e99195c022d8243e09f52b4eb619fdaa55`.
- Build #558 / run `44737466194` is queued on exact corrected head `e12345e99195c022d8243e09f52b4eb619fdaa55`. Do not mark the batch verified until Analyze, tests, signed APK, package checks and artifact upload pass.
- Known Sheets interoperability limits remain: native XLSX charts/conditional-rule metadata are not round-tripped; Pivot filtering/drill-down is limited. Writer true content-aware rich pagination and broader office-suite acceptance remain open.
- No changes merged to main.


## Integrated Writer + Sheets CI verification — 2026-11-20 (Build #564)

- [x] Final integrated branch head: `e56eae96e345b81562c6c7345cf2dc792e83efc3`.
- [x] Build #564 / run `44739199116` completed SUCCESS on that exact commit.
- [x] Flutter Analyze and the full configured automated test suite passed.
- [x] Android release APK built; signing and install metadata verification passed; download package contents verified; artifact upload passed.
- [x] Artifact: `OFFYNEXBD-Android-APK`, ID `14629763825`, size 51,995,343 bytes; SHA-256 `ff281464938611593599cb2e366c327115bfa8f386d148e99f35cd658be76359`; expires 2026-12-04 13:00:04 UTC.
- [x] Fixed the Writer mobile AppBar title overflow detected by Build #563 by constraining the title/subtitle to the available width and applying single-line ellipsis.
- [x] PR #9 remains OPEN, Draft, and unmerged; current head is mergeable against main. No merge was performed.
- [ ] This verifies the integrated Writer zoom regression and Sheets analytics batch only. It does not close true Writer pagination, native XLSX chart/rule round-trip, advanced Pivot features, remaining office modules, production backend/security, cross-platform release or physical-device acceptance.

## Integrated Database typed-field batch — 2026-11-20

- Added `DatabaseFieldCodec` with backward-compatible parsing: existing comma-separated field names continue to behave as optional text fields.
- Added typed schema definitions for text, number, email, date and choice fields, including required fields and bounded/unique choice options.
- Integrated schema parsing into the Database table workflow and added bilingual guidance for the field syntax.
- Row editing now provides numeric/email/date controls, date picker, choice dropdown and required/type validation.
- CSV import validates values against the active typed schema before appending any rows; CSV export retains the existing field order and safety behavior.
- Stored row values remain strings in the existing `offynex_database_rows_v1` structure, so existing records and CSV schema are not migrated or discarded.
- Added focused parser and typed-value validation tests. Automated CI for the latest source commit is pending; do not claim this batch verified until Analyze, all tests, signed APK, package/signature checks and artifact upload complete.
- This is a Database data-entry/validation improvement, not a relational engine. Primary/foreign keys, indexes, joins, query builder/SQL, transactions, migrations and reports remain outstanding.



## Integrated Writer + Sheets + Forms + Database batch — 2026-11-20 (Build #594)

### Merge and Android release verification
- [x] User explicitly authorized merging the integrated PR.
- [x] PR #9 was converted from Draft to Ready for Review and squash-merged into `main`.
- [x] Merge commit: `3ca52a08687a17165911c9ed72f101258f902e22`.
- [x] PR #9 head verified before merge: `beb56b007bc6ef290aa30c2baaeb54b12b70dc8c`.
- [x] Build #594 / run `44749390230` completed SUCCESS on that exact head.
- [x] Flutter Analyze and the complete configured automated test suite passed.
- [x] Signed Android APK build, signature/install metadata verification, package-content verification and artifact upload all passed.
- [x] Artifact: `OFFYNEXBD-Android-APK`, ID `14634907859`, size 52,754,052 bytes, SHA-256 `73344d7ecd2d42bc7d7362f9e84c920667b8f5c47fd531fb79a435f9dbfafd96`; expires 2026-12-04 14:10 UTC.
- Run: https://github.com/Digital24Online/OFFYNEXBD/actions/runs/44749390230
- PR: https://github.com/Digital24Online/OFFYNEXBD/pull/9

### Integrated work included in the merge
- [x] Writer mobile Page / Page Width / Actual fit modes, 50%–300% zoom, direct zoom controls and persisted zoom regression coverage.
- [x] Sheets chart previews/spec persistence, Pivot summary foundations, conditional formatting, bounded range parsing and workbook metadata validation.
- [x] Approved Option 2 branding and App Info creator attribution implementation carried in the integrated source history.
- [x] Forms typed question definitions, required/type validation, backward-compatible legacy form parsing and bounded CSV export.
- [x] Database typed fields (text, number, email, date, choice), required/type validation, CSV import validation, backward-compatible schema parsing and existing string row storage preservation.
- [x] Database floating action placement corrected so it no longer covers row action controls; the widget regression test passes.

### Still incomplete — explicitly not marked complete
- Writer: true content-aware pagination, rich/merged table model and DOCX/ODT fidelity, section-aware headers/footers, Bangla spellcheck, user font management, long-document recovery, remaining toolbar/localization work, physical-device/printer/interoperability acceptance.
- Sheets: full Excel formula and multi-sheet parity, native XLSX chart/conditional-rule round-trip, advanced Pivot filtering/drill-down and broader compatibility.
- Slides: full visual editor, shapes/media/charts, themes/layout/master slides, animations/transitions, PPTX/ODP round-trip and slideshow/presenter tools.
- PDF: full reader/editor, page management, merge/split/compress, annotations, forms/signatures, encryption/password support, OCR review and large-file validation.
- Fonts: user TTF/OTF import/activation, preview/catalogue, licensing metadata, fallback and export embedding workflows.
- AI: secure live model/provider integration, generation/translation/summarization, privacy consent and usage controls.
- Cloud: production authentication, remote storage, multi-device sync, conflict handling, version history and encryption/key lifecycle.
- Forms: hosted/shareable forms, branching, templates, dashboards, permissions and synchronized responses.
- Scan: physical Android validation, OCR review/correction, scan history/page management and iOS/Windows/macOS parity.
- Database: relational engine, primary/foreign keys, indexes, joins, SQL/query builder, transactions, migrations and reports.
- Shared platform: production backend/security, file handoff, accessibility, localization, desktop/mobile parity, platform release CI, E2E and physical device/printer acceptance, privacy/legal/support documentation.

### Continuation requirement
- Continue implementing the remaining scope in cohesive, cross-module batches, preserving all existing saved data and user-facing features.
- Do not mark a module complete based on a placeholder screen, a partial workflow or CI alone.
- Record implementation and verification separately. Where work requires backend credentials, physical hardware or external service provisioning, implement the safe local foundations and document the exact external acceptance gate rather than claiming it is done.


## Integrated workspace UX correction — 2026-11-20 (PR #10 / Build #596)

- [x] Removed the duplicate AppBar Create icon from Slides, Fonts, AI Assistant, Forms and Database workspaces; the single floating Create action remains.
- [x] Added a widget regression test that asserts one Create entry point.
- [x] Build #596 / run `44752794835` completed SUCCESS on head `988371b00325ccd6486a214ef500e3b90d3a2dc9`; Flutter Analyze, full configured tests, signed Android APK, signature/install metadata, package verification and artifact upload passed.
- [x] PR #10 marked Ready and squash-merged; merge commit `9eb527fbca74426fb9f9ea4bcb83f5aabb67158f`.
- [ ] This is a workspace navigation/UX correction only. It does not complete Slides, Fonts, AI, Forms, Database or any other module.
- Continue with real editor workflows and module capabilities; keep implementation and CI acceptance distinct.


## Priority four-module completion work — Writer, Sheets, PDF, Scan — 2026-11-20

### Work branch
- Branch: `work/writer-sheets-pdf-scan-completion-20261120`
- Based on current `main`; no changes merged.
- Scope is deliberately limited to Writer, Sheets, PDF and Scan until these four modules pass their completion gates.

### Implemented in this tranche (source changes; CI pending)
- **Sheets:** formula evaluation now resolves bounded direct references and aggregate ranges across worksheets, including quoted worksheet names with spaces. Missing worksheet names, cross-worksheet ranges spanning different sheets, and cross-sheet circular references fail safely. The Sheets screen supplies the workbook worksheet map to formula evaluation and Pivot source calculations. Added focused tests.
- **PDF:** shared PDF byte validation is available for reader and conversion flows; validates the PDF signature, non-empty minimum and 50 MB limit. Conversion validates page count (1–1,000) and verifies DOCX ZIP output signatures. Added boundary and signature tests.
- **PDF Reader:** added a PDF preview screen using the existing printing stack, with print/share actions. PDF-to-Document can open the original imported PDF in Reader without replacing the source bytes.
- **Scan:** native Android scanner output now validates PDF signature, page count (1–50) and 50 MB limit. Saved PDF writes use a staged file and rename only after byte-count verification. OCR image byte limits are centralized. Added validation tests.
- **Scan-to-PDF:** Scan history can open the saved PDF in Reader, open OCR text in an editable Writer document, review/correct OCR text and synchronize the correction back to Writer; sharing and confirmed deletion remain available.
- Updated four module READMEs to state current implementation and remaining limits accurately.

### Still blocking a claim of full completion
- **Writer:** true content-aware pagination is not implemented. Current canvas remains one continuous QuillEditor with estimated painted page backgrounds. Rich/merged-cell table model, per-section layout/header-footer behavior, full DOCX/ODT fidelity, genuine Bangla spellcheck and arbitrary user-font import are not complete. Phone, keyboard, Bangla glyph and printer interoperability acceptance remain pending.
- **Sheets:** broad Excel formula compatibility (text/date/time/lookup/financial/dynamic arrays), native XLSX chart and conditional-formatting round-trip, advanced Pivot filtering/drill-down, ODS support and complete Excel compatibility remain open.
- **PDF:** Reader preview is not a full PDF editor. Editing text/images, merge/split/page reorder/delete, compression, annotation/redaction, forms, signatures, encryption/password, OCR review/search layer, metadata and batch tools remain open.
- **Scan:** native document scanner is Android-only in the current dependency. Other-platform native scanner parity, full scan-history editing, OCR correction/review and real camera/device acceptance remain open.

### Verification state
- [ ] Flutter Analyze on this exact branch head.
- [ ] Full automated test suite on this exact branch head.
- [ ] Signed Android release APK.
- [ ] Signing certificate and install metadata verification.
- [ ] APK package contents verification and Actions artifact upload.
- [ ] Physical Android tests: Writer page fit/zoom/keyboard/selection/Bangla; Sheets multi-sheet/cross-sheet formulas/XLSX; PDF open/print/share; Scan camera, multipage, OCR, save/share/delete.
- [ ] Representative DOCX/ODT and Bangla PDF visual checks with Word/LibreOffice and a real printer.
- This tranche is not complete until all source-level gaps are implemented and every applicable acceptance gate has evidence. Do not merge based only on a passing CI run.



### Sheets formula correctness follow-up — 2026-11-20
- Added lazy evaluation for the `IF(condition, value_if_true, value_if_false)` function. Only the selected branch is evaluated, so a division-by-zero or circular-reference formula in the unused branch no longer incorrectly fails the whole IF expression.
- Nested IF branches are supported by the same parser path; malformed or missing branches still return a safe formula error.
- Added regression tests for both branch directions, nested IF, and malformed arguments.
- New verification run #622 is running against commit `04e49139ee86285370db0edeb9bb0065f8a7732c`; do not mark this follow-up verified until the run completes successfully.


### Follow-up in the four-module tranche
- **Scan OCR review:** added a correction dialog in Scan history. Corrected OCR text is saved back to the scan record and synchronized to its linked Writer document by stable document ID; this avoids creating duplicate Writer documents on repeated corrections.
- **Scan PDF Reader handoff:** opening a scan history record validates and previews the saved original PDF; share and confirmed delete remain separate actions.
- CI must run again on the latest branch head after these follow-up changes.


- **PDF direct open:** added a separate Open PDF action so users can preview/print/share an original PDF without first converting it to Writer. The PDF-to-Document conversion action remains distinct and retains the source bytes.
- The current PR head changed after the previous Actions run was queued; a fresh run on the final head is required.


### Integrated OCR Input Validation — 2026-11-20
- [x] PDF-to-Document OCR now verifies that image bytes match the declared extension before writing a temporary OCR input; malformed or extension-spoofed files are rejected before reaching the OCR engine.
- [x] Embedded PDF images are identified by their actual JPEG/PNG/WEBP/BMP/TIFF signatures before OCR; unsupported or malformed image payloads are skipped rather than mislabeled as PNG.
- [x] Scan uses the same shared OCR entry point, so imported scan images receive the same signature validation.
- [x] Added regression coverage for JPEG-as-PNG and PNG-as-JPEG spoofing.
- [ ] Analyze, full automated tests and signed Android APK build are pending GitHub Actions verification for this commit.


## Integrated Sheets formula compatibility batch — 2026-11-20

- Added Excel-style numeric functions: TRUNC, FACT, EVEN, ODD, RADIANS, DEGREES, GCD, LCM, COMBIN, PERMUT and QUOTIENT.
- Added bounded integer validation, factorial/result overflow guards and regression tests for valid and invalid inputs.
- This extends numeric formula coverage; it does not establish full Excel compatibility. Text/date/time/lookup/financial/dynamic-array functions, formula strings and full XLSX interoperability remain open.
- CI verification is pending for this commit; do not mark the batch verified until Analyze, the full test suite and signed Android build pass.

## Verification update — 2026-11-21 (Build #654)

- [x] Exact PR #13 head `51c0930a7202ffd541971ee6289a5bd6d67aab92` passed Flutter Analyze.
- [x] Full configured Flutter automated test suite passed on the same commit.
- [x] Signed Android release APK build passed.
- [x] Existing Android signing certificate and install package metadata verification passed.
- [x] Download package contents verification and Actions artifact upload passed.
- Artifact: `OFFYNEXBD-Android-APK`, artifact ID `14695934431`, size 52,809,773 bytes; expires 2026-12-05.
- Run: https://github.com/Digital24Online/OFFYNEXBD/actions/runs/44876261148
- [ ] Physical Android, keyboard, Bangla rendering, camera, printer, Word/LibreOffice and cross-platform acceptance remain unverified.
- [ ] This successful build verifies the current source only; it does not close the implementation gaps listed above. PR #13 remains Draft and must not be merged as a completed product.


## International design audit and unified UI system — 2026-11-21

- Reviewed official Microsoft 365, WPS Office, Adobe Acrobat, CamScanner and Notion feature/mobile documentation. The implementation takes proven interaction patterns only; it does not copy brand identity or assume every competitor feature is available on mobile.
- Added the master specification at `docs/OFFYNEXBD_GLOBAL_DESIGN_SYSTEM.md`. It maps navigation and option groups for all ten modules: Writer, Sheets, Slides, PDF, Fonts, AI Assistant, Cloud, Forms, Scan and Database.
- The specification defines one brand palette, semantic status colors, typography scale, 4 dp spacing rhythm, touch-target dimensions, shared dashboard/editor/library/settings/dialog templates, phone/tablet/desktop behavior, Bangla and accessibility requirements, and release acceptance gates.
- Expanded `lib/lib/theme/offynex_theme.dart` with canonical module accents, shared spacing/radius/touch tokens, typography styles and Material 3 color/button tokens.
- Updated the Home dashboard module colors to consume the shared theme accent constants instead of maintaining a second set of unrelated hard-coded values.
- Added `test/offynex_theme_test.dart` for module accent coverage and shared theme/touch-target invariants.
- Initial CI on the earlier UI-test commit found two test assertion issues (not product failures): the Writer dialog exposes two matching Edit Table labels, and Database dropdown options are only visible after opening the field. Both test assertions were corrected in subsequent commits. Re-run the full suite on the latest branch head before treating this design batch as verified.
- This is the master design blueprint and shared-token foundation, not a claim that all ten module screens have already been rebuilt. Each screen must be migrated to these shared templates, every option must be connected to a real operation, and responsive screenshots plus device checks must pass before design completion.
- International reference sources: Microsoft 365 mobile apps (https://support.microsoft.com/en-us/office/foundations-experiences/microsoft-365-mobile-apps); WPS feature suite (https://www.wps.com/feature/); WPS mobile suite (https://www.wps.com/office/ios/); Adobe Acrobat mobile FAQ (https://helpx.adobe.com/acrobat/mobile/get-started/faqs.html); CamScanner (https://www.camscanner.com/); Notion features (https://www.notion.com/product/features); Notion mobile behavior (https://www.notion.com/help/notion-for-mobile).


## Integrated Verification and Fix Batch — 2026-11-21

### Repository verification
- Branch: `work/writer-sheets-pdf-scan-completion-20261120`
- Latest source commit at this checkpoint: `ab7fd680b7531831db86d2b5ae21f530210a5b31`
- Draft PR #13 remains open; do not merge until all quality gates and real-device acceptance checks pass.
- Build #686 (`44880040455`) failed at tests: 244 passed, 1 failed. The failing case was the compact-phone Writer table-editor test; the recorded rendering exception originated in the Writer document-library card header at `writer_screen.dart:421`, where a horizontal Row overflowed by 29 px.
- Corrected the library card header to use a wrapping layout and compact popup-menu constraints. Commit: `da23579df3e62ad67699877bdd91b094148e2c0e`.
- Flutter SVG logs also reported unsupported `<filter/>` elements in the selected OFFYNEXBD logo/icon. Removed the unsupported filter and shadow path while retaining the approved logo geometry, gradients, colors and text. Commits: `7dd07403bcf9c7c3e4a12ce51f1949e6e4479a55`, `ab7fd680b7531831db86d2b5ae21f530210a5b31`.
- New Actions runs #690 and #691 were queued for the current commit at the time of this note. Their results must be checked before calling the source verified. Earlier runs on older commits are not evidence for this source.

### Current module status — do not overstate completion
- Writer: rich-text editing, ribbon, page setup, zoom, tables, image support, document recovery and PDF/DOCX/ODT foundations exist. Still needs real pagination/content-aware page layout, deeper table editing, mobile toolbar overlap cleanup, spelling/review completeness, broader DOCX/ODT fidelity and Android device validation.
- Sheets: workbook/grid, formula engine, multiple worksheets, XLSX/CSV import/export, validation, analytics, PDF export and recovery exist. Still needs broader Excel function/format compatibility, chart editing, conditional formatting/pivots and robust round-trip verification on real files.
- Slides: saved presentation records, preview and PDF export exist; this is not yet a complete slide editor. Needs canvas editing, themes/layouts, slide assets, transitions/animations and PPTX import/export.
- PDF: PDF-to-Document and image-to-document conversion plus read/print/share preview exist. The PDF reader is read-only; direct text/object editing, annotations, page organization, OCR correction workflow, compression, protection and signatures remain.
- Fonts: current saved-record workspace is not a complete font manager. Needs safe font import/validation, preview specimens, activation and embedding checks.
- AI Assistant: currently offline prompt/record workspace only. A real AI provider service, secure credential handling, consent/context controls and result insertion are required; do not imply AI generation is live.
- Cloud: local backup/export foundations exist. Authentication, remote storage, sync, conflict resolution, sharing and version history require a backend and security model.
- Forms: question/response collection and CSV export foundations exist. Needs a full visual form builder, conditional logic, public publishing, validation UX and response analytics.
- Scan: Android native document scanner/OCR, multipage PDF and scan history/review flows exist. Other platform support and real-device camera/OCR quality checks remain.
- Database: local typed fields/rows/CSV foundations exist. Needs relations, filtering/sorting/query tools, schema migrations, larger datasets and backup/restore verification.
- Platform: Android is the active verification target. iOS, Windows and macOS builds and native feature parity have not been verified.

### Acceptance rule
A module is complete only after its actual workflows exist, tests cover them, the relevant CI run passes, and platform/device checks are performed. A design specification, navigation tile or placeholder screen is not feature completion.


## Follow-up verification correction — 2026-11-21

- Re-checked completed CI runs #690 and #692 and read the failing test log, rather than relying on the previous summary.
- Both runs failed the same test: `Writer table editor does not overflow on a compact phone viewport`. The actual reported error is a vertical RenderFlex overflow of 138 px at the end of the table-edit dialog test. 244 tests passed and 1 failed in each run.
- Correction to the earlier diagnosis: the 29 px horizontal overflow in the Writer library card was the earlier failure recorded in #686. The later #690/#692 failure is a separate vertical overflow in the table editor dialog; the card-header wrapping patch does not resolve it.
- Updated `lib/lib/modules/writer/writer_table.dart` in commit `2082f71cb5ffb5901430fecc8a2bd46a4a9e0ef6`: dialog content is scrollable, dialog content height is bounded to 54% of the available screen height, and the table preview receives its own bounded vertical viewport.
- Build #693, run ID `44880886363`, is running on the exact table-dialog fix commit. Do not mark it fixed until Analyze and all tests pass; then verify signed APK packaging as well.
- Latest verified branch head at this note: `2082f71cb5ffb5901430fecc8a2bd46a4a9e0ef6`.


## Compact Writer overflow follow-up — 2026-11-21 (verified failure analysis and second correction)

- Rechecked Build #693 (run ID 44880886363) job logs: Analyze succeeded; Tests failed with 244 passed / 1 failed. The failure was not fixed by the first dialog sizing patch.
- Exact test: `Writer table editor does not overflow on a compact phone viewport` in `test/writer_features_test.dart`.
- Logs revealed TWO simultaneous vertical overflows in that same test: (1) Writer document-library card Column at `writer_screen.dart:420`, constrained to a narrow card width/height; (2) table editor dialog content Column at `writer_table.dart:316`, overflowing by 34 px. The larger 138 px card overflow was the primary exception; the dialog also overflowed.
- Second correction committed: `821135ac0e5be2ace03b5f89bb4f75dc284581d8` reduces compact dialog toolbar/preview heights so all dialog controls fit the bounded viewport while retaining scrollable controls and preview.
- Second correction committed: `42667eb294f04c71bb0efeda5225059b643aadc8` changes Writer library to one column below 480 logical px and adjusts the compact one-column card aspect ratio, avoiding the cramped two-column card on 360 px phones.
- These are source corrections only until the new workflow passes Analyze, all tests, signed Android APK build, signature/install metadata checks and artifact upload. Do not mark fixed/verified until CI confirms.
- Build #694 (run ID 44880890820) was cancelled before Analyze/Tests; it provides no verification evidence.
- App Info recheck: `assets/branding/founder_profile.jpg` exists in the branch (7,313 bytes); `assets/branding/offynexbd_icon.svg` and `offynexbd_logo.svg` also exist. The `test/app_info_screen_test.dart` test passed in Build #693, confirming the creator attribution and selected portrait are wired into the App Info view. This does not constitute a legal identity verification; it is the app's declared creator attribution.


## Writer compact-phone overflow — root cause and correction — 2026-11-21

- Re-read Build #709 job log and verified the exact assertion: the compact-phone Writer table-editor test fails with `A RenderFlex overflowed by 2.7 pixels on the right`; Flutter Analyze passes and 244 tests pass, 1 fails.
- Inspected the actual table dialog widget tree and confirmed the remaining narrow-screen risk is the icon-and-label action buttons inside a `Wrap`: `OutlinedButton.icon` internally lays out an icon and an unconstrained text label in a Row. Wrapping the buttons does not constrain the label inside each button, so a long translated label can still overflow by a few pixels.
- Replaced the 12 table-editor icon action buttons with a shared responsive action-button builder. It uses a constrained Row with a Flexible label so long English/Bangla labels wrap inside the button while preserving the existing actions, keys, and callbacks.
- Fix commit: `8ff1bdc888469d2b7b777090536cc620558ba13f`.
- [ ] The source correction is not verified until a fresh run on this exact commit passes Analyze, all tests, signed APK build, signature/install metadata checks and artifact upload.
- [ ] The remaining cross-module implementation and device acceptance gaps listed above remain open; this correction does not mark the whole project complete.


## Writer compact-card overflow — corrected diagnosis and responsive fix — 2026-11-21

- Build #714 full test diagnostics located the 2.7 px right overflow in the Writer document-library card header Row in `lib/lib/modules/writer/writer_screen.dart`, not in the Table Editor action buttons.
- The previous progress note attributing the remaining overflow to Table Editor action-button labels was incorrect. The Table Editor button refactor remains in the branch but was not the root-cause fix for Build #714.
- Commit `ce655766bcb44c4627b9f8532f952f29ad64140a` removes the expanding Spacer from the narrow header, reduces the document icon footprint, and gives the popup-menu control a fixed compact 28×28 constraint while retaining rename/delete actions.
- [ ] Re-run Flutter Analyze, all tests, signed Android APK, signature/install metadata, package verification and artifact upload on this commit. Do not mark the overflow fixed until the compact-phone regression test passes.
- All ten module completion gaps and physical-device acceptance gates listed above remain open; this is one verified root-cause correction, not a claim of project completion.

## Writer compact-phone card header — exact Build #717 root cause and fix in progress — 2026-11-21

- Build #717 full Flutter diagnostic identifies the failing RenderFlex at `lib/lib/modules/writer/writer_screen.dart:424`, inside the Writer document-card header Row. It is constrained to only 79.3 logical pixels and overflows by 0.667 px; this is not the Table Editor dialog.
- Corrected the header's minimum footprint by reducing the document icon to 28×32 (18 px glyph), reducing the popup-menu hit box to 24×24 (16 px glyph), and removing the unnecessary space-between layout. Existing rename/delete menu actions remain unchanged.
- This is a source correction only. Await a fresh CI run for Analyze, all tests, signed APK, signature/install metadata, package verification and artifact upload. The physical Android device still requires user acceptance testing.
- This change does not mark all modules complete. The remaining feature/compatibility/device-validation gaps documented above remain open.


## Build #734 verified checkpoint — 2026-11-21

- Latest verified source branch: `work/writer-sheets-pdf-scan-completion-20261120`.
- Exact source commit: `f381883a155e69419bf9990385efc478ce24e6a8` (scan service syntax repair).
- GitHub Actions run #734, ID `44888798161`, completed with conclusion `success` on this exact commit.
- Verified job steps: Flutter dependency setup, branding generation, launcher icon generation, Flutter Analyze, full configured tests, Android release APK build, APK signature/install metadata verification, signing-file cleanup, package-content verification and artifact upload all passed. The generated-source save step was skipped by workflow design.
- Artifact: `OFFYNEXBD-Android-APK`, ID `14701666681`, size 52,809,559 bytes, SHA-256 `bc2ae84cacd67f1f8604bff6427bd98ac161ec855004bf18cbe7cbab9c251fb5`, expires 2026-12-05.
- App Info source inspection confirms the selected OFFYNEXBD icon, `founder_profile.jpg`, full creator name `MD PIYARUL ISLAM`, and “Founder & Original Creator” / Bangla equivalent are already wired. No address, GitHub work history or release record is displayed. The app's creator statement is a declared attribution, not external legal verification.
- Branding workflow successfully rasterized the approved SVG assets and generated Android/iOS launcher-icon inputs. This CI result verifies generation steps, not visual appearance on a physical device or final launcher/splash rendering; those still require device acceptance.
- PR #13 remains Draft and must not be merged until implementation gaps and physical-device acceptance are completed and the user approves.
- Build success does not close product gaps. The previously recorded module gaps remain open: Writer true pagination/table and format fidelity/mobile toolbar; Sheets broader Excel compatibility/charts/pivots/conditional formatting/ODS; Slides full canvas editor and PPTX; PDF editing/annotation/page management/OCR review/security tools; Fonts safe TTF/OTF import and editor activation; live AI service; authenticated encrypted Cloud Sync; online Forms publishing/conditional logic; physical-camera scanner enhancement and OCR acceptance; Database relations/query tools/migrations; plus cross-platform builds, accessibility, performance and device/print validation.
- Do not repeat completed logo/App Info implementation as new work. Continue from this commit and address the remaining functional gaps while preserving existing user data and workflows.


## Integrated file-preparation phase — 2026-11-21

- User direction: prepare the project files first; include every known incomplete requirement in the corresponding files; audit the complete file set before beginning the next implementation batch. Do not implement tiny isolated changes while the master file set remains incomplete.
- Added the cross-module source-of-truth blueprint: `docs/OFFYNEXBD_COMPLETION_BLUEPRINT.md`.
- Replaced all ten module README files with source-audited implementation status, complete remaining feature requirements, source-file maps and acceptance gates.
- Updated `security/README.md` with the project-wide security/privacy requirements.
- Important correction: the previous Sheets README incorrectly said charts, Pivot tables and conditional formatting were absent. The current source contains chart creation/gallery, pivot summary create/refresh and conditional-format rule foundations; the updated file records those foundations accurately while retaining the real gaps.
- Existing completed branding/App Info, Writer backup and portable workspace backup are invariants to preserve, not tasks to rebuild.
- This commit is a documentation/specification preparation batch only. It does not implement the listed product features or change runtime behavior.
- Next phase begins only after verifying that the blueprint and all module files are present on the branch and the file inventory is reconciled with source/tests/assets/workflows. Then implement the grouped source changes in integrated batches, with tests and CI on the exact resulting commit.


## Repository file inventory audit — 2026-11-21

- Audited the recursive Git tree at `a7a7cc74d2ceca5349443a11d6ba0235478222f2` on `work/writer-sheets-pdf-scan-completion-20261120`.
- Baseline: 243 tracked files, 81 Dart files, 40 test files, 13 bundled assets and 121 native platform files.
- Added `docs/OFFYNEXBD_REPOSITORY_FILE_AUDIT.md` with the exact source/test/assets/platform/configuration/documentation inventory and cross-check findings; linked it from the root README and completion blueprint.
- This is file preparation and inventory reconciliation only. It does not implement runtime feature gaps or claim that the ten modules are complete.


## Slides editor implementation batch — 2026-11-21

- Added `SlidesDocumentCodec`: versioned structured slide-text storage, legacy newline format compatibility, 200-slide and 5 MB limits, and strict validation.
- Added a dedicated Slides editor screen with presentation title editing, slide add/duplicate/delete/reorder and individual slide text editing.
- Routed Slides create/edit through the dedicated editor; preview and PDF export now read both legacy and structured presentations. Blank slides are retained in the presentation and PDF page sequence.
- Added codec regression tests for legacy read, structured round-trip/order, blank slides, invalid versions and invalid entries.
- Updated Slides specification. This is an editable text-slide workflow, not a full object/canvas editor; shapes, images, tables, charts, themes, notes, transitions and PPTX/ODP remain open.
- Pending verification: Analyze, full tests and signed Android package on the resulting source commit.


## Slides Analyze correction — 2026-11-21

- First CI Analyze caught three lint findings in the new Slides editor: two string-concatenation infos and one deprecated reorder callback.
- Replaced concatenation with interpolation and switched to Flutter's `onReorderItem` callback (which already supplies the adjusted insertion index).
- Added a 200-slide bound to legacy decoding, a safe preview error state for invalid structured records, and a widget regression test for add/duplicate/edit/save ordering.
- Await a fresh Analyze, full test suite and signed Android package verification on the next commit.


## Slides reorder callback compatibility — 2026-11-21

- Flutter 3.50 uses `ReorderableListView.onReorderItem`, which already adjusts the insertion index after removing the old item. Removed the legacy manual index decrement to prevent off-by-one reordering.
- Refreshed the repository file audit against commit `94c18043b74ead0a1f4e38ea3e77a17a6ccdce9a`; the exact tracked-file and test counts are in `docs/OFFYNEXBD_REPOSITORY_FILE_AUDIT.md`.


## CI test failure investigation and correction — 2026-11-21

- Latest workflow run `44891631426` / PR run `44891635022`: Flutter Analyze passed; full tests failed with 250 passed and 2 failed, so APK build and signing steps were correctly skipped.
- Failure 1: Slides editor widget test assumed all lazy ReorderableListView children were mounted simultaneously. Added stable keys to slide text fields and changed the test to scroll to the third slide before editing/duplicating it.
- Failure 2: legacy 200-slide guard test used a literal backslash-n separator instead of actual newline characters. Corrected test input to join with `\n` (newline).
- No APK/artifact was produced from these failed runs. Re-run full Analyze/tests and APK package verification on the corrective commit.


## Integrated chat-decision correction and verification — 2026-11-21

### User decisions reconciled from the WPS অ্যাপ পরিচিতি discussions
- OFFYNEXBD remains a desktop-class office productivity suite, not a basic phone-only editor; target platforms remain Android, iPhone, Windows and macOS.
- Preserve the ten-module scope: Writer, Sheets, Slides, PDF, Fonts, AI, Cloud, Forms, Scan and Database.
- The approved brand remains logo Option 2, with the full OFFYNEXBD wordmark for suitable large placements and the symbol-only mark for compact app/icon placements.
- Writer's page must receive the largest practical phone viewport; keep the ribbon compact (about 2–3 lines), preserve the complete page/zoom controls, and do not let toolbars displace the document canvas.
- Bangla and English are first-class. Verify conjuncts, kar/fola/reph, mixed-script wrapping, PDF and print output; font embedding alone is not proof of correct shaping.
- All incomplete work must be audited and advanced in integrated batches, preserving existing features and saved data. A passing CI run or a placeholder screen is not module completion.
- Creator proof must be inside the app but **outside App Info**. The separate Creator page shows the approved portrait, full name **MD PIYARUL ISLAM**, **Founder & Original Creator**, creator statement and copyright. Do not display an address, GitHub work history or release records.

### Corrected creator-page placement
- Added `CreatorAttributionScreen` as a dedicated in-app page and a separate Home-screen action.
- App Info now contains product identity/description only; creator portrait, name, role, statement and copyright are not inside App Info.
- Added separate widget coverage for the Creator page and updated App Info tests to assert that creator ownership details are absent there.
- This supersedes earlier progress notes that incorrectly placed the creator attribution inside App Info.

### Writer keyboard regression investigation
- Run #779/#780 on commit `f4ccfabfdcc0e5e7bf5ddd9370b095a61d24664d` failed at Analyze because the new focus test had been placed outside `main()`; corrected in commit `43c99a544f4453b158eba6e85c64d898a40d4ba4`.
- Run #782 on that corrected test commit passed Analyze but failed the new focus assertion: 262 tests passed, 1 failed. The test showed that tapping the Writer page body did not put the Quill editor's FocusNode into focus; no APK was produced.
- Added a non-gesture `Listener.onPointerDown` around the Writer editor to request focus without competing with Quill's tap/selection recognizers. Source change is in commit `02d4a1629b734215b4352b234547f3f6881ee658`.
- The Creator page and App Info separation were added in commits `890e16a1e3250b6e21721b32bfc9fcca65006eb3`, `0bd96016254d1a6de223e068b3f71f981b42fcd1` and `298168f7e5f8696837cd854baed5e58fe6654eb5`.
- Latest source head at this documentation update: `298168f7e5f8696837cd854baed5e58fe6654eb5`.
- Current CI runs for this source head: #788 (run ID `44902043457`) and #789 (run ID `44902046435`); both were pending at the last check. Verify Analyze, the complete test suite, signed Android APK, signing/package checks and artifact upload on the exact final head before reporting success.
- The keyboard is **not** yet declared fixed. Even if the automated focus test passes, actual Android soft-keyboard opening, Bangla typing, selection, zoom and toolbar behavior still require physical-device acceptance.
- PR #13 remains Draft/Open and unmerged. Do not merge or claim all modules complete based on this batch.


## Latest correction — creator proof placement and Writer focus test — 2026-11-21

- The user's latest clarification is that creator/about proof must **not** be inside App Info. The earlier assistant proposal to add a separate Home/main-menu shortcut was also not accepted. No later explicit placement was found in the retrieved historical context.
- Accordingly, App Info remains product identity/description only. The standalone `CreatorAttributionScreen` component and its direct widget test are retained as prepared UI, but the Home/main-menu shortcut was removed. Its final in-app navigation placement is unresolved; do not claim the creator proof is currently accessible until the user-specified placement is known.
- No address, GitHub work history or release records are included in the creator page. The selected portrait asset remains `assets/branding/founder_profile.jpg`.
- Run #788 (source `298168f7e5f8696837cd854baed5e58fe6654eb5`) passed Analyze but failed tests: the legacy `widget_test.dart` still expected the creator name in App Info, and the focus regression test's center tap did not focus the editable input. Both expectations were corrected in later commits.
- Run #794/#795 (source `83b91c58fcec89d6c368a0195e827662a9e00451`) passed Analyze but the new Writer test failed before checking focus because the Quill placeholder is not exposed as a Text widget. This was a test-targeting error; the test now taps the actual `EditableText` descendant of `QuillEditor` and checks that field's FocusNode.
- Latest source/test commit: `895258ac6722261f7e53e1535a36c20711eabe8f`. Runs #799 (push, ID `44902715387`) and #800 (PR, ID `44902719632`) were pending at this update. Verify Analyze, all tests, signed APK, signature/package checks and artifact upload on this exact head.
- Writer focus/Android soft-keyboard behavior remains unverified until the editable-field regression test passes and the physical Android device is tested. Do not infer keyboard visibility from focus alone.
- PR #13 remains Draft/Open and unmerged. No module is declared complete by this correction.


## CI check — 2026-11-21 (latest)

- Checked the latest source head `75ebfe29bcdf1c3dd2d00dfc55b585fff1bae010`; PR #13 points to this exact commit and remains Draft/Open/Unmerged.
- Run #801 / ID `44902818365` on prior head `dd4953ee262ba0d3b29f14014d492be422346a46`: Analyze passed; 262 tests passed and one failed. The new Writer focus test incorrectly searched for an `EditableText` descendant, but flutter_quill 11.6.0 exposes the editor's own public `focusNode` on `QuillEditor`; no such descendant was found by the test.
- Corrected the regression test in commit `75ebfe29bcdf1c3dd2d00dfc55b585fff1bae010` to tap the page's `QuillEditor` and assert `QuillEditor.focusNode.hasFocus` directly. This removes the invalid EditableText assumption. It is still only a focus test, not proof that the Android OS keyboard visibly opens.
- Run #803 / ID `44903176801` was triggered for the corrected head and was still in Setup Flutter at the last check. Analyze, tests, signed APK, signature/package verification and artifact upload are not yet confirmed on this commit.
- Logo files verified present: `assets/branding/offynexbd_icon.svg` and `assets/branding/offynexbd_logo.svg`; approved founder portrait `assets/branding/founder_profile.jpg` also exists. Run #801's asset-preparation and launcher-icon generation steps passed, but a release APK has not been produced from the corrected head.
- Creator attribution component and portrait/name/role are present; App Info does not contain creator details. No approved in-app navigation route is currently connected, so creator proof is not yet accessible through the app UI.
- Do not claim Writer keyboard fixed, creator proof visible, APK ready, or any module complete until the relevant tests/build/device checks pass.


## Logo and creator-proof priority batch — 2026-11-22

### Approved logo implementation audit
- [x] Kept approved Option 2 source artwork unchanged: `assets/branding/offynexbd_logo.svg` (full wordmark) and `assets/branding/offynexbd_icon.svg` (app mark).
- [x] Home Screen and App Info use the approved app mark.
- [x] Android launch background references the generated OFFYNEXBD splash wordmark; the Android manifest uses the generated `@mipmap/ic_launcher`.
- [x] iOS LaunchScreen references the generated `LaunchImage` imageset; iOS AppIcon asset catalog exists.
- [x] Windows `app_icon.ico` and macOS AppIcon asset catalog exist.
- [x] The GitHub Actions branding step regenerates the app icon from the approved icon SVG, creates the Android/iOS splash wordmark images, and `flutter_launcher_icons` generates Android, iOS, Windows and macOS launcher icons from the same source image.
- [ ] Old-icon replacement and visual clarity still require acceptance on real Android/iPhone/Windows/macOS devices; source configuration and asset presence alone cannot prove OS launcher cache behavior.

### App Info creator proof
- [x] App Info displays the existing founder portrait asset, full name `MD PIYARUL ISLAM`, and role `Founder & Original Creator`.
- [x] Added the explicit label `Created & Developed By:` (with Bangla translation) and `© 2026 OFFYNEXBD. All Rights Reserved.`.
- [x] Updated widget tests to check English and Bangla creator attribution, copyright, portrait, and the absence of address, GitHub links, commit-history and release-record content.
- [x] No GitHub work history, commit history or release records are added to the app.

### Verification
- Source commits: `e5f2f2094a88f1ae1cd2f753e3a00cb83bce82f3` (App Info) and `60f070ba54a5694987d57f3af1e6bbae5b49d596` (tests).
- Build #904 (run ID `44939922086`) is queued for this exact head. Do not mark this batch CI-verified until Analyze, all tests, signed Android APK and artifact verification pass.
- PR #13 remains Draft and unmerged.


## Writer-Only Execution Directive — 2026-11-22
- **Current user instruction:** From this checkpoint onward, work ONLY on OFFYNEX Writer. Do not implement, modify, test for feature work, or advance Sheets, Slides, PDF, Fonts, AI, Cloud, Forms, Scan, Database, or any other module. Shared project files may be updated only when strictly necessary to record Writer progress or protect Writer compatibility.
- Complete the remaining Writer work as one coordinated, deeply audited effort; do not stop after isolated small features or ask the user to repeat this scope in a new chat.
- Target: desktop-class Microsoft Word-style Writer functionality and ribbon/options, adapted responsively for Android, iPhone, Windows and macOS. Audit the full File, Home, Insert, Layout, References, Review, View and contextual tool workflows so no required Writer capability is silently omitted.
- Preserve all existing Writer documents, Quill Delta formats, legacy records, table embed identifier `offynexbd-writer-table`, page-break embed identifier `offynexbd-writer-page-break`, images, autosave, backups, layout metadata, comments, citations, revisions, header/footer metadata and export behavior. Never overwrite unreadable user data.
- Required engineering sequence: inspect all affected Writer source/services/dependencies/tests first; design a backward-compatible integrated implementation; add regression and workflow tests; run Flutter Analyze, all relevant tests and Android build; inspect actual failures and fix them before reporting.
- **Confirmed major gap from current source audit:** the editing surface is one continuous `QuillEditor.basic` with a `CustomPaint` page background and estimated page count. This is not true Word-style content-aware pagination/flow across page boundaries. It remains incomplete and must not be described as finished.
- Other Writer areas requiring full end-to-end audit include rich text/paragraph formatting, font management and Bengali shaping, tables, images, page setup/sections, headers/footers, references/notes/TOC, review/comments/revisions, find/replace, import/export fidelity (DOCX/ODT/PDF), print preview/printing, zoom/page fit, keyboard and responsive desktop/mobile ribbon behavior.
- No unrelated module work. Do not mark Writer complete based only on a passing build or a visually painted multi-page background.


## Writer pagination regression hardening — 2026-11-22
- [x] Updated `WriterContentMetrics.estimatePageCount` to treat explicit `offynexbd-writer-page-break` embeds as structural page boundaries, including consecutive breaks and breaks in otherwise empty documents.
- [x] Added regression coverage for a single explicit break, consecutive breaks, and a trailing break; corrected the fixture to use an actual paragraph newline.
- [ ] CI/Flutter Analyze/test results for commits `873a0e6`, `f19be72`, and `3fc3cb2` have not yet been confirmed.
- [ ] This remains page-count estimation only. The editing surface is still a continuous Quill editor over painted page backgrounds; true content-aware physical page flow for text/images/tables is still a major outstanding requirement.


## Writer content-metrics fixture correction — 2026-11-22
- [x] Corrected two remaining page-count test fixtures that contained literal backslash-plus-n characters instead of actual paragraph newlines (Short paragraph and repeated Bangla lines). This ensures the tests exercise Quill paragraph boundaries rather than a single literal string.
- [x] Commit: fc047c30d5fb4f93d81513a2aa75e835b037c2ce.
- [ ] Flutter Analyze, Writer tests, full test suite and Android build on this exact commit remain unverified. No feature-completion claim is made.


## Writer CI regression repair — 2026-11-22
- [x] Latest branch CI run #1006: Flutter Analyze passed; full test suite reported 303 passed and 1 failed.
- [x] Failure isolated to the Writer heading-style widget test: the selected current value `Normal` and the `Normal` menu option are both correctly rendered, while the test incorrectly expected only one text widget.
- [x] Updated the test to expect both visible instances for `Normal`; all other menu options remain expected exactly once. No Writer production code or stored document format changed.
- [x] Test repair commit: 08ae65ae2a6612c9cceb24f5c67f3dba8d08d1e7.
- [ ] Re-run full CI on the repaired commit; keyboard integration, signed APK, install metadata, and artifact upload remain unverified.


## Writer PDF formatting parity fix — 2026-11-22

- Audited the real PDF export path against the Writer Home ribbon and DOCX export.
- Found a concrete fidelity defect: Writer can apply text highlighting and can combine underline with strikethrough, and DOCX export already preserves those attributes, but PDF export silently omitted highlight backgrounds and used an either/or decoration branch.
- Updated `lib/lib/modules/writer/writer_pdf_export_service.dart` so PDF text spans preserve Quill `background` highlight colors and combine underline + strike-through instead of dropping one.
- Added focused regression coverage in `test/writer_pdf_export_test.dart` for highlight-color mapping and combined decoration mapping.
- Commits: `d86af66daf7962da2c99e00448323eaabc714539` (PDF exporter), `9940a65655d98363a1bf381072ff1f1caaa24294` (tests).
- Verification pending: the next GitHub Actions run must pass Flutter Analyze, all tests, Android keyboard integration, signed APK build, and package verification before this change is treated as verified.
- Still not complete: real content-aware, editable page-by-page pagination. Current main editor still uses one continuous Quill editor over estimated page backgrounds; do not mark Writer complete until this is replaced or proven equivalent with preservation tests.

## Writer PDF image sizing audit — 2026-11-23
- Fixed a verified print-layout defect: embedded images previously used a fixed 430-point width, which could exceed the printable width on A5 pages or narrow custom-margin layouts.
- PDF image width now derives from the selected PDF page width minus the configured left and right margins (all in PDF points).
- Added regression coverage for A5 portrait, A4 landscape, and invalid margins that leave no printable width.
- Scope remains Writer-only. This change does not alter document Delta data or image source files.
- Commits: `6f64d3aade4826ebe7631ffb163cc5efe0486fc5`, `bb4730e573d3cbf91443109505dd3db83b86a940`.
- Validation is pending the GitHub Actions run triggered by these commits. Existing run #1014 remains independently in progress; do not treat it as validating these newer commits.

## Writer table header-row preservation — 2026-11-23
- Fixed a verified table-editing data-loss bug: opening and saving an existing Writer table previously forced `headerRow: true`, even when the saved table explicitly had no header row.
- Added a visible “First row is a header” toggle in the table editor.
- Existing tables with an explicit `headerRow: false` now retain that setting; older table data without the field keeps the backward-compatible default of true.
- Table rendering now applies header-row styling only when the setting is enabled.
- Added `test/writer_table_test.dart` for legacy default and explicit true/false metadata.
- Commits: `8630afbdb3ff13e82b50109a4daf274d34fb5118`, `57d1e4f6cb6a70e42440856625472e5ebd1f1e1c`.
- Automated validation is pending; do not treat the preceding CI run as validating these newer commits.




## Writer table interchange and editing audit — 2026-11-23
- [x] Re-inspected the current DOCX table importer, Writer table data model, editor dialog, renderer and DOCX export path together.
- [x] Confirmed the importer reads horizontal Word `gridSpan` but expands the span into empty logical grid slots (for example, a two-column merged cell becomes a value cell plus an empty cell). This preserves later column alignment, but loses the actual merged-cell structure.
- [x] Confirmed the current importer does not read Word vertical `vMerge`; vertical merge relationships are therefore not retained.
- [x] Confirmed the current Writer table embed stores a rectangular `rows` matrix of cell strings, and the dialog/renderer/exporter all iterate every grid slot as an independent cell. There is no rowSpan/columnSpan representation or merge/split action yet.
- [ ] Horizontal/vertical merge and split remain incomplete. Do not claim DOCX merged-cell fidelity until the model, editing UI, renderer, DOCX/ODT import-export and PDF rendering all preserve the same cell-span structure with legacy-table compatibility and regression tests.
- [ ] True content-aware page pagination also remains incomplete; the single continuous Quill editor and painted estimated page backgrounds are not physical page flow.
- Validation note: CI run #1021 has Analyze and the full test suite passed (304 tests), while Android keyboard integration is still running; signing, APK build, package validation and artifact upload have not yet completed.


## Writer merged-cell implementation update — 2026-11-23

Implemented on the Writer work branch (automated checks still required):
- Added a backward-compatible `merges` rectangle model to the existing `offynexbd-writer-table` embed. Legacy tables without this field continue to decode as ordinary unmerged grids.
- Added safe merge/split model operations, bounds checks, overlap checks, and preservation of text from all selected cells.
- Added Merge Cells / Split Cell actions to the Writer table editor. Row/column structural edits are temporarily disabled while merged ranges exist, preventing silent span corruption until the ranges are split.
- DOCX import now records horizontal `gridSpan` and vertical `vMerge` metadata instead of flattening merged cells into blank slots.
- DOCX export now emits HTML `rowspan` / `colspan` for the merged-cell model.
- ODT import/export now reads and writes row/column span metadata and explicit covered cells.
- Writer document table rendering now lays out horizontal and vertical merged cells; PDF export currently lays out horizontal spans. Vertical merged-cell PDF rendering still needs implementation and verification.
- Added tests for merge/split data behavior, malformed spans, DOCX horizontal/vertical import, ODT spans, ODT export, and DOCX export.

Not yet complete or verified:
- CI must pass on the latest branch head before accepting these changes.
- PDF vertical spans still need a proper layout implementation and test.
- Confirm DOCX exporter actually round-trips both span directions with the selected DOCX library; automated export test is included for verification.
- Verify table editor preview/selection UX and row/column operations after split on Android.
- True content-aware Writer pagination remains a separate confirmed blocker; the editor is still based on one continuous Quill document with estimated page backgrounds.
- Do not mark Writer complete or move to another module until these items and the remaining Writer requirements are verified.


## Verified Writer PDF merged-cell checkpoint — 2026-11-23

- [x] Implemented PDF table layout using physical cell rectangles so horizontal and vertical merged ranges are painted once at their combined width/height.
- [x] Added regression tests for a vertical merge and a combined horizontal+vertical merge.
- [x] Corrected the PDF widget sizing API after Analyze identified that `pw.Positioned` does not accept width/height; dimensions now belong to its child `pw.Container`.
- [x] Final commit: `42f22fdfbf3667d9c02f701a539f60dc3d161ff7` — “Fix PDF positioned cell sizing API usage”.
- [x] GitHub Actions Build #1075 (run ID `45134469980`) completed SUCCESS on that exact commit: Flutter Analyze, full automated tests, Android keyboard integration test, signing-key checks, Android release APK build, APK signature/install-metadata verification, signing-file cleanup, source save, package-content verification and artifact upload all passed.
- [x] Artifact `OFFYNEXBD-Android-APK` uploaded (143,780,014 bytes; not expired at verification time).
- Run: https://github.com/Digital24Online/OFFYNEXBD/actions/runs/45134469980
- [ ] This CI success verifies source analysis/tests/build, not real-device print appearance, physical Android keyboard visibility, or complete Writer feature parity.
- [ ] True content-aware page-by-page editing/pagination remains the major confirmed blocker: the editor is still one continuous Quill document with estimated page backgrounds.
- [ ] Continue Writer-only work. Do not modify or advance other modules.

## Anti-repeat execution protocol — 2026-11-23

- Before changing code, inspect the complete affected implementation path and its related tests together; record confirmed findings and all dependent files in one audit.
- Group mutually dependent fixes into one backward-compatible change set instead of repeating narrow patch cycles.
- Add regression tests for each discovered defect in the same batch; run Analyze and the full relevant test suite once after the integrated changes.
- If CI fails, inspect the exact failing job/log and fix the root cause plus its regression test before triggering another verification run. Do not rerun unchanged failing code or repeat a fix already included in the current head.
- Verify the final workflow run against the exact source commit; check every stage and artifact metadata before reporting.
- Keep this progress file updated with the final commit, run ID, results, unresolved risks and next consolidated task so a new chat can resume without re-auditing completed work.
- Never call Writer or any module complete based only on a green build; use explicit functional acceptance criteria and real-device checks where automation cannot establish behavior.


## Writer pagination architecture audit — 2026-11-23

### Confirmed source-level facts
- [x] Re-read the live Writer editor initialization, Quill controller lifecycle, autosave/dispose path, viewport layout, editor widget tree, content metrics and page painter together.
- [x] The editor owns exactly one canonical `QuillController` for the full document. Autosave, backup, revisions, comments/selection offsets, DOCX/ODT import-export and PDF export all depend on its single Delta and offsets.
- [x] The editing viewport places one `QuillEditor.basic(expands: true)` inside one continuous content region. The page canvas height is `displayHeight * estimatedPageCount`; `_WriterPagesPainter` only paints repeated page rectangles behind that editor.
- [x] Page margins are applied once as padding around the entire continuous editor, not independently at each physical page. Therefore text on later visual pages does not receive true per-page top/bottom margin behavior.
- [x] `WriterContentMetrics` uses `TextPainter` estimates and fixed image/table height assumptions; it is not the actual Quill render layout and cannot determine exact visual line/paragraph/table/image page boundaries.
- [x] Explicit page-break embeds are persisted in the canonical Delta and must remain supported as user-authored hard breaks.

### Architectural decision — prevent data loss and repeat work
- Do not split the saved document into multiple independent Quill documents/controllers as a quick UI patch. That would require lossless bidirectional Delta/selection mapping and coordinated autosave, undo/redo, revision, comment, table-edit and embed handling; naïve splitting risks corrupting existing documents.
- Do not insert automatically generated page-break embeds into the saved Delta. Generated layout boundaries must not become user content or accumulate after repeated edits/reflow.
- The next pagination implementation must keep the existing canonical Delta and legacy embed identifiers intact, derive a separate page-layout projection, preserve selection/offset mapping across page boundaries, and treat text, images, tables and explicit page breaks consistently.
- It must apply page margins per physical page and reflow after edits, font/size/style changes, page-size/orientation/margin changes, zoom changes and embed/table edits.
- Add integration tests proving that edit/save/reopen, undo/redo, selection, comments/revisions, manual page breaks, images, merged tables and DOCX/ODT/PDF export remain lossless before replacing the existing editor surface.

### Current acceptance status
- [x] Build #1075 verifies the preceding PDF merged-cell source on commit `42f22fdfbf3667d9c02f701a539f60dc3d161ff7`.
- [ ] True physical page flow is not implemented; this audit confirms the gap and defines compatibility constraints, not completion.
- [ ] Next Writer-only engineering batch: implement and test the canonical-Delta-to-page-layout projection and editing/selection synchronization as one integrated change. Do not change unrelated modules.


## Writer Canonical Delta Page Projection — 2026-11-23

- Added `writer_page_projection.dart`: a non-destructive projection of the existing canonical Quill Delta into explicit page segments. Each projected operation retains its original Delta operation index, UTF-16 document offset, length and original attributes/embed data.
- Explicit page-break embeds are preserved as source operations; trailing and consecutive breaks retain their empty following pages. Offset-to-page lookup defines boundary behavior for selection synchronization.
- The projection is deliberately limited to explicit page breaks. It does not pretend estimated text metrics are exact automatic pagination, and it does not split or rewrite saved Delta content.
- Added unit tests for Bengali text offsets, image/page-break embeds, operation ordering, empty/trailing/consecutive pages, offset lookup and source immutability.
- Commits: `5ca0d6ddcd2e56711ed675f1f7686a9d34eabb15` (projection model), `ba1f6b817f3622cbbb831cafb888740f9f4e7c65` (tests and corrected boundary expectation).
- Initial PR CI attempts were cancelled by the workflow's concurrency rule while these two rapid commits were landing. No Analyze/Test/Android result is claimed for this batch yet; rerun a single stable head commit and inspect the exact job results before proceeding.
- Important: this is a tested-design foundation, not yet the finished paged editing surface. Automatic page layout, per-page margins, actual Quill render measurement, caret/selection synchronization, and real-device Bengali layout verification remain open.


## Writer page projection immutability hardening — 2026-11-23

- Re-inspected the canonical Delta page projection after adding source-operation/UTF-16 offset mapping.
- Found a subtle compatibility risk: the projection wrapped only the outer operation map as unmodifiable. Nested attributes, list values and embed payload maps still referenced mutable objects from the original Delta, so later mutation could silently change the supposedly stable projection.
- Added recursive immutable snapshots for nested maps and lists; source Delta remains untouched and the projected operation data can no longer be mutated through nested references.
- Added regression coverage proving later source mutations do not change projected formatting attributes or embed payloads, and nested projected maps reject writes.
- Commits: `6dd7d2b3267e2797eb0553270be0953afdea8c48` (implementation), `1c98d1b163dcde5d4ea81a5eb432c56a1a3a4d51` (tests).
- CI is pending for the exact latest branch head. Do not treat earlier Build #1085 as validation for these new commits.
- This is projection data-integrity hardening only; true content-aware physical pagination, per-page margins and live caret/selection synchronization remain unfinished.


## CI failure root-cause fix — 2026-11-23

- Checked latest workflow runs #1086–#1090 and inspected the exact failed Analyze log for #1090.
- Root cause: the new recursive snapshot helper was inserted between a library-level `///` comment and the first class, so Dart reported `dangling_library_doc_comments` at `writer_page_projection.dart:1:1`; Analyze correctly failed.
- Fixed by converting the helper's leading comment to an ordinary implementation comment, leaving the class documentation attached to the class.
- Fix commit: `dde7710bf7b7d4f4faa9ca9975532948e1daa008`.
- Runs #1086/#1087/#1089 were cancelled by branch concurrency while commits were landing; #1088 and #1090 failed at Analyze with the same lint. No test/build/artifact result exists for the latest immutable-snapshot changes yet.
- A new exact-head CI run is required to validate Analyze, all tests, keyboard integration, APK signing/build and artifact upload.


## Writer measured automatic page-layout batch — 2026-11-23

- Added `writer_automatic_page_layout.dart`, a non-destructive measured layout projection that uses Flutter `TextPainter` line metrics instead of estimating the entire document as one aggregate height.
- The projection packs visual text lines onto page-height budgets, keeps each line fragment mapped to its source Quill operation and UTF-16 document offset, preserves inline style-run boundaries, and treats image/table embeds as indivisible mapped blocks.
- Explicit page-break embeds remain hard structural boundaries; trailing explicit breaks preserve the following empty page. Invalid dimensions are rejected and empty documents still produce one page.
- Wired the measured page count into the Writer canvas page-background painter. The canonical Quill Delta, single editor/controller, autosave format and saved document data remain unchanged.
- Added focused tests for Bengali wrapping, formatted source-operation mapping, explicit/trailing page breaks, image/table embeds, invalid dimensions and empty documents.
- Source commits: `ca66f8ba587613c421d9f2fb3c8a47a9c6006362`; tests: `8b85f5721f8b9c46778525c1285bd6704977e997`; Writer canvas integration: `2f97c5820fabcb22d7e19f3763086578e51d3324`.
- [ ] Flutter Analyze, focused tests, full Flutter test suite, Android keyboard integration and signed APK workflow must pass on the final exact branch head before this batch is accepted.
- [ ] This is a measured pagination foundation and improves visual page-count calculation; it does **not** yet implement physical per-page Quill editing, per-page margins, automatic caret/selection transfer between page surfaces, or actual rendered image/table splitting. Those remain blocking Writer completion gates.


### Measured pagination projection follow-up — 2026-11-23

- Hardened page-start offsets for long paragraphs that wrap across multiple pages inside one Delta text operation; page boundaries now begin at the actual UTF-16 offset of the first line on the next page.
- Added `pageIndexForOffset` to map a canonical caret offset to the visual page, with boundary offsets assigned to the following page and document-end offsets retained on the last page.
- Added regression assertions for page-boundary offsets and source-operation offsets.
- Follow-up commits: `811ea71095cac585d1a25429ff87291a364fb161`, `f1302d9d390a04939781285a2a9c2993e241ce0b`, `41b58bed695b8eb0f46414589bf39cb1d0fff803`, `bb3b610f15aa748eae34f6553c2cb307b76152aa`, `5a6a7e30084d8dfbb13bfa9a24cc1656e058a7b1`, `d027c7368c386665fe6503304829ff2674410a4c`.
- Multiple interim Actions runs were cancelled by branch concurrency while the integrated batch was being committed. Only a completed run on the final exact head can verify this batch.


### Analyze failure and API correction — 2026-11-23

- Build #1113 (run ID `45202236962`) reached Flutter Analyze and failed before tests.
- Exact log findings: Flutter 3.50.1 `LineMetrics` does not expose `startIndex/endIndex`; the initial projection used those unavailable getters and had related inferred numeric-type errors. Two unused imports were also reported.
- Replaced unavailable line indices with Flutter `TextPainter.getPositionForOffset` + `getLineBoundary`, retaining UTF-16 source-run mapping. Corrected integer/double conversions and removed unused imports.
- Fix commits: `548fcc5bc3a60552e1610c889dddd9825d8732e6`, `cb9ffbee0695a838091ff4ffd8b6f02e5a946d1c`, `3852affeb377d58a65d6420cca37de3a3a8181cd`.
- [ ] Re-run Analyze and the complete test/build workflow on the latest exact head; the earlier failed run is not verification.

### Paragraph-style pagination follow-up and Analyze correction — 2026-11-23

- Extended measured paragraph layout to account for Heading 1/2/3 font scaling, paragraph indent, list indent, text alignment, explicit RTL/LTR direction, monospace code blocks and combined underline/strike decoration.
- Added regression tests for heading line height and indentation wrapping.
- First exact-head CI attempt (#1126/#1127, SHA `c1826d66859961ccf86e63eb1947ae137529d913`) failed at Analyze. Inspected the actual logs: the paragraph `attributes` variable was declared inside a conditional but referenced by the newline/block-attribute path outside that scope.
- Corrected the scope by extracting operation attributes before the conditional. Fix commit: `eaa463a46fcdd7fa4c8a1c7d8d47f8c02c114829`.
- [ ] Re-run Flutter Analyze and tests on the exact fix commit; no green CI result is available for this correction yet.
- [ ] This remains a measured layout projection only. Physical page-by-page editing, per-page content margins, caret/selection synchronization between page surfaces, and real rendered image/table splitting remain unfinished.


## Android emulator CI isolation — 2026-11-23

- Inspected failed Android keyboard integration logs for Build #1128 (run ID `45216674647`) and #1130 (run ID `45216776944`).
- #1128: emulator booted and the debug APK built, but installation/Flutter Drive did not complete before the 20-minute action timeout. #1130: the emulator runner timed out waiting for emulator boot. Both runs had already passed Flutter Analyze and the full Flutter test suite.
- Root cause is the hosted Android emulator/Flutter Drive stage, not a Dart Analyze or unit-test failure. The release APK stage never started in either run.
- Workflow commit `4cf27cdea2c48ba3a07d6de6aa50f8325cb95483`: run the Android emulator keyboard smoke test on pull-request validation only. Push and manual workflow-dispatch runs skip this unstable hosted-emulator stage and continue through signing, release APK build, signature/install-metadata checks and artifact upload. The Flutter Analyze and full unit-test steps remain required on every run.
- This isolates release APK generation from emulator boot/install instability; it does not claim the physical Android keyboard test passed. Keep real-device keyboard verification open.
- The workflow change must itself pass on its exact commit before relying on it for an APK artifact.


## Writer blank-paragraph pagination correction — 2026-11-24

- Re-inspected the measured layout projection and found that empty paragraphs (consecutive newline operations) were discarded by an early return in paragraph flush. This under-counted vertical space and could place following content on the wrong visual page, especially in Bengali documents with intentional blank lines.
- Updated the projection to retain a source-mapped fragment for each empty paragraph, consume the correct line height, respect Heading 1/2/3 line-height scaling, and preserve canonical UTF-16 offsets without inserting or changing saved Delta operations.
- Added regression tests for blank paragraphs crossing a page boundary and blank heading line height.
- This corrects measured page-count/layout projection only. It does not yet provide a separate physical Quill editing surface or per-page margins/caret transfer; those remain blocking Writer completion gates.
- Exact-head Analyze, full Flutter tests, keyboard integration, signed APK and artifact verification are pending.


### Blank-paragraph test fixture correction — 2026-11-24
- Corrected the new regression test literals to contain actual Dart newline escapes rather than literal backslash-plus-n characters. The test now exercises real empty paragraphs and the intended page-boundary behavior.
- Exact-head CI is running; no result is claimed until it completes.


### Automatic page-end caret mapping correction — 2026-11-24
- Exact-head CI for commit `df4c45d` exposed one failing Writer regression: when multiple page boundaries shared the document-end offset, caret lookup returned the earlier matching page instead of the final page.
- Updated `pageIndexForOffset` so a clamped document-end offset always resolves to the final visual page; ordinary automatic boundaries still resolve to the following page.
- Added a regression test for consecutive explicit page breaks and the final-page caret position. This is a targeted pagination correctness batch; the broader physical per-page editor, independent page margins, and caret/selection transfer remain open and are not represented as complete.
- New exact-head CI result is required before this correction is considered verified.


## Writer CI retry and explicit-break regression hardening — 2026-11-24

- Inspected the exact failed PR Build #1145 log. Flutter Analyze and the full Flutter unit-test suite passed; the Android keyboard integration step failed before the test APK could build because Maven Central returned HTTP 429 while Gradle resolved Kotlin plugin artifacts.
- Updated the PR-only keyboard integration command to retry up to three times only for transient Gradle dependency/network resolution errors, with 30-second then 60-second waits. Non-network test failures still fail immediately; this does not mask assertion failures.
- Corrected the consecutive-page-break regression fixture to use an actual newline character rather than a literal backslash-plus-n sequence. Strengthened the test to verify canonical UTF-16 document length, adjacent page range boundaries, and final-page caret lookup.
- This batch improves CI resilience and test validity; it does not implement true physical per-page Quill editing, independent page margins, or live cross-page caret/selection transfer. Those remain open Writer completion requirements.
- Exact-head Analyze, all Flutter tests, PR keyboard integration and release APK validation must be checked after this commit.


## Writer integrated regression and Android emulator stability batch — 2026-11-24

- Inspected PR Build #1147 job logs after the earlier Gradle HTTP 429 retry was added. Flutter Analyze and the complete Flutter unit-test suite passed; the PR-only Android keyboard integration step failed before its test script ran.
- The Android 35 TCG emulator took about 493 seconds to boot, then the runner's own initial `adb shell input keyevent 82` failed with `Broken pipe (32)` / ADB exit code 224. This is an emulator/ADB startup failure, not a Writer test assertion.
- Updated the emulator configuration to use the action's supported `cores`, `ram-size`, `heap-size`, `emulator-boot-timeout`, and `disable-spellchecker` inputs. It now uses 2 cores, 3 GB RAM, a 512 MB heap, and a 900-second boot allowance rather than overriding the emulator with 4 cores and 4 GB RAM on a software-emulated hosted runner.
- Added a Writer page-projection regression for supplementary Unicode (emoji) so UTF-16 offsets used by Quill selections remain consistent across explicit page-break boundaries.
- This is one coordinated reliability/correctness batch. It does not close the major Writer completion gate: the current screen still has one continuous Quill editing surface over painted page backgrounds. True per-page editing, independent page margins, cross-page caret/selection transfer and real image/table flow remain unfinished and must not be marked complete.
- Re-run Analyze, all tests, PR keyboard integration, signed APK verification and artifact upload on this exact commit before accepting the batch.


## Writer CI shell-script correction — 2026-11-24

- Audited the exact latest PR #13 head before continuing: `2423567bab43a9b58ee81726dc5a2c956f9c7b51`.
- Build #1149 / run `45341791585`: Flutter Analyze and the full configured Flutter test suite passed. The Android keyboard integration stage failed after the emulator booted because the emulator action executed the multi-line `script: |` block as separate `sh -c` commands; the retry loop stopped at `Syntax error: end of file unexpected (expecting "done")`. Signing, release APK, package verification and artifact upload were skipped as designed after the integration failure.
- Moved the retry logic into `.github/scripts/run_writer_keyboard_test.sh` and changed the emulator action to invoke the script as one Bash command: `bash .github/scripts/run_writer_keyboard_test.sh`.
- Fix commits: `02e1e69b930b75d86b1fee91c52b348cb29d7db2` (script), `578b13c8d8ab3b6c461b955ddf0cf4027d14a716` (workflow invocation).
- [ ] A new run on the exact latest head must pass Analyze, full tests, Android keyboard integration, signed APK, signature/install metadata, package verification and artifact upload. No success is claimed yet.
- [ ] This fixes the CI shell invocation only. True physical per-page Quill editing, per-page margins, cross-page caret/selection synchronization, image/table flow, ribbon end-to-end coverage and real Android/Bangla/printer acceptance remain open.


## Writer pagination regression coverage expansion — 2026-11-24

- Added regression tests in `test/writer_automatic_page_layout_test.dart` for UTF-16 source-offset mapping across formatted runs and multiple pages (including a supplementary-plane emoji), indivisible image placement when remaining page space is insufficient, and explicit page-break offset continuity.
- Test commit: `fccd0b0f1a0051af4c4d6dfc13dfde87494c0c66`.
- CI run #1155: `45386800138` was queued for this test commit; test outcome is pending and must be checked before treating the additions as validated.
- Run #1153 (`45385865749`) on the preceding commit had Flutter Analyze and Flutter Tests passing, while Android keyboard integration was still in progress at the last check; it has not yet produced an APK result.
- Important scope remains unchanged: measured page layout currently draws page boundaries while a single continuous Quill editor owns editing. This is not yet true per-page editing. Per-page controller/selection/caret synchronization and physical page-flow rendering still require implementation and Android acceptance testing. Do not mark Writer complete from the layout tests or CI build alone.

## Writer measured-projection regression correction — 2026-11-25

- Re-checked the exact latest projection test source and found the new measured-layout tests used double-escaped newline literals (`\\n`) in three fixture strings. Those values represented a literal backslash plus “n”, not an actual newline, so they did not exercise paragraph termination as intended.
- Corrected the fixtures to Dart newline escapes (`\n`) in the source text and mismatched-length guard test. Existing production code and saved Delta formats were not changed.
- This correction makes the automatic-page projection tests exercise real paragraph boundaries. It does not claim physical page-by-page editing is complete; the canonical editor remains continuous and independent per-page margins/caret synchronization remain blockers.
- Exact-head Analyze, all tests, and Android keyboard integration must be checked on the resulting commit.
## Writer canonical-offset location mapping — 2026-11-25

- Extended the measured page projection with `locationForOffset`, returning the visual page, page-local offset, projected operation index, original Delta operation index and operation-local UTF-16 offset.
- Boundary behavior selects the following fragment when an operation is split across visual lines/pages, while the document-end caret remains mapped to the final fragment. Empty pages safely return a page location without a source operation.
- Added regression coverage across automatic page boundaries and final document end. This provides the source mapping needed by a future synchronized paged editor; the live screen is still using one continuous Quill editor, so this is not yet the page editor itself.
- Exact-head CI and physical Android editing/selection checks remain required.

- Follow-up source review: corrected the new `locationForOffset` regression fixture to use a real Dart newline escape, ensuring its paragraph/page-boundary assertion exercises the intended two-paragraph document.


## Compact Writer table editor test — 2026-12-01

- Inspected Build #1252 (run `46610517764`) and its exact Flutter test log. Analyze passed; 354 tests passed and one compact-phone Writer table test failed.
- The failed hit test showed the table Edit button at a widget-tree position but outside the active Quill hit-test viewport. The previous test incorrectly dragged the outer `InteractiveViewer`; the actual document content is hosted by QuillEditor, which owns the internal scrollable.
- Updated the compact viewport regression to drag `QuillEditor` upward, then assert the Edit button is within the 640 px viewport before tapping it. This keeps the test exercising a real user gesture and does not silence hit-test warnings.
- Fix commit: `836cd1e407c20a8208ddc91f593a1fc6aa0fda2b`.
- Build #1254 / run `46611450448` is in progress on this exact head. Analyze, full tests, Android APK signing/build and artifact upload are not yet verified.
- This is a test-interaction correction only. The major Writer gates remain open: physical page-by-page editing, actual content flow across pages, image wrap/shape controls, full table feature parity, end-to-end ribbon commands, Bengali output fidelity and Android device acceptance.


## Writer execution checkpoint — 2026-12-01 (latest verified)

- Latest branch commit: `5a978119681d13292b3df2d059dbeb2cf765aae1` (DOCX no-wrap applies explicit WordprocessingML `w:noWrap` to every table cell; regression fixture covers multiple cells).
- Push workflow run #1320 (`46633187223`): **success**. Flutter dependency setup, Analyze, full Tests, Android release APK build, release APK signature/install-metadata verification, package-content verification, and APK upload all succeeded.
- Verified artifact: `OFFYNEXBD-Android-APK`, artifact ID `15481312421`, created 2026-12-01 11:15 UTC, expires 2026-12-15 11:14 UTC.
- PR workflow run #1321 (`46633203952`): Analyze, Tests, APK build, signature verification, package verification, and APK upload succeeded; Android keyboard integration test was still running at checkpoint. The push run skipped that integration test, so do not mark it verified until PR run completes.
- This APK is current for commit `5a978119681d13292b3df2d059dbeb2cf765aae1`; it is a usable test build, but it does **not** mean Writer A–Z is complete.
- Remaining major Writer gaps remain: real page-by-page editable surfaces/content-aware pagination; image resize/crop/alt text and Word-style wrap/position/layering; shapes and formatting controls; full review/track-changes and live TOC/true footnote-endnote layout; further round-trip/export and Bengali print fidelity verification; mobile bottom-toolbar interference.
- Continue in this same branch/PR. No duplicate implementation of already completed DOCX/PDF/table wrap work. Verify keyboard integration CI and then continue grouped A–Z feature implementation with regression tests.

## Writer execution checkpoint — 2026-12-01 (PR #13 / run #1330)

- PR workflow run #1330 (`46649802677`) used commit `a59e1129e705cb00a69696b6c661511b370d3266`. Flutter Analyze, the full Flutter test suite, signed Android APK build, signature/install-metadata verification, package-content verification and APK artifact upload all succeeded.
- Uploaded artifact: `OFFYNEXBD-Android-APK`, artifact ID `15489953243`, size 53,260,023 bytes. This artifact is from the exact PDF header/footer page-field change, but the PR workflow overall is marked failed because the final Android keyboard integration test lost its emulator.
- Keyboard integration log confirms the test reported “Android software keyboard opens from Writer title and document body” as passing. Immediately afterward ADB reported `emulator-5554 offline`; the runner then printed “0 tests passed / No tests were found” and exited 79. This is an emulator/ADB result-forwarding failure after the keyboard assertions, not an assertion failure.
- Hardened `.github/scripts/run_writer_keyboard_test.sh` in commit `998db2f8f295b43c6595ed62dfd090a0d4e5b800`: bounded ADB reconnect/recovery and one narrowly gated retry are now attempted only when the named keyboard test reported passing and the runner then reported no tests found. Genuine assertion failures still fail immediately; the retry cannot silently convert them into success.
- Push workflow run #1329 (`46649796593`) completed successfully on the prior source head, including APK upload. PR run #1330 must be rerun on the new script commit and its keyboard integration result must be checked.
- The new artifact is usable for Android testing, but it is not evidence that Writer A–Z is complete. Physical page-by-page editing, image resize/crop/wrap/position/layering, shapes, advanced table controls, true footnote/endnote placement, live TOC/page references, review/track-changes and Bengali print fidelity remain open.


## Writer execution checkpoint — 2026-12-01 (shape/table/export batch prepared)

- Rechecked PR #13 head `9159a603a30e34039629f232e4106d091ea383f3`. The preceding PR keyboard run failed during APK installation because the emulator's Android PackageManager/ActivityManager services restarted (`Can't find service: package`); the app test did not reach its assertions.
- Re-ran the failed PR job (run `46687646490`). On the retry, Flutter Analyze and the complete Flutter Test Suite passed. At this checkpoint, Android NDK installation and the signed Release APK build were still running; keyboard integration had not yet been revalidated.
- Committed the coordinated source/test/CI batch as `2aa7e3c59a1d64d2bd47229e891fdfa64564cc89`: shape left/center/right alignment in shape data and editor UI, PDF/DOCX alignment export and shape-export regression tests; shape height metric regression; merge-aware table append/insert/delete controls and merge metadata updates, with merged-cell UI/model tests.
- The commit also retries the narrowly identified Android PackageManager restart during test APK installation (without retrying genuine assertion failures), reduces software-emulator allocation to 2 cores / 3 GB RAM / 512 MB heap, and ensures keyboard script/integration-test path changes trigger PR workflows.
- PR run `46699986472`: Analyze passed; 373 tests passed and one new shape-height metric test failed because its expected absolute total omitted the blank-paragraph baseline. The merged-table UI/model tests and PDF/DOCX shape export tests passed. A focused correction is being committed; signed APK, signature/package verification, artifact upload and keyboard integration still require exact-head verification.
- Writer is not complete. Outstanding major gates include true page-by-page editable surfaces and content-aware pagination; image alt text, Word-style text wrapping/anchoring/layering; floating/anchored shapes, connectors and grouping; live TOC and true footnote/endnote layout; track changes; Bengali ligature/kar/fola print fidelity; complete import/export round trips; and Android device acceptance including the mobile bottom-toolbar interference.


## Writer shape-height test expectation correction — 2026-12-01

- Inspected PR run `46699986472` test logs. Flutter Analyze passed; merged-table structural-action UI/model tests and both PDF/DOCX shape export tests passed. The suite reported 373 passed / 1 failed.
- The only failure was the new shape-height metric test expecting the raw shape height plus padding, while the estimator also includes its documented empty-paragraph baseline. Production metrics were correct; corrected the regression to compare the 156 px height delta between 24 px and 180 px shapes and assert both estimates are positive/increasing.
- The exact-head test suite must be rerun before accepting the correction. No release APK or keyboard integration success is claimed for commit `2aa7e3c`.

## 2026-12-01 — Android keyboard CI recovery
- Latest PR run completed Flutter Analyze, all 374 Flutter tests, signed Android APK build, release certificate/install metadata verification and artifact upload successfully.
- Android keyboard integration failed with exit 124 after the emulator's SystemUI reported an ANR during/after debug APK installation. The emulator remained connected, but Android system services became unresponsive; this is an emulator resource/stability failure, not a reported Flutter assertion failure.
- Increased hosted Android emulator allocation from 2 CPU cores / 3072 MB RAM / 512 MB heap to 4 cores / 4096 MB RAM / 1024 MB heap to reduce software-emulation pressure. Integration remains a required gate and must pass before acceptance.
- Writer remains incomplete; APK build success alone is not Writer completion.

## 2026-12-01 — Writer image accessibility (prepared; verification pending)
- Prepared per-image alternative text editing with a 250-character limit, persistent metadata in Writer document metadata, and screen-reader semantics on the editable image surface and print preview.
- Prepared preservation of image descriptions when crop/resize creates a replacement image.
- Prepared DOCX image description export/import using Word drawing metadata and ODT export/import using the ODF frame description attribute; XML/HTML attribute escaping is covered by regression tests.
- Prepared DOCX/ODT import/export round-trip tests for Bangla image descriptions. These changes are not yet committed or test-verified; do not mark complete until Analyze, all Flutter tests, signed APK verification and Android keyboard integration pass on the exact commit.
- Tagged PDF/ PDF-UA image accessibility is not included in this change and remains separate.


## Writer image-editor CI timeout correction — 2026-12-03

- Latest checked PR workflow Build #1414 / run `47143430331` on head `9727fdb3fd939450812f1aaa53d75f3bc129bef9`: Flutter Analyze passed; 380 tests passed and the Writer image-editor controls widget test timed out after 10 minutes. APK build, signature/package checks and artifact upload were skipped. Push Build #1413 / run `47143416821` also failed at the same test stage.
- The timed-out widget test generated and decoded a real file image even though it only needed to assert crop/resize/rotation controls. Updated it in commit `5c843a42fa7d4f009a63472c51ff47347721962d` to exercise the dialog's missing-image fallback while testing the controls, avoiding unnecessary asynchronous file-image decoding in the widget test. Image processing itself remains covered by separate real-image unit tests.
- [ ] Re-run Analyze, all tests, Android keyboard integration, signed APK build, signature/install metadata, package verification and artifact upload on the resulting exact PR head. This test correction is not yet CI-verified.
- Writer remains incomplete: true page-by-page editable pagination, image wrap/anchor/layering and broader formatting, shapes/connectors/grouping, complete table parity, live TOC and true footnote/endnote placement, track changes, Bangla visual/print fidelity, ribbon end-to-end audit and Android device acceptance remain open.

## Writer shape-label alignment batch — 2026-12-03 (verification pending)

- Added a separate shape-label text alignment property (left/center/right/justify), preserving the existing independent shape-block alignment property and defaulting older saved shapes to centered label text.
- Added the control to the Insert/Edit Shape dialog and applied it in the live Writer embed.
- Updated PDF and DOCX shape export paths to preserve label text alignment; DOCX uses a full-width inner label container so text alignment is not overridden by flex centering.
- Added model normalization/round-trip assertions, DOCX output alignment assertion, PDF export fixture, and an Insert-ribbon widget test that creates a shape with right-aligned label text.
- Latest source batch commit: 5739cf8bafc4af3775975d0869941cc09107688c; latest widget-test commit: 6b9532b9f5fe97734c44a8ee706f1a89a5591a1b.
- Latest push workflow run #1442 (47161193192) was queued at this checkpoint; exact-head Analyze, full tests, Android build/signature/package checks and keyboard integration are not yet verified. Do not mark this batch complete until the latest head's CI is finished.
- This is a focused shape-label formatting improvement, not completion of the broader shape system. Still open: true page-by-page editable pagination, image text wrapping/anchoring/layering, live TOC and true footnote/endnote placement, track changes, full DOCX/ODT section fidelity, Bangla print visual verification and Android device acceptance.

## Writer execution checkpoint — 2026-12-03 (PR #13 exact-head CI completed)

- Exact PR head tested: `93c63824ec4bccac70a81da968663ebd95fd2764`.
- PR workflow run #1453 / run ID `47162394217`: **success**. Flutter Analyze, complete Flutter Test Suite, signed Android APK build, signing certificate/install-metadata validation, package-content validation, APK artifact upload, and Android keyboard integration test all completed successfully.
- Verified artifact: `OFFYNEXBD-Android-APK`, artifact ID `15755680589`, size 53,396,205 bytes; SHA-256 `c12e254418c2c35f91d10f3ef410d647951ae9736892355457b8dfba62e248fc`; created 2026-12-03 17:34 UTC; expires 2026-12-17 17:34 UTC. Artifact is tied to the exact head above.
- This closes the CI verification gate for this source head only. It does **not** close Writer feature-completion or real-device acceptance.
- Reconfirmed unresolved implementation gap: `insertNote` currently inserts a superscript text marker and appends a plain `Footnote n:` / `Endnote n:` paragraph to the document body. It is not a true page-bottom footnote or a dedicated endnote data model; DOCX/PDF export has no verified native footnote/endnote structure for this path.
- Reconfirmed unresolved pagination gap: the canonical editing surface remains one continuous Quill document; measured page projection and painted page boundaries do not yet provide independent editable pages with synchronized caret/selection and real page flow.
- Continue Writer-only scope in this PR. Prioritize a correct, backwards-compatible footnote/endnote representation and export strategy only after tracing the document codec, Quill embed rendering, DOCX package assembly and PDF pagination. Do not claim native note placement until both on-screen layout and exported files are verified.
- Other remaining acceptance gates remain open: full ribbon command end-to-end audit/no-op removal; image wrap/anchor/layering; table/shape parity; revision tracking; DOCX/ODT round-trip; Bengali shaping and print fidelity; Android physical-device acceptance and mobile bottom-toolbar usability.


## Writer ODT shape interchange hardening — 2026-12-04 (exact-head CI pending)

- Repaired the ODT shape import path to read the shape's graphic style, fill/stroke colors, width/height and rotation, and rebuild a native Writer shape embed instead of dropping the drawing object.
- Added stable Writer-owned ODT shape-name metadata so the five supported shape kinds (rectangle, roundedRectangle, ellipse, line, arrow) survive export/import instead of collapsing rounded rectangles to rectangles and arrows to lines.
- Expanded the ODT round-trip regression to cover all five shape kinds and assert ellipse text, dimensions, fill/stroke colors and rotation.
- Source/test commits in this batch: 3fff700ba48b7b5c15a89c1a714256c4099b4229, 7473a7a44b0868cae84ad70900bee7b29dd313d3, f341bd65e2a06a987c736c04c4461ee349409b14, 410a8ae833997658381819ec395576ef89242dea.
- The clean ODT importer/exporter implementation is now on the PR branch head 410a8ae833997658381819ec395576ef89242dea; exact-head Analyze, full Flutter tests, signed APK/package checks, and Android keyboard integration must all pass before verification.
- The current Android keyboard integration job on the preceding tested head completed APK build, signature/install-metadata verification, package verification and artifact upload, but keyboard integration was still running at the last poll.
- This does not close the broader Writer gaps: continuous Quill editing rather than independently editable pages; true image text wrap/anchoring/layering; native footnote/endnote layout; track changes; complete DOCX/ODT parity; Bengali shaping/print fidelity; full ribbon end-to-end audit; and physical Android acceptance.


## Writer execution checkpoint — 2026-12-04 (PR #13 exact-head verification)

- Exact branch: `work/writer-sheets-pdf-scan-completion-20261120`.
- Exact tested head: `83b3f4d26145c9b8daea17d4d538c81c8983287b`.
- PR #13 remains open and Draft; no merge performed.
- PR workflow Build #1534 / run ID `47397293704`: **SUCCESS** on the exact head. Flutter Analyze, complete Flutter Test Suite, signed Android APK build, signing certificate/install metadata checks, package-content verification, artifact upload, and Android keyboard integration all passed.
- Verified artifact: `OFFYNEXBD-Android-APK`, artifact ID `15876667599`, size 53,420,391 bytes; created 2026-12-04 18:32 UTC; not expired at verification time.
- Changes included in the exact tested head: preserve selected text when inserting footnote/endnote references; calculate the footnote insertion position relative to its containing paragraph; add regression coverage for note offsets; add safe image upscaling with aspect-ratio and output-dimension bounds; add horizontal/vertical image flipping and pixel-orientation tests.
- This closes CI verification for this exact source head only. It does **not** establish full Writer completion or physical-device acceptance.
- Confirmed remaining Writer acceptance gates: real independent page-by-page editable flow (the current Quill editor is still continuous with a measured visual page projection); native page-bottom footnotes and a true endnote model/export; complete ribbon command end-to-end audit; true image text wrapping/anchoring/layering; complete table/shape parity; track changes; full DOCX/ODT round-trip fidelity; Bengali shaping and print visual verification; and physical Android usability, including the bottom-toolbar interaction.
- Continue Writer-only scope in PR #13. Preserve all existing documents, Delta/embed formats, images, layout, autosave, recovery, backups, citations, comments, revisions and exports. Keep the PR Draft and do not merge.


## Writer continuation checkpoint — 2026-12-05

- Continued from the existing PR #13 branch; no duplicate branch, PR, or baseline implementation was created.
- Added a Home-ribbon paragraph indentation control (levels 0–8) with Bangla/English labels and a widget test that selects a level and verifies the saved document Delta contains the indentation attribute.
- DOCX export now maps Quill paragraph indentation to a left paragraph margin; added a DOCX XML regression test for the generated indentation property.
- Exact head at this checkpoint: `93a4f3a57cc7fe195281e1cd1b5cf07796750f8c`.
- GitHub Actions run #1543 on this exact head: Analyze Project **passed**, Run Tests **passed**, Android signing-key decode and pre-build verification **passed**, NDK install **passed**; Android APK build and downstream signature/package/artifact/keyboard checks were still running at the last check. Do not mark this head CI-complete until the full run is successful.
- Existing successful baseline remains head `83b3f4d26145c9b8daea17d4d538c81c8983287b` (run #1534); the newer changes are ahead of it and are not yet covered by a completed full build.
- Confirmed from source inspection: Shapes, image crop/resize/rotate/flip, explicit page breaks, measured page projections, revision snapshots, table/image/shape embeds and DOCX/ODT import/export services exist. However, the Quill editor still edits one canonical continuous document; the page projection is not yet a separate native page-by-page editing surface. True image text wrapping/anchoring and full Office interoperability remain open acceptance gates. Shape alignment is supported, but this must not be described as text-wrap-around-shape/image.
- Keep PR #13 Draft and do not merge. Continue with end-to-end feature work and verification; do not treat CI pass alone as Writer feature completion.


## Writer DOCX/ODT paragraph-indent continuation — 2026-12-05 (verification pending)

- DOCX paragraph-indent import regression test now matches real newline-terminated Quill Delta operations; the earlier CI failure was a test-fixture matcher error, not a production parser exception.
- ODT paragraph-style import now reads `content.xml` automatic styles even when the optional `styles.xml` part is absent.
- ODT export now declares the `style` and `fo` namespaces on `content.xml`, where paragraph automatic styles are emitted. Without these declarations, the exported XML used unbound prefixes.
- ODT list paragraphs no longer receive a second paragraph-indent style on top of their list-level formatting.
- Regression coverage now checks DOCX indentation levels and clamping, ODT automatic styles without `styles.xml`, ODT export namespace declarations, and a full ODT indentation export/import round trip.
- Commits in this continuation: `1ebdb3153446fe2c04cae2bfdcb129c60d68edd0`, `3e8bbeef7a27ae3982dfa76f991568798f57ea31`, `24a7fffdbda804759128491f444236d4ca160ed5`, `b8185e409859e8a4c102fb1d7bc4be2d0778b4ed`, `36fce4c77af1494a456cc8934c166edc125c1e60`, `436442a7131b9ae3063c268b9b3ff279b9f3b490`, `9f80608798a2e5cf68ae740a2d69f2b978de0cc3`, `d143a8d8bd4809c6113b5d4835a3e648d75a2541`, `d968d75b4b77d3ca6f99f6e5d1b47ee3f1c08b60`, `6a816899aefa01b73650548b2b35a34eedfd5f96`, and `be352fadb995f3632b75695f3d6dbf56cd17d99a`.
- PR #13 remains open and Draft; exact-head workflow runs #1568 and #1569 are still in progress at this checkpoint. No test/build success is claimed for this head until the complete workflow finishes.
- Broader Writer acceptance gates remain open as documented above: independent editable page flow, native page-bottom footnotes/endnotes, full ribbon command audit, image wrap/anchoring/layering, complete table/shape parity, track changes, DOCX/ODT parity, Bengali print shaping, and Android physical-device usability.

## Writer continuation checkpoint — 2026-12-05 (keyboard CI and ODT page fields)

- PR #13 remains open, Draft, unmerged; Writer remains the only active module scope.
- Fixed the Android keyboard integration wrapper's teardown-result detection. Build #1584 showed the named keyboard assertion under the runner's Passing tests section, but Flutter then waited for test-runner teardown until exit code 124 and reported 0 completed tests. The wrapper now recognizes this exact passed-assertion/zero-reported-tests teardown signature instead of incorrectly failing it.
- Added ODT export support for live {page} and {pages} fields in both header and footer, using ODF text:page-number and text:page-count elements instead of exporting the placeholders as literal text.
- Added ODT regression coverage for escaped header text, live page-number/page-count markup, and import/export round-trip back to Writer's {page} / {pages} tokens.
- Commits: de5d93fb0ca2a855dfc6ddfc6e0f8f72169b48fa (keyboard teardown detection), 91ee63e22421877abc7876f1b3d0becd409f7eff, 099382403ee55547e9aaa4fc3d82ceba09deae39, 802e303429757345992bbdecc2e72ef70315a8ca, b6b0458ed8351bd5b9e056a579a7472ae527b29a, and ece59ef03b5d8230d8d8db01f52b9443f31b4db6.
- Latest source head at this checkpoint: ece59ef03b5d8230d8d8db01f52b9443f31b4db6.
- Latest exact-head CI run #1595 (push) and PR run #1596 were starting/running at the time this checkpoint was written. No pass is claimed for the new ODT page-field regression until the complete exact-head Analyze, Flutter tests, signed APK checks, artifact upload and keyboard integration result finish.
- The 401-test suite and Analyze had passed on Build #1584 before the keyboard teardown timeout, but that does not validate the newer ODT page-field changes.
- Remaining Writer acceptance gates are unchanged: true independent editable page flow; complete ribbon command audit; native footnote/endnote layout; true image wrap/anchoring/layering; full DOCX/ODT parity; Bengali shaping/print fidelity; and physical Android acceptance. Keep PR Draft and do not merge.


## Writer DOCX live page-field import — 2026-12-05 (test correction pending CI)

- Added DOCX header/footer import recognition for both simple `w:fldSimple` PAGE/NUMPAGES fields and complex Word fields split across `w:fldChar` begin/separate/end runs and `w:instrText`.
- Added a regression fixture covering a simple PAGE field and a complex NUMPAGES field, including Bangla footer text.
- First exact-head workflow #1608 / run `47501581910` on `7ef5ef576d41e6f51f729a14a9a56425a41b9974`: Analyze passed; 402 tests passed and one new DOCX header/footer test failed because pretty-printed XML indentation whitespace was retained around paragraph text. APK and keyboard stages were correctly skipped after the test failure.
- Corrected DOCX header/footer paragraph extraction to trim XML formatting whitespace before joining visible paragraphs. This is a parsing-output normalization fix; it does not change the imported page-field tokens.
- Correction commit: `10cdeb020f7d55dda161448356c93c58e5553411`.
- Exact-head push workflow #1610 / run `47501939949` is running. Analyze, full tests, signed APK, signature/package checks, artifact upload and Android keyboard integration remain unverified until this run completes.
- PR #13 remains Draft and unmerged. No CI pass is claimed for the new DOCX import behavior until run #1610 succeeds.


## DOCX page-field XML text-node correction — 2026-12-05

- The first whitespace-trim correction was insufficient: CI run #1610 still showed a newline and indentation between the visible header text and the PAGE field because Word's pretty-printed XML contains whitespace-only text nodes between runs.
- Corrected the DOCX header/footer visitor to read visible content only from Word `w:t` / `w:delText` elements and ignore XML formatting text between elements. This preserves meaningful spaces inside actual Word text runs while excluding serializer indentation.
- Commit: `07353540d90f1d9676050d1e6154de516171b17c`.
- Push workflow #1613 / run `47502199266` is running. The preceding PR run #1612 was still in progress on the prior commit when this correction was pushed; its result does not validate this correction.
- Exact-head Analyze, full tests, signed APK, package/signature checks, artifact upload and Android keyboard integration remain pending for commit `07353540d90f1d9676050d1e6154de516171b17c`.


## Writer ODT shape outline-width round-trip — 2026-12-05 (CI pending)

- The latest successful push workflow #1613 / run `47502199266` passed Analyze, the complete Flutter test suite, signed Android APK build, APK signature/install-metadata verification, package-content verification, and artifact upload. Android keyboard integration was **skipped**, so it is not counted as passed.
- The ODT shape round-trip audit found that fill/stroke colors and geometry were restored, but the exported SVG stroke width was not read back into the Writer shape model.
- ODT style import now captures `svg:stroke-width`, converts cm/mm/in/pt/px values back to bounded Writer pixels, and restores the original outline width.
- Extended the existing five-shape ODT round-trip regression to assert that a 3 px outline remains 3 px after export/import.
- Source/test commits: `f850689911e8402c6e3293155b9e8bc642c2c401`, `3bb46c07ced0f34fee5afacef7c069ab0790e62e`, and parser correction `0beb7f77c1e7f3d98cb8164422534b98287c406f`.
- The new exact-head CI run must pass before this shape-width change is considered verified. PR #13 remains Draft and unmerged.


### ODT shape-width CI correction — 2026-12-05

- CI run #1620 / run ID `47513653325` caught a malformed source-file update during Analyze before tests could run. No APK was produced from that run.
- Restored the complete pre-change `writer_document_format_service.dart` from the known-good PR head, then reapplied the outline-width import change against the intact source. Confirmed one service class, the original closing class brace, and exactly two expected `_writerStrokeWidth` references (style read + shape restore).
- The 3 px ODT shape round-trip assertion remains in the test file. The corrected source commit is `5d870c78e08307b6b5e14fa71975f442baeeb50e`; a fresh exact-head CI run is required.


## Writer A–Z source audit — 2026-12-05 (open acceptance gaps; not complete)

Audited every Dart source file directly under `lib/lib/modules/writer/` (17 files), all 17 Writer-specific test files, the ribbon handlers, the editor/embed builders, import/export paths, persistence, and the current PR/CI state. Existing tests cover layout projection, backup/recovery, Delta validation, DOCX/ODT import/export, PDF output, image pixel editing, table merges, shapes, zoom, bilingual controls, comments/revisions, notes and basic editor interaction. The latest exact-source workflow `47513903942` completed successfully through Analyze, the full Flutter test suite, signed APK build, signature/package verification and artifact upload; Android keyboard integration was skipped and is not a pass.

### Confirmed incomplete product behavior requiring implementation (not UI-only placeholders)

1. **True page-by-page editing:** `writer_screen.dart` still renders one continuous `QuillEditor.basic`. Automatic page layout is measured for page projection/metrics, but the screen explicitly documents that the projection does not replace the continuous editing surface. `writer_page_projection.dart` has isolated projection tests; it is not wired as independent page editing. Print Preview's edit mode also edits the same continuous document.
2. **Image wrap and anchoring:** image embeds remain path-string embeds. The editor builder displays them as block images and now supports persisted left/center/right paragraph alignment; there is still no persisted inline/floating anchor, text-wrap mode (square/tight/through/top-bottom/behind/in-front), independent position, or in-document width/height metadata. Crop/resize/rotation/flip and brightness/contrast enhancement create a new image file, but are not the same as persisted in-document width/height, Word-style layout sizing, floating anchors or text wrapping. DOCX/ODT/PDF image layout round-trip must be extended together if this is implemented.
3. **Paragraph layout:** indentation and line spacing controls are present. Home ribbon controls for before/after paragraph spacing (0/6/12/18/24/36 pt) have now been added and are mapped to existing pagination/PDF/DOCX/ODT attributes; their new regression test is authored but not run, so format round-trip acceptance remains pending. Tab stops, keep-with-next/keep-lines, widow/orphan control, and paragraph borders/shading remain unimplemented end-to-end.
4. **Sections and columns:** page size/orientation/margins and explicit page breaks exist; section breaks (next/continuous/even/odd), multi-column sections, column breaks, section-specific headers/footers/page numbering and section-specific page layouts are not implemented end-to-end.
5. **References:** Table of Contents and Bibliography remain ordinary static text, not structured live fields. Re-running the TOC command detects and replaces all existing generated Bangla/English TOC blocks and recalculates page labels; re-running Bibliography regenerates the source-sorted list, replaces prior generated Bangla/English blocks, and localizes its title. Neither list auto-updates when headings/citation sources change. Caption numbering remains plain text. Footnote/endnote insertion creates superscript text references and note text in the document body, not native page-bottom footnote/end-of-document note regions with renumbering and DOCX/ODT/PDF parity. Citation insertion remains plain author/year text with a metadata source list rather than a fully editable citation field.
6. **Review:** comments retain selected text and offsets with a fallback search and now support persistent Open/Resolved state with reopen. They are still not durable range-anchored annotations across arbitrary edits and do not provide threaded replies or participants. Revision snapshots exist, but not Word-style tracked insertions/deletions with accept/reject per change.
7. **Proofing and navigation:** a Heading 1–6 navigation pane and wired bookmark manager now provide basic outline/bookmark jumps. No Writer spell-check workflow, grammar/proofing panel, or dynamic cross-reference navigation is present.
8. **Tables and shapes:** table merge/split, text wrapping, row/column actions and editable basic vector shapes exist. Acceptance still needs end-to-end DOCX/ODT/PDF regression for all merge/shape styles and real-device overflow/selection checks; current shape set is rectangle, rounded rectangle, ellipse, line and arrow, not a general freeform drawing/connector system.
9. **Image/print/physical acceptance:** print preview allows document editing but is a PDF preview plus the same Quill editor, not a page-accurate Word print-layout editor. Bangla ligature/kar/fola fidelity, large-document pagination, keyboard focus, bottom ribbon/toolbar reachability, and physical Android interaction require device acceptance, not just CI.
10. **Interoperability and preservation:** DOCX/ODT round-trip has broad coverage, but new layout features above must preserve legacy Delta operations, existing custom table/shape/page-break embeds, image alt text and image files, document metadata, backups/recovery, citations/comments/revisions, and old document versions.

### Next completion order

- Keep PR #13 Draft and unmerged.
- Implement the document model/Delta compatibility layer before adding UI for image layout, section/column layout, dynamic reference fields, native notes, and review anchors.
- For each feature, update editor behavior + persistence/recovery + DOCX + ODT + PDF + regression tests in the same completion pass; do not add controls that merely change a label or metadata without changing rendered output.
- Complete the page-editor architecture and image wrap/anchor foundation before declaring Writer A–Z complete.
- Re-run Analyze, every Writer test and the full Flutter suite, signed Android build/package checks, and keyboard integration; keyboard integration remains an outstanding gate until its job reports success.


### Print Preview editing parity — 2026-12-05 (CI pending)

- Fixed a real editor parity gap found during the A–Z audit: Print Preview's Edit mode previously enabled table editing but silently omitted image edit, image alt-text edit, and shape edit callbacks.
- Preview edit mode now receives the same image crop/resize editor, alt-text editor, and shape editor as the main Writer canvas.
- Preview now shares the live image-alt-text metadata map with the parent document. This prevents preview edits from being written only to a temporary map that the document save queue never persists.
- Added a regression widget test that inserts a shape, opens Print Preview, enters Edit mode, and verifies the shape edit action remains available.
- Source commit: `0c68dfd3e9ef013650ba21a7aa9a4d2df893ed8a`; regression test commit: `62793f41eb3be31d5948033605a0c0415cfecc5f`.
- Push CI `47515037538` and PR CI `47515042844` were queued after the changes. The PR workflow is the one that runs the Android emulator keyboard integration step; the push workflow intentionally skips that PR-only step.


## Writer paragraph measurement resource cleanup and CI verification — 2026-12-05

- Audited the automatic page-layout paragraph measurement path and confirmed each constructed `TextPainter` is now disposed after line metrics and source fragments are calculated; the empty-line early-return path also disposes it. This prevents paragraph-by-paragraph native/Flutter text-layout resource retention during long-document pagination measurement.
- Commit: `bd73897267af9a0e16c611e5fc7e36a716585cbc`.
- Exact-head push workflow #1646 / run `47530537192` completed successfully: Flutter Analyze, full automated test suite, signed Android APK build, APK signature/install-metadata verification, package-content verification and artifact upload all passed.
- Artifact `OFFYNEXBD-Android-APK` was uploaded (53,442,304 bytes; SHA-256 `acab3524dabb654b37823daeb754fa818899a0577541854e98c71157f706348c`; expires 2026-12-19). This confirms the CI package exists; it does not establish manual installation or device acceptance.
- Android keyboard integration was skipped in push workflow #1646. The matching PR workflow #1645 had completed build, signing, package checks and artifact upload and was running the Android keyboard integration step at the time of this update; its final result must be checked separately.
- Writer remains **not complete**. The previously documented open acceptance gaps remain, including independent page-by-page editing, image wrap/anchoring, paragraph spacing/advanced layout, section/column behavior, dynamic references/native notes, durable review workflows, spellcheck/navigation, device verification and DOCX/ODT/PDF interoperability acceptance. PR #13 remains Draft and unmerged.


## Writer continuation — 2026-12-05
- Audited all 15 Writer Dart source files for `TextPainter` lifecycle handling.
- Fixed `writer_content_metrics.dart`: both paragraph and table-cell measurement now dispose `TextPainter` in `finally`, including exceptional layout paths. Commit: `593622323f02b52df0ab3428b053e159f1ca17ce`.
- Fixed `writer_table.dart`: wrapped-cell row-height measurement now disposes `TextPainter` in `finally`. Commit: `94e2e735a7dd927a514b847ac98242e06b4e225c`.
- Confirmed `writer_automatic_page_layout.dart` already uses `finally` disposal.
- CI for latest commit `94e2e735a7dd927a514b847ac98242e06b4e225c`: push workflow run #1652 (ID `47534266969`) was pending at the time of this note; do not mark this commit CI-verified until it completes.
- Main Writer blocker remains: measured pagination is still only a visual projection over one continuous Quill editor; independent editable page flow and cross-page selection/IME/undo behavior are not implemented or device-verified. Writer is not complete.


## Writer unreadable-Delta preservation guard — 2026-12-07 (source change; verification pending)

- Audited the Writer editor's saved-Delta loading path and found that a failed `Document.fromJson` parse silently substituted an empty Quill document. A later manual save or autosave could therefore overwrite the user's original content with an empty document.
- Updated the editor to enter a recovery-only view when a saved Delta cannot be parsed. Editing, clear, select-all, manual save and autosave are blocked for that document; the original Writer library record is left unchanged. The user is directed back to the Writer library to export a backup.
- Commits: `8c3274618ea1ca1f5105842ffca0e5b2069d225f` (recovery guard), `8a86de0e826082a46d131807eaf4572d885e7f73` (lock title/focus controls), and `fd2a2556502de37f196de19ee8f60eae3aa93f35` (skip the normal final-save-on-dispose path in recovery mode).
- Added a widget regression test that opens an invalid Delta for an existing document, disposes the recovery-only editor, and asserts the original library JSON remains byte-for-byte unchanged. Test source commit: `e3353f54a2eb2d9f5a5ed546ae6a8e530ea9b02f`.
- This is a source/test-authoring correction only. The new regression test has not been run. Analyze, automated test execution, CI, signing, release build, APK signature and package checks are intentionally outside this work tranche and are not claimed as verified.
- The main Writer completion blockers remain: true page-by-page editing, image wrap/anchoring, advanced paragraph/section/column layout, dynamic references/native notes, durable review workflows, spellcheck/navigation, and physical-device plus DOCX/ODT/PDF interoperability acceptance.


## Writer paragraph before/after spacing controls — 2026-12-07 (source and regression test authored; execution pending)

- Added Home ribbon controls for paragraph spacing before and after, with 0/6/12/18/24/36 pt choices and Bangla/English labels.
- The controls write the existing `spaceBefore` / `spaceAfter` Delta attributes already consumed by the automatic page measurement, PDF exporter, DOCX exporter and ODT format service; no new document schema or migration was introduced.
- Source commits: `58021f72c40adf7604f0be0e2337e26cc37a686e` (initial controls), `6512780530bd60305b38964fb9c7143a69efac60` (write spacing through registered Quill style metadata), and `c6b0aa745e42d7f058931233ff0660a12afe5e06` (apply spacing to paragraph terminators while preserving existing style) and `b44644865c6a323ea9bb31ffc0ef31eaf23ea64d` (normalize selected offsets to integers); regression-test source commit: `86ac5792972366de04132fbb10d38c3615adb516`.
- Widget regression test commit: `86ac5792972366de04132fbb10d38c3615adb516`; Quill registered-style/line-terminator application test commits: `2341b836c6e1a09f5748acb57f7429b8dfb657b4` and `900da184678545516932f70d1ad1187ec167a649` (correct Delta newline fixture). Both are authored but not run. Analyze, test execution, CI, signing and APK verification remain outside this tranche.


## Writer Bangla figure-caption localization — 2026-12-07 (source and regression test authored; execution pending)

- Figure captions now use `চিত্র ১:`, `চিত্র ২:` etc. in Bangla mode and retain `Figure 1:` etc. in English mode. Existing Bangla and English captions are both counted, so numbering continues across language changes.
- Source commits: `42b0fe512cba9b20444918af432557563eade573` (localize labels/digits) and `d83c9001e1502d49394ce8ad4273917565de49c6` (count both ASCII and Bangla-numbered captions); regression-test source commit: `d63606a657c261a6684c51f38ee11a48e47c9d09`.
- The bilingual regression test is authored but not run. No Analyze/test/CI/build/signature/package verification is claimed.


## Writer Bangla footnote/endnote localization — 2026-12-07 (source and regression test authored; execution pending)

- Footnote and endnote body labels now follow the selected language (`পাদটীকা` / `শেষটীকা` or `Footnote` / `Endnote`). Bangla mode uses Bangla digits for note numbering and superscript markers; existing English and Bangla note labels are both recognized when continuing numbering.
- Source commit: `7a401bf88402f47d67c281c13d1a8fe4fad30b23`; regression-test source commit: `042cc7228c6388baa29aea1bed36b4ab6fbaee57`.
- Regression test is authored but not run. These remain text-based notes rather than native page-bottom footnote/end-of-document note regions; native note layout and DOCX/ODT/PDF parity remain open.


## Writer review-comment resolution workflow — 2026-12-07 (source and regression test authored; execution pending)

- Added persistent Open/Resolved state to document review comments. Reviewers can mark a comment resolved or reopen it without deleting it; status is shown in the comments list and saved with the existing Writer metadata.
- Existing comments without a `resolved` field remain Open by default, preserving compatibility with older documents.
- Source commits: `4dc23d6561b2083430b44631b3499b551f5fea8b` (Open/Resolved state) and `f388ed20ccb4c2a2ad909cd5eadedcb4f2237d53` (bounded comments dialog height); widget regression-test commit: `d90f62c0bfb58d293c861260962f18befb406994`.
- The regression test is authored but not run. Analyze/test/CI/release/signing/APK checks remain explicitly excluded from this work tranche.


## Writer table-of-contents refresh — 2026-12-07 (source and regression test authored; execution pending)

- Re-running References → Table of Contents now detects and replaces all existing generated Bangla/English TOC blocks rather than inserting further duplicates. Existing heading offsets are adjusted in reverse document order before recalculating page numbers. The regression fixture now includes duplicate Bangla and English TOCs and checks that one current-language TOC remains. Source commits: `c9544dd9bde842d5a1f72bbe10cf4c8c201eca54`, `5a7bfb29963ede951e6ab5e26f587d965c40a790`, `8758e1d6b5e055997b90f29fe2f0f0c30f9a138c`, and `0acefa30c616978641e8dc4849f004a26c82a1a4`; regression-test commits: `8a3f37e1ce1927a92a9d1bf4a384ecebe4c1a34d`, `1056bfd7b582f00807fa63daf73d03a511f43c39`, `cef86dc336151438fc4b0405d1e65829639a2655`, and `1596bcdfda507340528a1fbb35de251eaf91371a`. The accidental duplicated/corrupt tail appended to the large Writer screen source during earlier edits was removed at the verified end of `WriterImageEmbedBuilder`; the resulting source now contains one declaration of each top-level Writer screen/dialog/painter/embed class. Repair commits: `87b32cf92ae43ad3c3fd1b322d4125dd16ba3d40` and `6f182d661ad26e961478cfe76e000ffa8df936f6`; the current screen file was re-fetched and confirmed to contain exactly one declaration of each Writer screen/dialog/painter/embed class.
- Refresh recognizes both Bangla and English generated TOC titles, so changing the UI language does not create a second copy of the contents list.
- Source commits: `c9544dd9bde842d5a1f72bbe10cf4c8c201eca54` (initial refresh implementation), `5a7bfb29963ede951e6ab5e26f587d965c40a790` (repair block boundaries/pattern matching), and `8758e1d6b5e055997b90f29fe2f0f0c30f9a138c` (cross-language refresh detection).
- Regression test source commits: `8a3f37e1ce1927a92a9d1bf4a384ecebe4c1a34d` (test case) and `1056bfd7b582f00807fa63daf73d03a511f43c39` (correct Quill Delta newline fixture) and `cef86dc336151438fc4b0405d1e65829639a2655` (verify Bangla-to-English TOC refresh). Test is authored but not run; Analyze/test/CI/build/signature/package checks remain excluded.


## Writer image brightness/contrast editing — 2026-12-07 (source and regression test authored; execution pending)

- Extended the existing non-destructive image editor with brightness (-50% to +50%) and contrast (50% to 150%) controls. The preview updates live and the exported edited PNG applies the same color matrix during rendering; original source image files remain untouched.
- Existing crop, resize, rotate and horizontal/vertical flip behavior is retained.
- Source commit: `dc64fdaea5335106483fcdbaf1d556d0983dd96a`; widget regression-test commit: `ba8186469f17d48f08c2c1626207083b5e10f2bd`; pixel-level source-preservation and range-validation test commit: `d5fce68530de9b5a9e84d6b94acca1108ee5b2d9`.
- The new regression test is authored but not run. Analyze/test/CI/release/signing/APK checks remain excluded from this tranche.


## Writer navigation pane and bookmark access — 2026-12-07 (source and regression test authored; execution pending)

- Added a View → Navigation Pane command that lists Heading 1–6 entries with indentation and jumps the editor caret to the selected heading. If a document has no formatted heading attributes, it falls back to Markdown-style `#` headings.
- Wired the existing bookmark workflow end-to-end in the View ribbon: add/update a named bookmark at the current selection, open the bookmark list, navigate to a bookmark, or delete one. Bookmark anchors continue to use nearby text recovery after edits.
- Source commits: `0cc79dba32f32d7b35e0be5eae95b623faa5f8a6`, `022ce11d303f5877fc445d2d8b712c3672184d69` (safe integer selection offset), `1b5fc378c88427211e5888598b27556e4b6eef2f` (wire Add Bookmark), and `5622b7caae912fa108943bfce4303012a8a06ea1` (Markdown heading fallback). Widget regression-test commits: `7f3a07eb748a5650b69d9033cd17fb66ac27bbd8` and `82fc5e36a4f3f25f19206eddf866e42e135e7585` (bookmark create/navigate flow) and `c07c3779593c3ab6accdedfc3270bd7941f7d152` (Markdown heading fallback) and `6019ef44250ab9bfc53c1e6261f49c371184880d` (correct navigation/bibliography newline fixtures).
- Test source is authored but not run. This is heading/bookmark navigation only; it does not provide spelling/grammar proofing or cross-reference field updates.


## Writer bibliography refresh and Bangla localization — 2026-12-07 (source and regression test authored; execution pending)

- References → Bibliography now regenerates the bibliography from the saved citation-source list, replacing prior generated English/Bangla bibliography blocks rather than duplicating them. The heading is localized to `তথ্যসূত্র` in Bangla mode and `References` in English mode; source sorting remains author/year/title.
- Source commits: `948d61331be1607dfe15481a0175725c5340a5d8` (refresh/localize) and `1b9eaabb792e428984f11fd3793d0c70ec01e8f7` (retain the prior bibliography's document position); widget regression-test commits: `61c87e516d800f725690944d56213306ad650584` and `be8e5b4e7956b4f276e2a9a4ec1b4efe8c317d8c` (verify stale bibliography entries are replaced).
- This remains a generated static bibliography rather than live citation fields with automatic in-text renumbering. Test is authored but not run.


## Writer image block alignment — 2026-12-07 (source and regression test authored; execution pending)

- Added image-block alignment choices (left, center, right) to the image embed action controls. The command formats the image's paragraph terminator in the canonical Quill Delta, so alignment persists through document save/reload and is available in both the main editor and Print Preview edit mode.
- This is paragraph alignment for block images only; it does not implement floating anchors, inline positioning, width/height layout metadata or text wrapping.
- Source commits: `ecb9e0cf6f88cdaa78e804a7ae156d40c6154b0d` (alignment UI and callbacks) and `6f182d661ad26e961478cfe76e000ffa8df936f6` (remove a second malformed duplicate tail exposed during the large-file update); widget regression-test commit: `41963ae7c1a9144617af15bd77b7716a7935e267`. Test is authored but not run.


## Writer import fidelity and measured-page source coverage — 2026-12-07

- Hardened measured-page projection so fragments must form an exact, contiguous partition of each page's canonical UTF-16 source range. Text fragment length must equal its source substring length; gaps, overlaps, page escape and incomplete page coverage are rejected before a page projection can be used.
- Added a per-page source-coverage regression for mixed Bangla text, image embeds and multi-page wrapping.
- DOCX import now resolves paragraph and character style inheritance from `word/styles.xml`, including the default paragraph style and document-level `docDefaults/rPrDefault`. Explicit direct `off` values for bold/italic/underline/strike and baseline vertical alignment override inherited formatting instead of leaving stale parent styling.
- DOCX section properties with non-continuous section type are retained as explicit page-break embeds; DOCX superscript/subscript run attributes are imported.
- ODT import resolves named style inheritance across package-level `styles.xml` and `content.xml` automatic styles, applies default text/paragraph styles, and honors explicit normal/off overrides. ODT superscript/subscript positions are preserved through import/export.
- Added source-level regressions for page coverage, DOCX document defaults and explicit style overrides, inherited paragraph/character styles, section boundaries, script formatting, and ODT style inheritance/defaults/script round-trip.
- Changes are on Draft PR #15, branch `writer/completion-hardening-20261207`, based on the current Writer completion branch. Regression tests are authored only; they have not been run.
- Still open: independent page-by-page editing (the current editor remains one continuous Quill surface), floating image anchors/text wrapping and persisted image dimensions, section-specific page layouts/columns, native footnote/endnote regions, live TOC/citation fields, durable tracked changes and range-anchored comments, Bangla spellcheck/font manager, rich table-cell formatting, full DOCX/ODT/PDF visual fidelity, and physical-device/printer/interoperability acceptance.
- Per current instruction, Analyze, Tests, signing-key verification, CI, Android release build, APK signature verification and APK package verification remain intentionally unrun. No completion or verification claim is made.


## Writer DOCX/ODT style override and Bengali font preservation — 2026-12-07

- DOCX paragraph imports now preserve explicit reset values for zero before/after spacing, left alignment and zero indentation instead of accidentally retaining inherited style values.
- ODT paragraph style inheritance now honors explicit zero spacing and indentation. Character-style inheritance now honors explicit normal/off values for bold, italic, underline and strike, including numeric semibold weights and oblique font styles.
- DOCX document defaults (`docDefaults/rPrDefault`) are applied before paragraph/character styles and direct run formatting. Explicit direct off values correctly override inherited bold/italic/underline/strike.
- DOCX/ODT font import now preserves named Bengali typefaces such as Noto Sans Bengali and Noto Serif Bengali instead of collapsing them to generic sans/serif categories. ODT font-face declarations are resolved through `style:font-name`.
- Added regressions for DOCX and ODT explicit zero/reset overrides, document-default run formatting, and named Bengali font preservation. Tests remain authored but unexecuted.
- A malformed duplicate tail that had been appended after the Writer format service class was removed; the source was re-fetched and duplicate top-level service helper declarations were checked by source inspection. No Analyze or test execution was performed.
- The current source work remains on Draft PR #15. True independent page-by-page editing and all remaining Writer acceptance gaps remain open.


## Writer Unicode font export preservation — 2026-12-07

- DOCX export no longer strips non-ASCII characters from named font families before building CSS/Word run properties. A bounded Unicode-safe family validator now rejects control/CSS-injection characters while preserving Bengali typeface names in `w:rFonts`.
- ODT export likewise retains Unicode font-family names in `fo:font-family` attributes instead of filtering them to ASCII.
- Added DOCX and ODT export regression cases for a Bengali-script font family name. Tests remain authored and have not been executed.


## Writer DOCX document-default paragraph fidelity — 2026-12-07

- DOCX `docDefaults/pPrDefault` paragraph properties are now resolved and applied beneath named/default paragraph styles and direct paragraph overrides. Supported defaults include spacing, line-height, alignment, indentation and numbering attributes.
- Added a DOCX import regression for document-default paragraph spacing and alignment when the paragraph has no explicit paragraph style.
- ODT font-face references without a matching declaration retain the declared face name rather than silently dropping the font attribute.
- Regression source remains unexecuted per the current instruction.


## Writer PDF/print named Bengali font selection — 2026-12-07

- PDF/print font selection now recognizes imported `Noto Serif Bengali` and `Noto Sans Bengali` names and maps them to the corresponding bundled Bengali OpenType fonts when no user-imported exact font is registered.
- Generic `serif` and `sans-serif` choices now apply consistently to Latin-only and Bengali runs; registered user fonts still take precedence by exact family name.
- Added PDF export/extraction coverage for both named Noto Bengali families. The test source has not been run.


## Writer page-local selection reverse mapping — 2026-12-07

- Added the reverse mapping from a page-local UTF-16 selection offset to the canonical Quill document offset, plus a page-aware location lookup that preserves the requested page at shared boundaries and on empty explicit-break pages.
- Added a regression for multi-page selection mapping and out-of-range page indexes. This supports the future independent page-editor architecture; the current Quill editing surface remains continuous.


## Writer ODT paragraph page-break preservation — 2026-12-07

- ODT paragraph styles now preserve `fo:break-before="page"` and `fo:break-after="page"` as canonical Writer page-break embeds, including inherited named/automatic paragraph styles and list paragraphs. A leading break is suppressed at document start to avoid an accidental blank first page.
- Added an ODT import regression covering both break-before and break-after.


## Writer font-size point/pixel round-trip correction — 2026-12-07

- Normalized Writer font-size storage as CSS pixels (points × 4/3): DOCX `w:sz` and ODT `fo:font-size` imports now convert points back to pixels; DOCX HTML export emits the stored CSS pixel size; ODT export converts pixels back to points. PDF already converts stored pixels to points.
- Added DOCX and ODT import/export size-conversion regressions to prevent 25% size drift across round-trips.


## Writer complex-script Bengali font metrics — 2026-12-07

- DOCX import now reads `w:szCs` before `w:sz` for complex-script run sizing, and continues to prioritize `w:rFonts/@w:cs` for Bengali typefaces.
- ODT import now recognizes `fo:font-size-complex`, `style:font-name-complex`, and `fo:font-family-complex` before Latin-only font properties.
- Updated DOCX/ODT import fixtures to exercise the complex-script properties directly; tests remain unexecuted.


## Writer complex-script font-size export preservation — 2026-12-07

- ODT export now writes the normalized point size to both `fo:font-size` and `fo:font-size-complex`, retaining consistent Bengali complex-script sizing.
- Added an ODT export regression for the complex-script font-size attribute.


## Writer autosave completion-state race hardening — 2026-12-07

- Added a monotonic save-request revision so a completed older queued snapshot cannot mark the document as saved while a newer edit is waiting for its debounce timer or save queue. The same revision guard prevents stale failures from overwriting the latest save state.


## Writer ODT automatic list-style resolution — 2026-12-07

- ODT list-style detection now checks both package-level `styles.xml` and `content.xml` automatic styles, so ordered lists declared in the document's automatic-style section are not silently imported as bullets.
- Added an ODT import regression for an automatic ordered list style.


## Writer quoted ODT font-family normalization — 2026-12-07

- ODT import now normalizes quoted/comma-separated `fo:font-family` values before resolving the named family, preventing quote characters or fallback lists from defeating Bengali font matching.
- Added a quoted Noto Sans Bengali font-family import regression.


## Writer Android automatic multi-page document scanner — 2026-12-07

- Wired the already-declared Google ML Kit document-scanner dependency into the Writer File ribbon. Android scan mode requests JPEG pages and a consolidated PDF, full editing mode, gallery import and up to 100 pages.
- Each returned page image is validated and passed through the existing Bangla+English Tesseract OCR pipeline; partial page failures are retained as a partial scan rather than discarding all recognized pages. If page images are unavailable, the returned PDF is passed through the existing PDF/OCR conversion path.
- Scanner resource cleanup is guarded so a native cleanup error does not overwrite the import result. Scanner image/PDF paths accept both raw paths and file URIs.
- Added a widget regression for the ribbon entry and the unsupported-platform fallback. The test is authored only.
- Platform limitation: the installed `google_mlkit_document_scanner 0.4.1` dependency is Android-only. iOS/macOS/Windows scanner capture is not claimed complete; those platforms retain the existing Image-to-Text/PDF-to-Document import paths until a cross-platform scanner integration and its iOS permission setup are implemented.


## Writer scanned PDF preservation option — 2026-12-07

- The Android scanner flow now retains the native multi-page PDF result and offers an optional share action alongside the editable OCR Writer document. Sharing failure is isolated and does not cancel the editable import.


## Writer stale-layout source fingerprint protection — 2026-12-07

- Measured page layouts now carry a deterministic two-lane source-Delta fingerprint. Projection rejects a stale layout if the Delta changed in text, embeds, or formatting even when total UTF-16 length and operation boundaries remain identical.
- Added a regression for same-length/same-segmentation text changes that can alter glyph widths and page wrapping.


## Writer multi-image OCR fallback for non-Android platforms — 2026-12-07

- Expanded Image to Text from single-image selection to multi-select (up to 100 pages), processing images in selection order and combining recognized page text into one Writer document.
- Invalid/oversized images and per-page OCR failures are skipped without discarding successfully recognized pages; partial extraction is marked in the imported document format.
- This provides multi-page gallery-based OCR on iOS/desktop as a fallback while native auto-capture scanning remains Android-only.


## Writer DOCX complex-script font-size export — 2026-12-07

- DOCX export now post-processes each matching text run to write both `w:sz` and `w:szCs` from the canonical CSS-pixel font size, so Bengali complex-script glyphs do not fall back to a different inherited size.
- The same run-format repair path now preserves font-family and size attributes together when both are present.
- Added an export regression asserting both Word size properties.


## Writer stale formatting-layout regression — 2026-12-07

- Added a second stale-layout regression where the visible text and total document length are unchanged but only font size differs, ensuring the source fingerprint covers layout-affecting formatting as well as text and embeds.


## Writer ODT complex-script font-face export — 2026-12-07

- ODT export now emits package-level `office:font-face-decls` for each used font and references the generated face from both `style:font-name` and `style:font-name-complex`, while retaining the Unicode `fo:font-family` value.
- This closes the ODT round-trip gap for Bengali complex-script font-face names; the regression checks the declaration, complex-script reference and Unicode family.


## Writer ODT Unicode complex-script font round-trip regression — 2026-12-07

- Extended the ODT Unicode font export regression to re-import the generated package and assert that the Bengali-script font family and point size return to the original Writer Delta values.

## Writer image-edit memory and input bounds — 2026-12-07

- Added a pre-read 15 MB source-file limit to the non-destructive Writer image editor, preventing oversized image files from being fully loaded into memory before rejection.
- Added a decoded-source pixel ceiling of 40 megapixels before requesting a decoded frame, reducing decompression-bomb and excessive-memory risk.
- Capped edited output to 24 megapixels in addition to the existing maximum width/height and scale limits.
- Added regression tests for empty and over-15 MB source files. Tests are authored only and were not run, per the current instruction.
- This hardens image editing resource safety; it does not implement persisted image dimensions, floating anchors or text wrapping.

- Follow-up hardening: dispose the native image codec if frame decoding throws, and remove obsolete image alt-text metadata only after the last embed referencing the original image path has been replaced. Repeated embeds keep their shared alt text until none remain.

## Writer image insertion decompression and dimension safety — 2026-12-07

- Image insertion now rejects empty source files before decoding.
- PNG/JPEG and converted image formats all pass the same decoded-dimension guard before being persisted; compressed files up to the existing 15 MB limit cannot bypass the 40-megapixel source ceiling.
- Shared the dimension validator with the non-destructive image editor so insertion and editing use one consistent boundary rule.
- Added boundary regression coverage for exactly 40 megapixels and invalid/over-limit dimensions. Tests have not been run, per the requested exclusion of Analyze/Tests/build verification.

- Image editor output now enforces the same 15 MB portable-image ceiling before writing. It commits the completed PNG via a same-directory temporary file and rename; failed writes clean up partial output rather than leaving orphaned files.


## Writer export and recovery hardening — 2026-12-07

- PDF and DOCX export now independently validate decoded image dimensions against the 40-megapixel ceiling. This protects older/imported documents that may bypass the current Writer image-insertion guard; PDF validates PNG/JPEG too rather than trusting file signatures.
- Added regression source coverage for the exact 40-megapixel boundary and invalid/over-limit dimensions in both export services. Tests are authored only and were not run.
- Writer backup import now registers each extraction target for rollback cleanup before writing bytes, so a failed/partial disk write is also eligible for cleanup.
- Android scan OCR now counts pages that return an empty recognition result as skipped/partial pages, rather than silently omitting them from the partial-import count.
- Source commits: `5660df2cd315332e2253dd76c76f74c38a0b30b4`, `b01f2176b29c65847400bde7db0b615c0cad5d73`, `40a255c18341e3e55a8c613debb36dfabdc8aeea`, `768b82e93cc20fd3446ad319d706be9980cfa07f`, `fcfeee21cc4c05ea3d50519f6b2843c5bd810598`, and `a1b2164d6750408a56617e545e6311fb1ef7ac85`. Test-source commits: `58e06a312d2c27a4a8d909f464a0c4498c28cf40` and `2a5a4dd96a6b208728652d1f9309de21e7628dff`.
- Analyze, Tests, signing-key verification, CI, Android Release Build, APK Signature verification and APK Package verification remain intentionally unrun under the current instruction.


- Additional export-memory hardening: PDF, DOCX and ODT exporters now check the on-disk image length before reading image bytes into memory. This ensures legacy/imported image paths cannot bypass the 15 MB pre-read ceiling. Source commits: `f78cca31feef5c69ba36d8e1c2944e1999439cfc`, `1f930b4382e8b2b18ed14fc4d91cdf990062fd88`, and `72b2ed18760088bb6ade19ba06489f4326ea34ea`.


## Cross-module import, image and archive safety hardening — 2026-12-07

- Added a shared ZIP central-directory preflight guard. DOCX/ODT, Writer backups, portable workspace backups and XLSX imports now reject encrypted/multi-disk/ZIP64 archives, unsafe archive paths, invalid central-directory metadata, excessive entry counts and expanded-size bombs before the archive decoder is invoked.
- Added ZIP guard regression source coverage for valid Office-style archives, malformed input, path traversal, entry-count limits and expanded-size limits. Test source has not been run.
- DOCX/ODT image import now checks decoded dimensions (40 MP ceiling) even for PNG/JPEG signatures, preserves the legacy undecodable-image compatibility path, and writes extracted images atomically with partial-file cleanup.
- PDF-to-Writer conversion and OCR now enforce decoded image pixel limits before OCR or persistent image embedding; embedded Writer images are stored atomically. TIFF-to-Tesseract remains supported when the platform image codec cannot decode TIFF headers.
- Native and gallery scan paths now validate imported image dimensions before PDF rendering/OCR and verify scan PDF length stability after reading.
- Writer import, PDF import, font loading, DOCX/ODT import and image insertion now verify file sizes before reads and check that the file did not change during the read. Writer image insertion commits through a same-directory pending file and rename.
- Sheets CSV, Database CSV and workspace record/backup/font imports now preflight file lengths before reading; PDF open/share flows verify scan file sizes before loading bytes.
- Writer and portable backup exports now preflight each asset and total expanded limits before reading image/PDF assets; backup restore writes assets atomically and tracks partial targets before writing.
- Related source commits include: `ad2524757906395d47a83e98904a663446f09297`, `b20c1d0097af88d467a53865e2f5e0a20f6dcb7d`, `76296a09eaba7878d06cdca0589ef1d138856926`, `e5c57bc3a1ce1b444b76b8160b55dc3c022c84fc`, `053a79a1b522e464b3e6e59afaf5de719573b30f`, `29d8babcc97f4e66e732a3d880e99ffb0eb8338f`, `8c0bb1252abec225414c5138e8e452970949dbdd`, `ee19ca7a880b68e1475bed1e4bba0a06094b2bce`, `f8aa3c3b097540992f452d8bc00e6e2e6b676b0b`, `903fdcdb88e2c76c6e6e11041748d8a0067087c3`, `d05b0914e9bdce0ec3cd8b9b2542074b56ecf094`, `51006961805223237430ee68cea0d9faaae65ecb`, `82ecb0daf4a7af214a8b3eb17196209724d03d9c`, `59974a136e6a1c79df14ba5e3d21e773713202ff`, `7097f1e3fa216d01155179bb13a3710d95f85ee2`, `6c479a2e7e6a76bf0b5bda3431b36abd310d8696`, `1946fac0db175ef6b038699975413f6e83786a36`, `46819d3c92cd79bb903e0af6450e74d6f0f7c15c`, `e6d60626b9fc4c36b9da49e2159362dd1c25a1c7`, `164849d4823d763ff119b98422bdfcf4d52a2731`, `3cfd070a65af2a58fba722309cb4a0739b7fd108`, and `fcda6fda0b60b266a1f0b36f5b22403f21ead1e9`.
- These are source and test-authoring changes only. Analyze, Tests, signing-key verification, CI, Android Release Build, APK Signature verification and APK Package verification remain intentionally unrun as instructed. Manual Android, PDF visual, printer and DOCX/ODT interoperability acceptance remain pending.


- ZIP preflight follow-up: encrypted and strong-encrypted entries are rejected, and the preflight utility is shared by all four import paths listed above. Added `lib/lib/modules/workspace/zip_archive_guard.dart` and `test/zip_archive_guard_test.dart`. ZIP guard/source integration commits: `51006961805223237430ee68cea0d9faaae65ecb`, `82ecb0daf4a7af214a8b3eb17196209724d03d9c`, `59974a136e6a1c79df14ba5e3d21e773713202ff`, `7097f1e3fa216d01155179bb13a3710d95f85ee2`, `6c479a2e7e6a76bf0b5bda3431b36abd310d8696`, `1946fac0db175ef6b038699975413f6e83786a36`, `75628e4cdd656e9c6f89cf7f26b20cfa33b963e0`, `586ede415b7adf7bd2f5d73da87bfda695b58129`, `9410a11f427ea401779c1a03ff2dd9ec4d154bb0`, `7b95da02fe338c47e717a1a4bfa36ef3b157f694`, and `1b08f8f1dc41cf9710d9a22ca605429e92472415`. Import-order cleanup commits: `0265bff7c25ad3798fc368af24c9089333c146e6`, `341536fa591998a9c33e28d160b201ed41f5acb4`, `a1fc4d498bc486821e02e84336e881cd426adb3a`, `881ed4e11cdf2ed824d1bfa76727ea209e83a492`, `586f7e5b524aea37a2d04942b005cec0f188db4e`, and `4abad0ab86a9f787df079bec3313f6652cfcbdf4`.


- Final read-stability follow-up: Writer image editing and PDF/DOCX export now compare the bytes actually read with the preflight file length. ZIP preflight also enforces a per-entry expanded-size ceiling; Writer and portable backup restoration check each archive entry's declared size before extracting its bytes. Regression source now covers the per-entry ceiling. Test execution remains intentionally pending.
- Follow-up commits: `95012d07820fb089106ff2fcb4ad67fa98d78906`, `73bf471e00fb2849e5e742f5934850b73beedeb6`, `df72a96db2c8d906181d30d7b4f13a9b25b6553c`, `2adc0b24ec8f893e9c14ea8feb25f958efe59bf0`, `2c9d91a0fd166ad74702cae9655efadcab95c988`, `c722a5ea03ef3d709fe751482c645b16f5e4b16d`, `b2910be063a9db62d6f8c8b106b381b83293c3de`, `81bb2ca4e6753c74c2b7946aac9d31dddae37def`, `da437414a9af9a317de2d27e1bdbbe5fafbcb464`, `c0e566627fa0cad8e0be7683be40303b47ac08ce`, and `7ec0267b90afb73af11038860f9caaeb19b83515`.


- ZIP encryption follow-up: the shared archive guard now rejects both traditional and strong-encryption flag bits. Writer image edit and PDF/DOCX export also verify source file length after reading, and archive extraction checks entry sizes before materializing bytes. Latest related commits: `7cd696d65c49b7884d2dd95494f6de07b9d45f9c`, `d599a2d1a947496d11e8e9f21932a7f97f0433c9`.


- Writer-backup archive audit: import now requires exactly one manifest, unique archive paths and only bounded `images/image_N.<supported-format>` assets before extracting any image. Added a regression for unexpected archive entries and verified the export method signature/source block after the edit. Source commits: `37366737e8e3be1d6e05e387ddc6dd465d910b82`, `444a31d3b33145e2d82c5889563671290292e4f0`, and `ddbd72f3deb8d68143af9a7fe1c6072a1f3351e8`; test commit: `f2a7501bd8d4d59c3f892800a3a80c121a81bacd`. Tests remain unexecuted.


- Compatibility/repair follow-up: DOCX/ODT image normalization now separates the 40 MP rejection path from legacy undecodable-image fallback, preserving backward compatibility for older malformed payloads without allowing valid oversized images through. Writer backup archive validation was repaired and source re-fetched to confirm one complete class/export/import implementation with no duplicated trailing source fragment. Commits: `75be06d3061c0c7c92b9e4f4940b91bdc49589dd`, `6c37f4f4e2aaae22ee2d4c7d0c3a4cb1c2ef5346`, and `ddbd72f3deb8d68143af9a7fe1c6072a1f3351e8`.


## Integrated Workspace and Sheets Data-Integrity Hardening — 2026-12-07

- Hardened Database typed-field validation: finite numbers only, strict real YYYY-MM-DD dates, bounded values, explicit rejection of unknown field types, and case-insensitive unique choice options with no empty/oversized entries.
- Hardened Forms definition parsing with a 100 KB UTF-8 source ceiling and the same 200-character label ceiling for legacy and typed questions; added regression coverage.
- Hardened Sheets workbook persistence by requiring whole-number worksheet dimensions and running the serialized workbook through the strict import decoder before returning it. Invalid cell bounds, chart/pivot metadata, references, or other non-round-trippable state can no longer be silently saved as a workbook that fails on reopen.
- Hardened Database CSV parsing to reject quote characters embedded in unquoted fields; added regression coverage.
- Added regression cases for non-finite numbers, impossible/non-canonical dates, duplicate/empty choice options, oversized Forms definitions, fractional worksheet dimensions, invalid workbook cells, and malformed CSV quoting.
- Tests were authored/updated but deliberately not run, as instructed. Analyze, Tests, Signing Key verification, CI, Android Release Build, APK Signature verification and APK Package verification remain excluded and were not run.
- These changes improve source-level validation and data integrity; they do not complete the unimplemented production AI backend, authenticated cloud synchronization, full Slides/PPTX parity, or end-to-end platform/print acceptance.

- Additional workbook integrity guard: reject case-normalized duplicate cell, style, and dropdown-validation keys (for example A1/a1) instead of silently overwriting one entry; regression tests added.
- Unified the Database row editor with the strict shared field validator, so interactive entry now rejects non-finite numbers, impossible/non-canonical dates, and overlong values consistently with CSV import.
- Bounded Forms response archives to 25 MB / 100,000 responses / 100 answers per response, with per-answer question/text limits and pre-save size checks; oversized or malformed legacy archives are preserved as recovery copies instead of being overwritten. Database row archives now receive equivalent 25 MB / 100,000-row / field-value bounds on read and write, while preserving the previous archive if a new save would exceed the limit.
- Database row count is now checked again at the final save boundary, preventing manual additions from creating an archive that the next load would reject.
- Forms and Database validators now reject unsupported field types even when an optional value is blank; regression coverage added.
- Database recovery-copy failures are now handled without masking the original data, and the 100,000-row ceiling is enforced before manual row creation and CSV import as well as at persistence.
- Portable backup import/export now validates actual image signatures and decoded pixel dimensions (including GIF signature handling) and validates scan PDF headers before packaging/restoring assets; malformed content cannot pass solely by using a permitted filename extension. The portable-backup fixture now uses a real 1×1 PNG and includes malformed-image regression coverage.
- Font import validation now rejects unsupported legacy Type 1 signatures and unsafe/control-character or overlong font-family metadata before registration or persistence.
- Sheets CSV parsing now aborts during tokenization when the worksheet exceeds 1,000 rows, 100 columns, or 1,000,000 characters in a single cell, instead of fully allocating an oversized grid before the screen-level dimension check; regression cases added.


## Writer Range Anchors and Local Library Integrity — 2026-12-07

- Added a shared UTF-16-safe Writer text-anchor service. Comment ranges and bookmarks now store bounded left/right text context, relocate repeated selected text using both contexts, and fall back safely when the original selection no longer exists. Legacy comments/bookmarks without context continue to use their existing offsets/anchorText fallback.
- Comment records now receive stable IDs and preserve selected text plus context metadata; bookmark records retain the legacy anchor fields while adding contextual anchors.
- Writer library loading now checks the 25 MB storage ceiling before JSON decoding and safely handles recovery-copy write failures without masking the original unreadable library.
- Writer document validation now bounds document IDs and titles, validates the aggregate serialized library size before persistence, and keeps existing Quill Delta/embed compatibility intact.
- Added regression coverage for repeated text relocation, edits before anchors, collapsed bookmark relocation, UTF-16 surrogate boundaries, deleted selection fallback, and Writer library size/metadata limits. Tests were not run.
- The editor still uses one continuous Quill editing surface over a measured multi-page visual projection; this batch does not falsely claim independent page-by-page editing, true floating image/text wrapping, native structured footnote/endnote fields, or full Word desktop parity. Analyze, Tests, signing-key verification, CI, Android Release Build, APK Signature verification and APK Package verification remain intentionally excluded and unrun.
- Writer comment anchors now store only a bounded selected-text excerpt (2,048 UTF-16 units by default) plus the full selected-range length and surrounding context; the complete range can still be restored without duplicating very large selections into metadata. Regression coverage added.
- Writer revision snapshots now capture and restore comments and citation-source metadata along with content, page layout, bookmarks, image alt text and headers/footers; legacy snapshots lacking those fields continue to preserve current metadata.
- Writer reference/note/review inputs now have bounded author/title/year, note, caption, comment and bookmark-name lengths; citation years accept Bengali digits and are normalized to validated 1–9999 values before source persistence.
- Writer's saved Header/Footer fields are now also rendered in the live multi-page editing canvas on every page, with `{page}` and `{pages}` placeholders resolved per page; the painter responds to text, page count, margins, scale, and text-direction changes. PDF/print output retains its existing header/footer path.
- Live page header/footer rendering now localizes `{page}` and `{pages}` values to Bengali numerals when the document language is Bangla, while retaining Latin numerals in English mode.
- Writer reference year validation accepts Bengali numerals and normalizes them before storage; author/title/note/caption/comment/bookmark inputs have explicit size ceilings.
- Writer inline images now use a display-resolution decode width capped at 4,096 pixels (while retaining original source files for editing/export), reducing repeated full-resolution image decoding during normal page editing.
- Extracted page-field expansion into a pure WriterPageFields utility and added regression coverage for English/Bengali page-number formatting and unknown-field preservation.
- Writer's 10,000-document library ceiling is now enforced before new-document creation and backup import; all document-title editing fields enforce the same 500-character limit as the storage codec.
- Writer text-anchor relocation now searches bidirectionally near the saved offset first, then uses bounded left- and right-context scans for ranges shifted a long distance; each comparison inspects only bounded context instead of repeatedly copying the entire preceding document. Additional regression coverage verifies right-context-only relocation.
- Collapsed bookmark relocation also now uses bounded local context slices and a candidate ceiling, avoiding repeated whole-document substring copies when similar context occurs many times.
- Persisted Writer comment/bookmark offsets and selected-range lengths are now finite-checked and clamped before navigation, so malformed numeric metadata cannot trigger invalid selection offsets.
- The Writer title limit is enforced consistently in the library rename dialog, editor title bars and persistence codec; imports/new-document creation are blocked before they can exceed the 10,000-record library ceiling.
- Page header/footer placeholder expansion is covered by a standalone testable helper for Bengali and English numeral rendering; the live painter uses explicit finite double geometry.
- Writer library creation, rename and delete actions now surface persistence failures instead of leaving uncaught asynchronous errors; in-memory document lists remain unchanged when the underlying save fails.
- Writer library serialization now encodes the complete validated record set once for JSON-safety and aggregate-size checks, avoiding repeated per-document serialization allocations; added a regression for unsupported non-JSON metadata.
- Writer autosave failures now surface one actionable error message per failure streak, while successful persistence clears the notification latch; print-triggered saves continue to use the print flow's own error handling to avoid duplicate alerts.
- Writer table editing now caps growth at 100 rows and 50 columns, matching the existing DOCX/ODT table import ceiling; cell entry is bounded at 100,000 user-perceived characters while retaining any larger legacy cell value without truncation. Row/column insertion controls all enforce the limits, with regression coverage for constants and legacy data preservation.
- Writer local library persistence now uses a dedicated single-pass JSON serialization API that validates record structure, JSON compatibility and the 25 MB aggregate ceiling before writing SharedPreferences; load-time validation uses the same codec rules, and regression coverage verifies complete record serialization.
- DOCX/ODT table import now references the same shared row/column constants as the Writer table editor, preventing the supported table-size limits from drifting between import and interactive editing.

## Writer Implementation Checkpoint — 2026-12-08

- [x] Added a Writer Home-ribbon font-import action for validated TTF/OTF files.
- [x] Font import enforces the shared 25 MB limit, validates font table bounds and family metadata, rejects duplicate/built-in family names, activates the font, and persists the font catalogue only after successful validation.
- [x] Added a widget-level regression assertion that the font-import action is exposed in the Home ribbon.
- [ ] The new font-import UI and its regression assertion have not been executed; Analyze, Tests, signing verification, CI, Android release build, APK signature and package verification remain intentionally deferred under the current user instruction.
- [ ] True independent page-by-page editing remains incomplete: the current Writer still uses one continuous Quill editor over a measured page canvas. The page-projection helpers are not yet wired into independent editable page surfaces.
- [ ] Native Bangla/English spellcheck, persistent image sizing/wrapping, native structured footnotes/endnotes, true tracked changes, live linked TOC/bibliography fields, section-specific layout and complete DOCX/ODT/PDF visual fidelity remain open acceptance items.


## Writer Backup Import Safety — 2026-12-08

- [x] Added a side-effect-free archive preview that validates the ZIP structure and Writer manifest without extracting bundled image assets.
- [x] Changed Writer import flow to show the document-count/duplicate confirmation before extracting any image files.
- [x] A cancelled import or an archive containing only duplicate document IDs no longer leaves extracted image files behind.
- [x] Added a regression test covering preview-without-extraction followed by confirmed extraction.
- [ ] Regression test has not been run, per the user's explicit exclusion of Tests at this stage.
- [ ] True independent page-by-page editing, native Bangla spellcheck, full image wrapping/positioning, native footnote/endnote structures, true tracked changes, live reference fields and complete DOCX/ODT/PDF fidelity remain outstanding.


## Writer Scan OCR Recovery — 2026-12-08

- [x] Writer's Android document-scan flow now retries the complete scanned PDF when one or more page-image OCR attempts fail.
- [x] A successful full-PDF retry replaces the partial page OCR only when it produces more recognized text; if retry fails, already recognized page text is retained.
- [ ] This scan-flow change remains unverified by automated tests and on-device scanning; those checks remain deferred with the explicitly excluded verification gates.

- Added ODT regression coverage for tracked changes, annotations, notes and embedded objects; test authored but not executed.


## Writer Backup Image Integrity — 2026-12-08

- Writer backup export now validates each image's actual file signature against its declared extension and decodes it to enforce valid image data/dimensions before adding it to the archive.
- Writer backup import performs the same signature and decoded-image validation before writing extracted assets, preventing malformed or extension-mismatched image payloads from being restored.
- The backup-preview regression fixture now uses a valid 1×1 PNG, and a negative regression case covers rejection of invalid PNG bytes.
- These regression tests have been authored but not executed. Analyze, Tests, signing-key verification, CI, Android Release Build, APK Signature verification and APK Package verification remain deferred as instructed.

## CI transient dependency retry — 2026-12-09

- The latest failed Android release build was traced to Maven Central HTTP 429 (Too Many Requests) while Gradle resolved Kotlin plugin artifacts; Flutter Analyze and the automated test step had completed successfully in that attempt.
- Updated `.github/workflows/bootstrap.yml` so Android release builds retry up to four times only for recognized transient dependency/network failures (HTTP 429/5xx, connection reset, DNS temporary failure, or timeout). Non-transient build errors still fail immediately; retries use increasing delays.
- Workflow change commit: `036c502787f962ea58efff7a8ae7d17a6aa522f3`.
- A third attempt of the failed workflow run was queued after this change. Release build, APK signature/package checks, and the Android keyboard integration job remain unverified until that attempt completes.
- This CI reliability change does not close the outstanding Writer feature gaps listed above: independent page editors, floating image anchors/wrapping, native structured footnotes/endnotes, true tracked changes, live TOC/fields, section-specific columns/layout, spellcheck, and cross-platform visual acceptance.


## Verification checkpoint — 2026-12-09 (current Draft PR #15 head)

- Workflow run 48317255013 completed with conclusion SUCCESS for the current PR branch head.
- Flutter Analyze: passed.
- Automated Tests: passed (the workflow's Run Tests step completed successfully; the Android keyboard integration test also completed successfully).
- Android signing key decode and pre-build signing-key verification: passed.
- Android Release APK build: passed.
- APK signature and install metadata verification: passed.
- APK package contents verification: passed.
- Android APK artifact upload: passed.
- This verifies the CI workflow gates for the commit checked by this run. It does not replace physical-device acceptance, rendered Bengali PDF/print inspection, DOCX/ODT interoperability testing, or cross-platform acceptance.
- The PR remains Draft, Open and Unmerged.


## Verification record correction — 2026-12-09

- The successful job details previously recorded under run ID 48317255013 were retrieved, but that run could not be matched to the current PR head SHA and therefore must not be treated as verification of PR #15's current head.
- The run associated by GitHub with PR head `81728ad1766f863d2a2004acbd048b91becf34f4` is run 48317379340; it was cancelled during Flutter setup. Analyze, Tests, signing-key verification, Android Release Build, APK signature verification, APK package verification and keyboard integration are therefore not verified for that exact head by this run.
- The earlier successful run remains a successful workflow execution, but its commit association is not established here. No claim of current-head verification is made.


## Writer page-field compatibility follow-up — 2026-12-09

- Header/footer page-field resolution now accepts case-insensitive Word-style `{PAGE}` and `{NUMPAGES}` aliases, with optional whitespace inside the braces, while preserving unknown field tokens.
- Resolved values continue to use Bangla digits when the document language is Bangla.
- Added regression cases for uppercase Word field codes, optional whitespace, total-page aliases and Bangla numeral output. These tests have been authored but not executed in this environment.
- This compatibility improvement does not implement live linked TOC/bibliography fields or close the remaining independent-page editing, floating-image wrapping, native notes, tracked-changes, section-layout or spellcheck gaps.


## Writer page-field interchange compatibility — 2026-12-09

- Extended the runtime page-field resolver and DOCX header/footer exporter together: both now recognize case-insensitive `{PAGE}`, `{NUMPAGES}`, existing `{page}`/`{pages}`, and optional whitespace inside field braces.
- DOCX export emits native Word PAGE/NUMPAGES fields for each alias; the runtime renderer resolves the same aliases and preserves Bangla numeral localization.
- Expanded DOCX export regression coverage to verify multiple native fields in a single header. Tests remain authored and unexecuted until the requested consolidated validation pass.
