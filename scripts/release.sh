#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
test -z "$(git status --porcelain)" || { echo "Use a clean checkout." >&2; exit 1; }
scripts/policy.sh
xcrun swift test -Xswiftc -warnings-as-errors
# Recheck synchronous Vision requests while Swift has a single cooperative worker.
LIBDISPATCH_COOPERATIVE_POOL_STRICT=1 xcrun swift test --skip-build --filter 'listFromScreenshot|traceScannedWording'
scripts/build.sh
version=$(dist/sealtrail --version)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || exit 1
zip="Sealtrail-$version-macOS-universal.zip"
bom="Sealtrail-$version.cdx.json"
ditto -c -k --keepParent --norsrc --noextattr --noacl dist/Sealtrail.app "dist/$zip"
/usr/bin/python3 -I scripts/sbom.py "dist/$zip" > "dist/$bom"
jq -e --arg sha "$(git rev-parse HEAD)" --arg hash "$(shasum -a 256 "dist/$zip" | cut -d' ' -f1)" '
  .bomFormat == "CycloneDX" and .specVersion == "1.6" and
  .metadata.component.hashes[0].content == $hash and
  any(.metadata.component.properties[]; .name == "git:commit" and .value == $sha) and
  any(.components[]; .name == "CryptoKit") and any(.components[]; .name | startswith("libsqlite3")) and
  .dependencies[0].dependsOn == [.components[]."bom-ref"]' "dist/$bom" >/dev/null
(cd dist && shasum -a 256 "$zip" "$bom" > SHA256SUMS && shasum -a 256 -c SHA256SUMS && cat SHA256SUMS)
test -z "$(git status --porcelain)"
