# Sealtrail

**Give each recipient a different copy.** When a file turns up elsewhere, drop it into Sealtrail to see which copy you issued, to whom and when.

[Download v1.2.0 for macOS](https://github.com/sbabicz-labs/seatrail/releases/download/v1.2.0/Sealtrail-1.2.0-macOS-universal.zip) · [Install](#install) · [YubiKeys](#yubikey-compatibility) · [Command line](#command-line) · [Security](SECURITY.md) · [Layered recovery](docs/layered-recovery.md) · [Design and tests](docs/design.md)

<picture>
  <source media="(prefers-reduced-motion: reduce)" srcset="docs/setup.png">
  <img src="docs/sealtrail.gif" alt="Sealtrail opens on the fingerprint welcome screen, creates two sample copies of a field report, then matches a cropped JPEG to the copy issued to Harbor East.">
</picture>

Sealtrail runs on macOS 26 or later. The SwiftUI app and CLI share a local SQLite vault. Recipients open the files in their usual apps. No server, account, tracking pixels or network callbacks.

**A match identifies the assigned copy.** The file may have passed through several hands. Even an exact match cannot establish who disclosed it. Sealtrail supports investigations and deterrence. Exported files are readable and can be copied, edited and forwarded.

## Try it in a minute

1. Open Sealtrail and choose **Explore with sample files**. The sample vault lives in memory. Use the supplied fictional documents because the records disappear when you leave.
2. Open the field report and choose **Create copies**. Enter one recipient per line. Check the [first copy preview](docs/compose.png), then export to an empty folder.
3. In **Issued copies**, check which file belongs to each recipient. **Share** opens the macOS share sheet for that file. You decide what to send and where.
4. Rename one of the exported files in Finder. Drop it into **Trace a copy**. Try a screenshot that includes a faint page seal and excludes the footer, then compare the results.
5. Open **Pilot programme.txt**, choose **Create copies** and select **No label**. This turns on **Layered recovery**. Export a copy. Open the exported text, copy several paragraphs and choose **Trace copied text** in **Trace a copy**.
6. Try the same sample with [list shuffling](docs/layered-recovery.md#optional-list-order). Copy just the field inventory, remove the bullet symbols and keep each entry on its own line. Trace the copied text again.
7. On the same memo, choose **Approved wording → Try sample pairs**. Review the highlighted sentences and approve only if either word fits each use. Turn on **Typeset a print PDF** to combine those choices with spacing, glyph widths, faint page seals and a visible scan margin.

![A local trace identifies the assigned copy and explains the limits of the match.](docs/matched.png)

| Result | What you learned |
| --- | --- |
| Exact copy found | The file's SHA-256 matches a verified, signed issuance record. Renaming leaves that match intact. |
| Trace code found | A recovered or manually entered code matches a record. A code can be transplanted. Check the document and distribution history independently. |
| Recovery marks found | An optical or Office identifier, a typography pattern, approved word choices or list order matches a signed record. The file may have changed. |
| Multiple marks found | Review all the candidates. Never select a recipient based on the first match. |
| Original, unknown or no match | No recipient can be assigned from the available evidence. Try the original file, a clearer image or a complete visible code. |

## Install

[Sealtrail 1.2.0](https://github.com/sbabicz-labs/seatrail/releases/tag/v1.2.0) is a universal app for Apple silicon and Intel, built from [commit 8f4a86d](https://github.com/sbabicz-labs/seatrail/commit/8f4a86dacef50981b54ae8aa1cf74206ed3f3b88). **The build is ad-hoc signed and has no Apple notarization.** Gatekeeper may block a download. Keep macOS protections enabled. Building locally from reviewed source is an alternative.

In an **empty folder**, download the ZIP, verify the pinned SHA-256 and extract it using macOS tools. Stop if any check fails.

```sh
(
  set -e
  zip=Sealtrail-1.2.0-macOS-universal.zip
  curl --disable --fail --location --proto '=https' --output "$zip" \
    "https://github.com/sbabicz-labs/seatrail/releases/download/v1.2.0/$zip"
  printf '%s  %s\n' 'bc28604f8e9d903279b2b35e063e341c6c0bda22d000557e4a9474ac96b39a0e' "$zip" | shasum -a 256 -c -
  ditto -x -k "$zip" .
  codesign --verify --strict --all-architectures Sealtrail.app
)
```

Move `Sealtrail.app` to Applications. To build locally, select Xcode 27.1, clone the repository, check out `8f4a86dacef50981b54ae8aa1cf74206ed3f3b88` and run `make test` followed by `make app`. The app is written to `dist/Sealtrail.app` with a CLI link at `dist/sealtrail`.

<details>
<summary>Verify the immutable release and all four assets using GitHub CLI</summary>

Use a recent GitHub CLI in a separate empty directory. [GitHub's release attestation](https://docs.github.com/en/code-security/how-tos/secure-your-supply-chain/secure-your-dependencies/verify-release-integrity) binds the tag, commit and uploaded files. The [app SBOM](https://github.com/sbabicz-labs/seatrail/releases/download/v1.2.0/Sealtrail-1.2.0.cdx.json) covers the ZIP, bundled files and direct macOS load commands. The [source SBOM](https://github.com/sbabicz-labs/seatrail/releases/download/v1.2.0/source.cdx.json) records the source scan.

```sh
(
  set -e
  repo=sbabicz-labs/seatrail
  tag=v1.2.0
  gh release verify "$tag" -R "$repo"
  gh release download "$tag" -R "$repo"
  for asset in Sealtrail-1.2.0-macOS-universal.zip Sealtrail-1.2.0.cdx.json source.cdx.json SHA256SUMS
  do
    gh release verify-asset "$tag" "$asset" -R "$repo"
  done
  shasum -a 256 -c SHA256SUMS
)
```

</details>

## Create a lasting vault

Choose your key storage once during setup. The app generates an ML-KEM-1024 key pair and an ML-DSA-87 key pair. Each copy gets a fresh encapsulation, 32 random bytes from macOS and a short, public 96-bit identifier. **Regenerate** changes the pending code. The signed assignment and private key material stay on the sender's Mac.

| Option | How it works |
| --- | --- |
| Secure Enclave | Device-bound CryptoKit keys on supported Macs. The login Keychain holds the separate vault key. |
| Mac Keychain | Software post-quantum keys encrypted in the vault. The login Keychain holds the vault key. |
| YubiKey · PIV | An existing compatible smart-card key wraps the vault key in the login Keychain. The post-quantum keys remain software keys. Setup tests a wrap and unwrap before accepting the token. |

[View the setup screen](docs/setup.png). Keep the original Mac, login Keychain and any required token. A database backup alone is insufficient. There is no recovery password or key migration in this version. See [storage and recovery](SECURITY.md#storage-and-recovery) before using real documents.

### YubiKey compatibility

Choose a YubiKey with [PIV smart card support](https://docs.yubico.com/software/yubikey/tools/authenticator/auth-guide/piv-certificates.html). The fingerprint on the welcome screen is artwork. Sealtrail doesn’t require a fingerprint reader.

| Family | PIV support |
| --- | --- |
| [YubiKey 5 Series](https://www.yubico.com/products/identifying-your-yubikey/) | 5 NFC, 5C NFC, 5C, 5 Nano, 5C Nano and 5Ci, plus the 5 FIPS and 5 CSPN series. |
| [YubiKey Bio Series](https://www.yubico.com/products/yubikey-bio-series/) | **Multi-protocol Edition** supports PIV. **FIDO Edition** does not. |
| YubiKey 4 Series and YubiKey NEO | Both support PIV. |
| [Security Key Series by Yubico](https://www.yubico.com/products/security-key/) | No PIV support. These keys are FIDO-only. |

**Check your key before creating a vault.** Connect it over USB, select **YubiKey · PIV** in setup and click **Refresh**. With Sealtrail installed in Applications, the same check is available in Terminal.

```sh
/Applications/Sealtrail.app/Contents/MacOS/Sealtrail tokens
```

macOS must see a [compatible decryption key](docs/design.md#from-document-to-receipt) and its certificate, typically in [slot 9D (Key Management)](https://docs.yubico.com/yesdk/users-manual/application-piv/slots.html). A listed fingerprint identifies a candidate public key. During setup, Sealtrail wraps the vault key and checks that the token can unwrap it. Sealtrail never creates or replaces keys on the card.

The table reflects Yubico’s specifications. [Testing](docs/design.md#verification-notes) covered software-generated RSA and EC keys. Physical YubiKeys remain untested.

## Choose a mark

Drag originals into **Documents** or press **⌘O**. Files are copied into the vault. Check the output in the intended reading app before distributing. The default **Fine print** shows the code alone. Printing the recipient's name requires an explicit choice. For privacy, use an alias.

| Input | Styles | What changes |
| --- | --- | --- |
| PDF | Invisible, Fine print, QR seal, Tiled | Pages are redrawn. Visible styles add a bottom margin. Links become static. Flatten forms and annotations first. |
| PNG, JPEG, HEIC, HEIF, WebP, TIFF, GIF, BMP | All four | Single-frame input becomes an sRGB PNG. A metadata tag and, where possible, subtle pixel changes carry the code. |
| DOCX | Invisible, Fine print | Bookmark and document properties, with optional footer text. Review pagination. |
| PPTX | Invisible, Fine print | A hidden or visible shape per slide and document properties. Check for overlap. |
| XLSX | Invisible, Fine print | A hidden defined name and document properties. Optional footers appear in print layout. |
| UTF-8 TXT, Markdown, RTF | Fine print, No label with layers | Fine print adds the code at the end. RTF is re-encoded. TXT can also produce a searchable print PDF. |

**QR seal** carries only the code. **Tiled** repeats the label across the content and includes a QR footer. Prefer these for screenshots and paper. **Invisible** avoids a visible label. Metadata stripping, format conversion, cropping, transcription and printing may defeat marks. Pixel changes may be perceptible. For unsupported formats, export an unprotected, flattened PDF first.

Files must be regular local files up to 64 MiB. Additional [format limits](docs/design.md#file-handling) apply. Removing an original keeps its issued copies. **Forget this copy** deletes its local record and stored bytes, which removes the recipient lookup. Previously exported files stay in place. **⌘R** refreshes the library and **⌘L** closes the open vault.

### Layered recovery

Turn on **Layered recovery** when you expect an excerpt, edited copy or screenshot. Check the first preview for the marks Sealtrail could read back. Each recipient gets a fresh pattern. With layers enabled, **Invisible** appears as **No label**. This omits the printed trace code and recipient name. Spacing changes, faint seals and the optional print margin can still be visible.

- **PDFs and images** get faint QR seals inside the content, positioned to avoid busy areas. They carry a random identifier. The footer remains independent. **Add a visible print margin** puts two black-and-white Aztec symbols in a new strip on the right. This widens the page or image.
- **Text, Word and PowerPoint** can carry patterns in inter-word spaces and character spacing. They can affect wrapping, search and accessibility. Use ordinary prose. Keep layers off for exact text, source code and layout-sensitive material.
- **Office files** also get a separate identifier in file properties and document structure. Spreadsheet cells and formulas stay intact. In Word, **Vary glyph widths** scales selected words to 98% or 102%. Check line and page breaks.
- **Approved wording** lets you supply alternatives for eligible words in TXT, Markdown or simple DOCX paragraphs. Review every use. Each copy changes half the distinct contexts, rounded down. Wording needs at least 48 matching contexts to identify a copy by itself. Keep it off for quotations, instructions and exact language.
- **Typeset a print PDF** converts plain TXT into up to five searchable pages with spacing, small glyph-width changes, page seals and a scan margin. It works with or without approved wording. The original stays in your vault.
- **Optional list shuffling** varies the first eligible TXT or Markdown bullet list. Use only for 20–512 interchangeable entries. Review the order before sharing. Keep it off for rankings, instructions and chronology.

![The sender reviews proposed changes in context before approving word pairs.](docs/wording.png)

If the copy cannot be verified, Sealtrail stops before saving it. Retyping, formatting cleanup or combining several copies can erase or mislead a trace. See [how the layers work, test results and limits](docs/layered-recovery.md).

## Command line

Use the same app bundle for both interfaces. With the app in Applications, set `tool=/Applications/Sealtrail.app/Contents/MacOS/Sealtrail`. For a source build, set `tool=./dist/sealtrail`.

Run `"$tool" demo` to try a trace without setup. The app issues a fictional inventory in memory, removes its bullets and normalizes spaces. Look for `listItems` in the match. The demo leaves your vault and Keychain untouched.

```sh
"$tool" --help
# On first use only, if you haven't already created a vault in the app
"$tool" init software
"$tool" keys
"$tool" add report.pdf
"$tool" list
mkdir -m 700 outgoing
"$tool" issue report.pdf --to "Harbor East" --to "Harbor West" --style qr --layered --out outgoing
"$tool" copies
"$tool" trace recovered.pdf
```

For a long text document, you can issue a copy with no printed code and check a recovered excerpt from standard input.

```sh
"$tool" issue memo.txt --to "Review group" --style hidden --layered --out outgoing
"$tool" trace - < excerpt.txt
# Only if the inventory order has no meaning
"$tool" issue kit.md --to "Field team" --layered --shuffle-list --out outgoing
```

For paper or text that might be retyped, choose the extra layers explicitly. For example, a UTF-8 `pairs.txt` containing `route | path` on one line authorizes that substitution wherever eligible. Supply the file only after confirming the alternative fits every eligible occurrence. You need at least two distinct contexts.

```sh
"$tool" issue report.pdf --to "Review group" --layered --print-margin --out outgoing
"$tool" issue trails.docx --to "Review group" --layered --glyph-widths --wording pairs.txt --out outgoing
"$tool" issue trails.txt --to "Review group" --layered --print-pdf --wording pairs.txt --out outgoing
```

See [how the layers performed with simulated scans, perspective distortion and OCR](docs/layered-recovery.md#printing-photography-and-ocr-simulations). Physical print and phone capture still need testing.

Use `init enclave` for Secure Enclave. For a provisioned PIV card, list compatible public key fingerprints with `tokens` and use `init piv FINGERPRINT`. The app never writes to a card slot. Hardware support depends on the key, driver and token policies.

- `issue` accepts a path or the document ID from `list`. Repeated imports of identical bytes reuse the stored original. Styles are `hidden`, `footer`, `qr` and `tiled`. Add `--named` to display the recipient on a visible mark.
- `trace --code CODE` looks up a full trace code (`ST-`), page seal (`SLV1-`), print margin (`SLP1-`) or Office identifier (`SLX1-`). `export CODE --out DIRECTORY` recovers a saved copy, including after an interrupted export. Use an existing directory. Files are never overwritten.
- Results use JSON Lines. Trace exits with `0` for one or more known matches, `2` for no known match and `1` for an error. Inspect `matches`, each `exact` flag, any `recovery` counts and `unknown` before drawing conclusions. The receipt describes issuance. The match describes evidence in the recovered file. Names and codes can appear in shell history, process arguments and output.

## Project

See the [research and test notes](docs/design.md), [release process and supply chain](RELEASE.md) and [MIT license](LICENSE). [Public issues](https://github.com/sbabicz-labs/seatrail/issues/new/choose) are the sole feedback channel. Use synthetic examples only. Read [the security guidance](SECURITY.md) before posting.
