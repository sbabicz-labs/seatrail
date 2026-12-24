# Layered recovery

A reviewer forwards two paragraphs from a memo. The footer is gone. If the sender turned on **Layered recovery**, Sealtrail can look for the spacing choices it made for each recipient. A page screenshot needs different evidence, so the app can also repeat an anonymous seal within the page.

Use **Create copies → Layered recovery** or add `--layered` to `issue`. It is off by default for your own documents. It can affect appearance, copying, text search, accessibility and layout. Preview the first copy and open the exported files in the intended reader. Keep the originals.

## What to choose

| What might come back | How to prepare the copy | What can defeat the check |
| --- | --- | --- |
| A screenshot, a page or a crop | Use QR seal or Tiled with layers. The body carries faint seals independently of the footer. | Cropping away the seals, busy textures, low resolution or color changes |
| Editable Word or PowerPoint | Use layers for a package identifier plus changes to eligible word spaces and character spacing. | Reflow, clearing properties and formatting, or retyping |
| A workbook | Use layers for a custom property and an XML comment on each worksheet. Keep the print footer where suitable. | Rebuilding the workbook or extracting cells to CSV |
| Prose from TXT, Markdown or RTF | Use layers and keep several paragraphs when tracing. No label omits the final line. | Replacing all gaps with one ordinary space |
| An interchangeable inventory in TXT or Markdown | Separately enable **Shuffle the first eligible list**. Order can survive even when formatting is gone. | Sorting, rewriting items, or recovering fewer than 20 distinct entries |

A sender can use **Trace a copy → Trace copied text** to inspect plain text once, directly from the clipboard. A file preserves more evidence, especially character spacing. For a scanned page, keep the highest-resolution image available. Preserve the original recovered bytes separately.

## Why these techniques

Each channel preserves a different part of a copy. A screenshot can retain page seals while losing file properties. Pasting into another editor can preserve word spaces or list order while losing a visible footer. Use more than one channel when the document allows it.

| Technique considered | Decision for this version |
| --- | --- |
| [Word and line shifts](https://tnlandforms.us/cns04/brassil95electronic.pdf) | Anchor spacing to neighboring words. Paragraphs can move without forcing every later decision to change. |
| [Character shape changes](https://www.cs.columbia.edu/cg/fontcode/) | FontCode uses small changes to glyph shapes. Sealtrail leaves the fonts alone. Recovering a custom shape would depend on the rendered typeface and a separate detector. |
| Letter swaps, [look-alike characters](https://www.unicode.org/reports/tr39/) and [automatic synonym changes](https://www.cerias.purdue.edu/assets/pdf/bibtex_archive/2007-38.pdf) | A name, reference or instruction must keep its spelling and meaning. Whole-item order is an explicit choice for interchangeable entries. |
| [Print and scan watermarking](https://www.mdpi.com/1424-8220/23/17/7365) | Repeated symbols provide a way to test optical recovery on screen. Use a visible QR footer for paper and test your printer and scanner with sample pages. Physical capture remains unverified. |
| [Collusion-resistant fingerprint codes](https://pure.tue.nl/ws/files/3635874/899776697960455.pdf) | These require a model for combining copies, a code design and a calibrated decoder. Sealtrail reports conflicting evidence when it can detect it. It cannot reliably identify the people behind a combined copy. |

## How the pieces fit

### Recipient-specific choices

The [issuance process](design.md#from-document-to-receipt) creates a fresh shared secret and salt for each copy. CryptoKit HKDF-SHA-256 uses three independent context strings.

| Context | Purpose |
| --- | --- |
| `Sealtrail trace v1` | Existing 96-bit public lookup code |
| `Sealtrail recovery v1` | Three tables of 4,096 binary choices, then separate 80-bit page and Office identifiers |
| `Sealtrail list order v1` | A 256-bit HMAC-SHA-256 key for ordering items |

The tables give the sender repeatable choices for a particular preview. Their size does not add entropy to the key. The QR codes contain text, never an address to contact. The added identifiers do not contain a recipient name. Printing a name is a separate option.

Sealtrail decodes the finished copy and retains only confirmed, intended observations in the encrypted vault. ML-DSA-87 covers those observations and the receipt. The CLI emits counts for known matches. Neither the choice table nor the list fingerprints appear in its JSON. The recipient receives the readable file. Existing version 1.0 receipts lack these optional fields and retain their original verification path.

### Text and typography

The idea of using space comes from research on [line and word shifts](https://tnlandforms.us/cns04/brassil95electronic.pdf). Research on [local document fingerprints](https://theory.stanford.edu/~aiken/publications/papers/sigmod03.pdf) motivated a different choice for editable text. A decision depends on the adjacent words, so inserting a sentence or moving paragraphs leaves most other decisions intact. Sealtrail uses its own adjacent-word rule.

1. Find two letter-only words, each 2–64 UTF-16 units, separated by one ordinary space. Lowercase the pair, separate the words with a null character in memory, normalize to NFC, and use the first 12 bits of SHA-256 as the table index. Repeated pairs and collisions share a position. Repeating a sentence cannot multiply its score.
2. For plain prose, one choice varies width and another varies the number of space characters. The single-character forms are U+2004 and U+2005. The two-character forms are U+2006 twice, or U+2006 followed by U+200A. [Unicode compatibility normalization](https://www.unicode.org/reports/tr15/) can preserve the count even when it erases the distinction between widths. Fonts and [line breaking](https://www.unicode.org/reports/tr14/) affect the result.
3. In Word, PowerPoint and RTF, use a single U+2004 or U+2005 character and vary character spacing by plus or minus 0.1 point on eligible gaps. Use [Word run spacing](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.wordprocessing.spacing?view=openxml-3.0.1), [DrawingML run properties](https://learn.microsoft.com/en-us/dotnet/api/documentformat.openxml.drawing.runproperties) or [AppKit kerning](https://developer.apple.com/documentation/foundation/nsattributedstring/key/kern). Complex runs can be skipped. Workbook cells and formulas are outside the spacing encoder.
4. During tracing, a searchable PDF made from previously marked prose may still contain evidence even when its extracted text shows ordinary spaces. The reader estimates gap widths from [PDFKit bounds](https://developer.apple.com/documentation/pdfkit/pdfpage/characterbounds%28at%3A%29), subtracts adjacent glyph bearings and compares the result to Core Text measurements for the four candidate gaps. It skips ambiguous choices. Font substitution, justification, complex scripts and document conversion can defeat this estimate.

The writer limits work to 65,536 eligible gaps and 4,096 character-spacing edits. Plain text uses conservative line heuristics. They skip fenced Markdown blocks, common code and link syntax, leading indentation and front matter. They are not a general Markdown parser. Avoid layers on machine-readable input, source code, tables, signed text and documents that require exact spacing.

Each channel needs both variations among overlapping positions. A shared position contributes at most one comparison per channel. Contradictory observations count as disagreements. For `n` comparisons, a pattern requires at least 48 and permits at most `floor((n - 48) / 10)` disagreements. At 48 all must agree. At 100, five can disagree. This is an engineering threshold. A signal count is neither a probability nor a confidence score.

### Optional list order

Work on [natural language watermarking](https://www.cerias.purdue.edu/assets/pdf/bibtex_archive/2007-38.pdf) illustrates the problem of preserving meaning. Rearranging letters, substituting synonyms or changing punctuation can alter a name, a figure or an obligation. Sealtrail leaves words intact. It changes the order of whole items only with separate permission.

`--layered --shuffle-list` selects the first eligible block. Use blank lines around the list, one consistent marker (`-`, `*`, `+` or `•`), a space and one item beginning with a letter per line. The block must contain 20–512 distinct entries of at most 512 UTF-16 units each. Keep rankings, instructions, chronology, priorities, references to line numbers and dependent steps out of this mode. Eligibility checks cannot determine meaning.

The sender normalizes the item text, takes a 128-bit prefix of a SHA-256 digest per item, and sorts by the per-copy HMAC of that digest. The signed record retains the resulting sequence of digests. A match requires at least 20 distinct shared items in the issued relative order, with no repeated shared item. Deletions can survive. The reader also checks for bullet markers after line breaks have become spaces.

A copied list can lose its bullets or gain automatic numbering. Sealtrail checks separate lines and Word or PowerPoint paragraphs as well as explicit bullet items. It considers up to 4,096 candidate rows. For screenshots and scanned pages, when [Apple Vision](https://developer.apple.com/documentation/vision/recognizing-text-in-images) runs text recognition, Sealtrail checks the first candidate for each line in reading order on the Mac. The OCR pass uses US English. Recognition errors, columns and wrapped items can put fewer than 20 items in their original relative order.

![The preview shows the first few rows of a 24-item shuffled inventory and the marks read back before export.](shuffled.png)

### Office structure and visual marks

The Office identifier (`SLX1-…`) is recorded in a [custom file property](https://learn.microsoft.com/en-us/office/open-xml/word/how-to-set-a-custom-property-in-a-word-processing-document) and repeated in an XML comment within the Word document body part, each slide or each worksheet. The same identifier found twice counts as one signal. Some editors discard comments on save.

For PDFs and images, the page identifier (`SLV1-…`) goes into up to five [QR symbols with level Q error correction](https://www.qrcode.com/en/about/error_correction.html). A small grayscale rendition helps the writer choose relatively uniform regions near the center and corners. Complementary tints allow a second [Vision](https://developer.apple.com/documentation/vision/vndetectbarcodesrequest) pass to suppress neutral ink when direct QR recognition fails. The footer QR carries the main trace code independently. The existing [image pixel mark](design.md#surviving-a-change-of-medium) is separate.

The shorter edge must be at least 160 PDF points or 384 image pixels. Page seals are attempted on every page. Issuance checks optical recovery on the first page. Tracing checks at most the first five pages visually and for estimated typography, alongside the ordinary text-code search. Extract another page if needed. Extremely busy art can make readback fail. In that case, use a different style or disable layers.

## What a match means

A matching digest identifies exact bytes. A matching identifier, list order or sufficient spacing pattern can identify an assignment even when the file changed. Several records can match. Review them together with unknown marks. Treat mixtures as unresolved. People with multiple copies can compare and combine them. Research on [collusion-resistant fingerprinting](https://pure.tue.nl/ws/files/3635874/899776697960455.pdf) relies on specific assumptions and decoders. Sealtrail makes no such guarantee. A determined editor can remove or transplant evidence.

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
