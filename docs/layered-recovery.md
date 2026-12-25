# Layered recovery

A reviewer forwards two paragraphs from a memo. The footer is gone. If the sender turned on **Layered recovery**, Sealtrail can look for the spacing choices it made for each recipient. A page screenshot needs different evidence, so the app can also repeat an anonymous seal within the page.

Use **Create copies → Layered recovery** or add `--layered` to `issue`. It is off by default for your own documents. It can affect appearance, copying, text search, accessibility and layout. Preview the first copy and open the exported files in the intended reader. Keep the originals.

## What to choose

| What might come back | How to prepare the copy | What can defeat the check |
| --- | --- | --- |
| A screenshot, a page or a crop | Use QR seal or Tiled with layers. The body carries faint seals independently of the footer. | Cropping away the seals, busy textures, low resolution or color changes |
| A scan or phone photo | **Add a visible print margin** adds a black-and-white symbol at both ends of an extra strip. Test a printout first. | Cropping the strip, blur, glare or low resolution |
| A plain-text memo for printing | **Typeset a print PDF** combines spacing and glyph variations with faint seals and the scan margin. Approve word pairs separately. | Loss of formatting, unreadable symbols or too little varied text |
| Retyped or OCR text | Use **Approved wording** for eligible TXT, Markdown and Word prose. Keep as much context as possible. | Fewer than 48 matching contexts, conflicting choices, rewriting or translation |
| Editable Word or PowerPoint | Use layers for a package identifier plus changes to eligible word spaces and character spacing. Word also offers **Vary glyph widths**. | Reflow, clearing properties and formatting, or retyping |
| A workbook | Use layers for a custom property and an XML comment on each worksheet. Keep the print footer where suitable. | Rebuilding the workbook or extracting cells to CSV |
| Prose from TXT, Markdown or RTF | Use layers and keep several paragraphs when tracing. No label omits the final line. | Replacing all gaps with one ordinary space |
| An interchangeable inventory in TXT or Markdown | Separately enable **Shuffle the first eligible list**. Order can survive even when formatting is gone. | Sorting, rewriting items, or recovering fewer than 20 distinct entries |

A sender can use **Trace a copy → Trace copied text** to inspect plain text once, directly from the clipboard. A file preserves more evidence, especially character spacing. For a scanned page, keep the highest-resolution image available. Preserve the original recovered bytes separately.

## Why these techniques

Each channel preserves a different part of a copy. A screenshot can retain page seals while losing file properties. Pasting into another editor can preserve word spaces or list order while losing a visible footer. Use more than one channel when the document allows it.

| Technique considered | Decision for this version |
| --- | --- |
| [Word and line shifts](https://tnlandforms.us/cns04/brassil95electronic.pdf) | Anchor spacing to neighboring words. Paragraphs can move without forcing every later decision to change. |
| [Character shape changes](https://www.cs.columbia.edu/cg/fontcode/) | FontCode modifies glyph outlines. Sealtrail scales selected words in DOCX or individual letters in a new PDF. Its reader uses document formatting. It cannot recover glyph widths from a photo. |
| Letter swaps, [look-alike characters](https://www.unicode.org/reports/tr39/) and [automatic synonym changes](https://www.cerias.purdue.edu/assets/pdf/bibtex_archive/2007-38.pdf) | Keep spelling intact. [Context-aware lexical substitution](https://mlanthology.org/aaai/2022/yang2022aaai-tracing/) inspired a manual option. The sender supplies every alternative and approves its uses. |
| [Print and scan watermarking](https://www.mdpi.com/1424-8220/23/17/7365) | The visible margin gives a second, monochrome option when thresholding removes faint tints. [Screen-to-camera research](https://arxiv.org/abs/2304.12682) studies different detectors. Physical capture remains unverified here. |
| [Collusion-resistant fingerprint codes](https://pure.tue.nl/ws/files/3635874/899776697960455.pdf) | These require a model for combining copies, a code design and a calibrated decoder. Sealtrail reports conflicting evidence when it can detect it. It cannot reliably identify the people behind a combined copy. |

## How the pieces fit

### Recipient-specific choices

The [issuance process](design.md#from-document-to-receipt) creates a fresh shared secret and salt for each copy. CryptoKit HKDF-SHA-256 uses separate context strings for these purposes.

| Context | Purpose |
| --- | --- |
| `Sealtrail trace v1` | Existing 96-bit public lookup code |
| `Sealtrail recovery v1` | Three tables of 4,096 binary choices, then separate 80-bit page and Office identifiers |
| `Sealtrail list order v1` | A 256-bit HMAC-SHA-256 key for ordering items |
| `Sealtrail print and glyphs v1` | An 80-bit margin identifier followed by 4,096 glyph-width choices |
| `Sealtrail approved wording v1` | A 256-bit HMAC-SHA-256 key for selecting substitutions |

The tables give the sender repeatable choices for a particular preview. Their size does not add entropy to the key. The QR codes contain text, never an address to contact. The added identifiers do not contain a recipient name. Printing a name is a separate option.

Sealtrail decodes the finished copy and retains only confirmed, intended observations in the encrypted vault. ML-DSA-87 covers those observations and the receipt. The CLI emits counts for known matches. The CLI omits the choice tables, item digests, word pairs and context digests. The recipient receives the readable file. The new reader verified synthetic receipts produced by both the 1.0.0 and 1.1.0 source releases. Keep all readers current after issuing a copy with new layers. Older readers can reject unfamiliar marks or omit them.

### Text and typography

The idea of using space comes from research on [line and word shifts](https://tnlandforms.us/cns04/brassil95electronic.pdf). Research on [local document fingerprints](https://theory.stanford.edu/~aiken/publications/papers/sigmod03.pdf) motivated a different choice for editable text. A decision depends on the adjacent words, so inserting a sentence or moving paragraphs leaves most other decisions intact. Sealtrail uses its own adjacent-word rule.

1. Find two letter-only words, each 2–64 UTF-16 units, separated by one ordinary space. Lowercase the pair, separate the words with a null character in memory, normalize to NFC, and use the first 12 bits of SHA-256 as the table index. Repeated pairs and collisions share a position. Repeating a sentence cannot multiply its score.
2. For plain prose, one choice varies width and another varies the number of space characters. The single-character forms are U+2004 and U+2005. The two-character forms are U+2006 twice, or U+2006 followed by U+200A. [Unicode compatibility normalization](https://www.unicode.org/reports/tr15/) can preserve the count even when it erases the distinction between widths. Fonts and [line breaking](https://www.unicode.org/reports/tr14/) affect the result.
3. In Word, PowerPoint and RTF, use a single U+2004 or U+2005 character and vary character spacing by plus or minus 0.1 point on eligible gaps. Use [Word run spacing](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.spacing?view=openxml-3.0.1), [DrawingML run properties](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.drawing.runproperties) or [AppKit kerning](https://developer.apple.com/documentation/foundation/nsattributedstring/key/kern). Complex runs can be skipped. Workbook cells and formulas are outside the spacing encoder.
4. During tracing, a searchable PDF made from previously marked prose may still contain evidence even when its extracted text shows ordinary spaces. The reader estimates gap widths from [PDFKit bounds](https://developer.apple.com/documentation/pdfkit/pdfpage/characterbounds%28at%3A%29), subtracts adjacent glyph bearings and compares the result to Core Text measurements for the four candidate gaps. It skips ambiguous choices. Font substitution, justification, complex scripts and document conversion can defeat this estimate.

The writer limits work to 65,536 eligible gaps and 4,096 character-spacing edits. Plain text uses conservative line heuristics. They skip fenced Markdown blocks, common code and link syntax, leading indentation and front matter. They are not a general Markdown parser. Avoid layers on machine-readable input, source code, tables, signed text and documents that require exact spacing.

Each spacing channel needs both variations among overlapping positions. A shared position contributes at most one comparison per channel. Contradictory observations count as disagreements. For `n` comparisons, a pattern requires at least 48 and permits at most `floor((n - 48) / 10)` disagreements. At 48 all must agree. At 100, five can disagree. This is an engineering threshold. A signal count is neither a probability nor a confidence score.

### Glyph widths and print PDFs

For DOCX, `--layered --glyph-widths` sets [Word character scaling](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.characterscale?view=openxml-3.0.1) to 98% or 102% on eligible words immediately preceding marked spaces. Existing explicit scaling and text fitting are skipped. A reader can still find the pattern when an editor has replaced the special spaces with ordinary spaces. Clearing character formatting can remove it. Inspect the result in Word.

Use `--layered --print-pdf` on a UTF-8 TXT memo to make a searchable PDF. Core Text reflows up to 32,768 UTF-16 units into at most five pages, applying a 2% horizontal variation to eligible penultimate ASCII letters before marked gaps. The writer checks the extracted word sequence against the approved text before adding page seals, the visible print margin and any footer. It then reads back the finished PDF. Reading the glyphs depends on the sizes PDFKit reports for Helvetica Neue. A font change, flattening or a different PDF producer may erase this signal.

Both modes require at least 48 matching, distinct glyph positions with both widths and zero disagreements. These positions are scored separately from spacing. A print PDF must also pass the spacing and optical checks. The app never retypesets an existing PDF or modifies the original.

### Approved wording

The simplest example is `route | path`. In “the coastal route crosses” and “the inland route follows”, either word might work. An evacuation route or a quoted title might need the exact word. Review every instance before authorizing the pair.

1. Open **Approved wording** or pass `--wording pairs.txt` with `--layered`. Supply 1–64 distinct pairs, one per line, with a vertical bar between the words. Each word must contain only letters and take 2–48 UTF-16 units. Use each word once across all pairs. The rule file must be regular UTF-8, up to 8 KiB. The CLI treats the file as approval for every eligible occurrence.
2. The search matches capitalization and requires one ordinary space and a neighboring word on each side. It skips adjacent substitutions, lists identified by leading bullets, and common code and markup. DOCX uses simple, single-run paragraphs directly in the body. This heuristic cannot classify intent. Check names, quotations, references and instructions yourself.
3. Approval is tied to the original file digest. Every source word must occur in eligible prose, with at least two distinct contexts across all rules. There can be up to 512 eligible uses in at most 1 MiB of candidate text and fewer than 65,536 scanned prose words. A document already containing both variants in a matching context is rejected.
4. For each three-word window, lowercase and normalize to NFC, separate words with nulls and retain 128 bits of SHA-256. Rank distinct original windows by per-copy HMAC. Change the first half, rounded down. Repeated contexts share the same choice. Re-read all choices before signing. The encrypted record includes the two digests and the selected variant. The exported words remain readable.
5. The trace checks up to 131,072 words. Capitalization, punctuation between words, line order and spacing can change without losing most contexts. Any contradictory context rules out wording evidence for that assignment. A standalone match needs at least 48 distinct contexts, including at least 12 unchanged and 12 changed. Smaller samples with both variants can support another match. Repetition cannot increase the count.

Use this only where both versions are appropriate. Selecting a few pairs may yield the same mix on multiple copies. The trace also checks other available layers and shows all matching assignments.

### Optional list order

Work on [natural language watermarking](https://www.cerias.purdue.edu/assets/pdf/bibtex_archive/2007-38.pdf) illustrates the problem of preserving meaning. Rearranging letters, substituting synonyms or changing punctuation can alter a name, a figure or an obligation. The list option moves whole items and requires separate permission.

`--layered --shuffle-list` selects the first eligible block. Use blank lines around the list, one consistent marker (`-`, `*`, `+` or `•`), a space and one item beginning with a letter per line. The block must contain 20–512 distinct entries of at most 512 UTF-16 units each. Keep rankings, instructions, chronology, priorities, references to line numbers and dependent steps out of this mode. Eligibility checks cannot determine meaning.

The sender normalizes the item text, takes a 128-bit prefix of a SHA-256 digest per item, and sorts by the per-copy HMAC of that digest. The signed record retains the resulting sequence of digests. A match requires at least 20 distinct shared items in the issued relative order, with no repeated shared item. Deletions can survive. The reader also checks for bullet markers after line breaks have become spaces.

A copied list can lose its bullets or gain automatic numbering. Sealtrail checks separate lines and Word or PowerPoint paragraphs as well as explicit bullet items. It considers up to 4,096 candidate rows. For screenshots and scanned pages, when [Apple Vision](https://developer.apple.com/documentation/vision/recognizing-text-in-images) runs text recognition, Sealtrail checks the first candidate for each line in reading order on the Mac. The OCR pass uses US English. Recognition errors, columns and wrapped items can put fewer than 20 items in their original relative order.

![The preview shows the first few rows of a 24-item shuffled inventory and the marks read back before export.](shuffled.png)

### Office structure and visual marks

The Office identifier (`SLX1-…`) is recorded in a [custom file property](https://learn.microsoft.com/en-us/office/open-xml/word/how-to-set-a-custom-property-in-a-word-processing-document) and repeated in an XML comment within the Word document body part, each slide or each worksheet. The same identifier found twice counts as one signal. Some editors discard comments on save.

For PDFs and images, the page identifier (`SLV1-…`) goes into up to five [QR symbols with level Q error correction](https://www.qrcode.com/en/about/error_correction.html). A small grayscale rendition helps the writer choose relatively uniform regions near the center and corners. Complementary tints allow a second [Vision](https://developer.apple.com/documentation/vision/vndetectbarcodesrequest) pass to suppress neutral ink when direct QR recognition fails. The footer QR carries the main trace code independently. The existing [image pixel mark](design.md#surviving-a-change-of-medium) is separate.

With `--print-margin`, a separate identifier (`SLP1-…`) appears twice as a high-contrast [Aztec symbol](https://developer.apple.com/documentation/coreimage/ciazteccodegenerator) using [Core Image](https://developer.apple.com/library/archive/documentation/GraphicsImaging/Reference/CoreImageFilterReference/index.html) correction level 33. A white strip widens the page on the right. PDF strip width is 13.5% of the shorter side, limited to 52–82 points. Images use 6–12 pixels per module in the margin. Adding the strip also raises the minimum module size for the faint seals from three to four pixels. On a small image or when just one mark is detected, the reader can rescan the right corners for a missing margin or rescale the page for a missing faint seal. It can enlarge a small corner to 384 × 384 pixels and apply a black-and-white threshold before trying again. The reader accepts the [Aztec symbology](https://developer.apple.com/documentation/vision/vnbarcodesymbology/aztec) and checks the identifier against the local records. Keeping even one end of the strip may help. The symbol travels with the copy and can be transplanted.

The shorter edge must be at least 160 PDF points or 384 image pixels. Page seals are attempted on every page. Issuance checks optical recovery on the first page of an imported PDF and across the pages of a newly typeset memo. Tracing checks at most the first five pages visually and for estimated typography, alongside the ordinary text-code search. Extract another page if needed. Extremely busy art can make readback fail. In that case, use a different style or disable layers.

## What a match means

A matching digest identifies exact bytes. A matching identifier, list order, typography or sufficient wording pattern can identify an assignment even when the file changed. Several records can match. Review them together with unknown marks. Treat mixtures as unresolved. People with multiple copies can compare and combine them. Research on [collusion-resistant fingerprinting](https://pure.tue.nl/ws/files/3635874/899776697960455.pdf) relies on specific assumptions and decoders. Sealtrail makes no such guarantee. A determined editor can remove or transplant evidence.

The [security guide](../SECURITY.md#what-a-match-establishes) describes what a signed record establishes. No match can establish who disclosed a document.

## Verification on synthetic documents

Run `make test` on a Mac with the [pinned toolchain](../RELEASE.md#what-is-pinned). The [text tests](../Tests/SealtrailTests/RecoveryTests.swift), [Office tests](../Tests/SealtrailTests/OfficeTests.swift) and [media tests](../Tests/SealtrailTests/MediaTests.swift) cover the basic decisions, rejection paths and cross-format checks. Additional development trials used the same synthetic passage and disposable recipients on Apple silicon.

| Trial | Observed result |
| --- | --- |
| 90 distinct positions from the TXT passage | NFKC retained 90 matching count signals. A reordered five-line excerpt retained 112 signals across width and count. Edited and uppercased text matched 168 of 170. Uniform whitespace produced no match. |
| 64 assignments of one passage in the same vault | For every copy, the first five lines in reverse order and the full text after NFKC normalization each returned just that assignment. All 128 checks matched. None of the 8,064 comparisons with other assignments matched. Unmarked and uniformly spaced controls returned no match. |
| Plain text converted to searchable PDFs with Core Text | 192 of 192 marked conversions matched. No matches in 192 unmarked and 192 different-copy comparisons. One passage, 24 assignments per font, cycling 10, 12, 14 and 16 points. |
| Optical trials | Seven backgrounds passed all 24 assignments on each of the original raster, center half-width and half-height crop, JPEG at quality 0.8 and two-thirds resize. A dense multicolored noise pattern failed every optical check, including initial readback. |
| Office round trips | python-docx 1.2.0, python-pptx 1.0.2 and openpyxl 3.1.5 opened and saved a report, a slide deck and two workbooks. All four traced. Word and slide prose still matched after extraction as plain text. |
| List with 24 entries | Four deletions and whitespace collapse with retained bullet markers still matched. The reader also recognized unbulleted lines, automatic numbering and the list pasted into Word. A 19-item subset, the original order, a reversal and a repeated list did not. |

The sample inventory also matched in three synthetic JPEGs at 850 × 1,540 pixels. Each contained 24 entries in a single column. One image had no bullets, one used dots and one used dashes. Reversing the rows produced no match. Use `sealtrail demo` to repeat the text-only example without creating a vault on disk.

The PDF trial used Helvetica Neue Medium, Times New Roman, Georgia, Palatino, Arial, Helvetica, Menlo and Avenir Next. The seven passing optical backgrounds were the sample field report, a PDF of dense text, plain light and dark fields, broad colored shapes, dense text on an image and overlapping translucent shapes. These small, controlled trials do not predict real-world error rates. They did not test a physical print–scan, a camera, Microsoft Office or adversarial collaboration. [Print–scan research](https://www.mdpi.com/1424-8220/23/17/7365) uses different methods and test conditions.

### Printing, photography and OCR simulations

The following trials used fresh synthetic assignments on Apple silicon. The first set used 24 copies of the sample 530 × 680 point field report, each with a hidden label, page seals and the print margin. The numbers describe how often each **expected identifier** was read. Both symbols can work on the same page. No unrelated identifier was returned and an unmarked control stayed negative across the seven transformations.

| Simulated input | Print margin | Faint seal |
| --- | ---: | ---: |
| Full page at 1,800 pixels high | 24/24 | 24/24 |
| Grayscale JPEG at 150 dpi, quality 0.75 | 24/24 | 24/24 |
| Black and white at 150 dpi, threshold 168/255 | 24/24 | 0/24 |
| One 195 × 195 pixel corner, thresholded, JPEG quality 0.8 | 24/24 | 0/24 |
| Removed the strip, JPEG quality 0.84 | 0/24 | 24/24 |
| Perspective distortion, dimmed, 1,300 pixels, blur radius 1.2, JPEG quality 0.78 | 24/24 | 19/24 |
| Same perspective and dimming, 700 pixels, blur radius 2.1, JPEG quality 0.6 | 0/24 | 0/24 |

A separate test used 240 copies of the 768 × 512 pixel image in [MediaTests.swift](../Tests/SealtrailTests/MediaTests.swift). We added both marks, resized the entire result with high-quality interpolation and saved JPEGs at quality 0.82. At 365 pixels wide, both identifiers survived in 240/240 copies. At 285 pixels wide, the print margin survived in 240/240 and the faint seal in 102/240. No unrelated identifiers appeared.

Detector versions can change the results. A separate build using Vision barcode request revision 3 recovered the margin for 32/32 assignments at each size. The faint seal survived in 32/32 at 365 pixels and 13/32 at 285 pixels. At the minimum input dimension of 384 pixels, all 96 full-size exports across three aspect ratios passed readback. These image trials used the same background.

Two independent OCR trials each used 12 two-page print PDFs made from the 72 synthetic route sentences in [WordingTests.swift](../Tests/SealtrailTests/WordingTests.swift) and the approved pair `route | path`. The writer recovered 123–124 glyph positions per assignment. For OCR, we rasterized at 1,754 pixels high, removed the right strip, converted to black and white at 168/255 and saved JPEGs at quality 0.8. We joined both pages and collapsed whitespace before tracing the extracted text. Each trial’s vault also held a separately issued DOCX of that passage.

| Text source | Correct assignment alone | Matching contexts |
| --- | ---: | ---: |
| Poppler `pdftotext -layout` on the PDFs | 24/24 | 72 |
| Apple Vision on the JPEGs | 24/24 | 61–72 |
| Tesseract 5.5.2, English, page segmentation mode 6 on the JPEGs | 24/24 | 66–72 |
| macOS `textutil` DOCX to plain text | 2/2 | 72 |

The unmodified passage, a version with every instance replaced, and both versions concatenated returned no matches. The [image-only PDF test](../Tests/SealtrailTests/MediaTests.swift) also exercises the built-in trace directly after removing the strip, searchable text and faint seals. The [Word test](../Tests/SealtrailTests/OfficeTests.swift) retains only glyph widths, then checks that uniform formatting cannot identify a copy. These small samples share a template. They give no field error rate.

For a physical check, issue the sample PDF to two fictional recipients with **No label**, **Layered recovery** and **Add a visible print margin**. Keep the sample vault open. Compare a flatbed scan, a grayscale photocopy and an angled phone photo of each page with an unmarked original. Trace each file separately and record the resolution, crop, matching channels, missed assignments and any extra matches. Use a fresh trial for each printer or camera. Physical printing, scanning and phone capture remain untested.
