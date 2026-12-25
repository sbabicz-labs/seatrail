# Security and privacy

The supported line is the current stable release for macOS 26 and later. Apply macOS security updates. The application relies on the system's cryptography, document parsers and image decoders.

## Reporting a concern

[Open a public issue](https://github.com/sbabicz-labs/seatrail/issues/new/choose) with the affected version, format and a high-level description of the impact. All feedback is public. Omit exploit details, live examples, documents, recipient information, trace codes, paths, keys, certificates, screenshots of real data and vault files. If details cannot safely be shared in public, leave them out. This project has no private reporting channel.

## What a match establishes

Sealtrail records the assignment you enter. It does not verify a recipient's identity or observe delivery, opening, copying or forwarding. A receipt can exist even if export or delivery failed. The issuer can generate an additional copy or enter any label and time on their Mac.

- An **exact match** links the bytes to a signed local record through SHA-256. Anyone with access to those bytes could have disclosed them.
- A **code match** links a public identifier to a record. A third party can remove, transplant or combine marks. A photographed page or extracted code alone is weak evidence.
- A **layered match** links a pattern or identifier to the signed observations for a copy. Patterns can be lost, imitated, moved or mixed. A signal count measures agreement between positions. It says nothing about intent. Check [the thresholds and limitations](docs/layered-recovery.md).
- A **negative result** does not show that a file was never issued. Another vault, a forgotten record or a transformation may explain it.

Keep the recovered bytes unchanged and record how and when you obtained them. Compare the original, the issued copy, distribution logs and access history before taking action. Treat contradictions as unresolved. Never use a trace on its own to accuse a person.

## Storage and recovery

The app and CLI use `~/Library/Application Support/Sealtrail/library.sqlite3`. Sealtrail creates its directory with mode `0700` and the file with `0600`. A per-vault AES-256-GCM key protects document data, key records and metadata in separate authenticated fields. Associated data binds each field to its type and keyed row identifier. SQLite can still reveal schema, row kinds, counts, approximate sizes and a random identifier that locates the Keychain item.

The master key lives in a non-synchronizing login Keychain item. In Secure Enclave mode, the post-quantum private keys are device-bound. In PIV mode, a compatible existing token key protects the master key and must be present at unlock. Keep the original key, its certificate and required PIN. The card's access and touch policies apply. Removing it does not close an already unlocked vault.

- **Before relying on a vault**, test marking, locking, reopening and tracing with a disposable document. Keep the source originals and an independent, protected distribution log according to your retention policy.
- Protect the Mac account, its Keychain, encrypted backups and any token. A copy of SQLite by itself cannot restore access. There is no cloud recovery, escrow, automatic rotation or supported migration between protection modes. Never delete the Keychain item to resolve a prompt.
- **⌘L** closes the app's workspace and releases the vault. The login Keychain may remain unlocked. Lock the Mac when leaving it unattended. Rebuilds or upgrades can prompt for Keychain access again. Verify the binary before granting it.
- Treat exports as plaintext. The share sheet sends a file only through the service you choose. Avoid shared or synchronized folders unless intended. Keep names out of visible marks and CLI arguments when possible. File metadata, print previews, terminal output, other apps and clipboard history may expose sensitive data.
- Layered recovery can change wrapping, exact search, accessibility and layout. The list option changes the sequence of whole bullet items. Restrict it to explicitly unordered items. **Trace copied text** reads the clipboard only when selected and does not save the pasted passage in the vault.
- **Approved wording** changes the document. Review every eligible use. Keep this option off for legal language, medical or safety instructions, quotations, identifiers and material that must remain verbatim. The CLI treats the supplied rules file as approval. Protect that plaintext file. The encrypted record includes digests of short word sequences that could be guessed if disclosed.
- **Print PDF** reflows the memo. Print margins widen the output and carry a visible, copy-specific identifier. Test the recipient's reader, paper size and print settings before distribution.
- Removing a document leaves its issued records intact. Forgetting an issued copy removes its local mapping and stored copy. Neither operation recalls an export or securely erases backups.

## Trust boundaries

A process with access to an unlocked vault, an attacker controlling the Mac or a dishonest issuer can undermine the records. Signatures authenticate the issuer's recorded claim. They do not provide a trusted timestamp, independent identity attestation or protection against deletion and rollback of the whole library. No independent security audit or regulatory validation is claimed.

Treat recovered documents as untrusted. Work with a copy on a patched, isolated Mac for suspicious inputs. [File checks](docs/design.md#file-handling) limit what the app processes. It is not a malware scanner or redaction tool. Office links, comments, tracked changes, hidden content and formulas may remain. Review the result in a suitable viewer before sharing.

The distributed app uses ad-hoc signing. Verify the [GitHub release attestation, checksums and inventories](README.md#install). These checks cover different properties from [Apple Developer ID signing and notarization](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution).
