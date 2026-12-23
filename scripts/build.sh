#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:-dist}
app="$out/Sealtrail.app"
contents="$app/Contents"
bin="$contents/MacOS/Sealtrail"
temp=$(mktemp -d)
trap 'rm -rf "$temp"' EXIT

for arch in arm64 x86_64; do
  xcrun swiftc -swift-version 6 -warnings-as-errors -O -whole-module-optimization -target "$arch-apple-macos26.0" \
    -module-name Sealtrail -I Sources/CArchive -Xlinker -x Sources/Sealtrail/*.swift -o "$temp/$arch"
done
mkdir -p "$contents/MacOS" "$contents/Resources"
xcrun lipo -create "$temp/arm64" "$temp/x86_64" -output "$bin"
cp Resources/Info.plist "$contents/"
cp Resources/Sealtrail.icns "$contents/Resources/"
codesign --force --sign - --options runtime --timestamp=none "$app"
codesign --verify --strict --all-architectures "$app"
test "$(xcrun lipo -archs "$bin" | tr ' ' '\n' | sort | xargs)" = "arm64 x86_64"
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
test "$("$bin" --version)" = "$version"
"$bin" --help | grep -q 'trace FILE'
ln -sfn Sealtrail.app/Contents/MacOS/Sealtrail "$out/sealtrail"
test "$("$out/sealtrail" --version)" = "$version"
