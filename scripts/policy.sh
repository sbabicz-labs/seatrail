#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

# Apple's Xcode 27.1 (27A9275), released 2026-10-15. Reject unreviewed compiler changes.
compiler=$(xcrun --find swiftc)
codesign --verify --strict '-R=anchor apple' "$compiler"
test "$(xcodebuild -version | tail -1)" = 'Build version 27A9275'
expected=c90fc92073e78cd2b3c65efcacf65acfaf4290b02f7a9d301853563b85f4a993
if [[ ${GITHUB_ACTIONS:-} == true ]]; then
  expected=d54d5ca10dc4fcb4d29cab20630e176747659074f7bebe2f4c1dfc5cf45dd59e
fi
printf '%s  %s\n' "$expected" "$compiler" | shasum -a 256 -c -
test "$(date -u +%s)" -ge "$(( $(date -ju -f '%Y-%m-%d %T' '2026-10-15 23:59:59' +%s) + 7*86400 ))"

# There is nothing to resolve. A dependency requires a reviewed SHA, upstream release date and SBOM change first.
test ! -e Package.resolved
xcrun swift package dump-package | jq -e '.dependencies == [] and all(.targets[]; .type != "binary" and .type != "plugin")' >/dev/null
# These two organization workflows are identical to the approved security policy.
shasum -a 256 -c - <<'EOF'
fe6a277ae7b2cd443d093ac87ae6a7b1825ade29799cb979b4367610b7700dbf  .github/workflows/agent-security.yml
9c01108d3040cdf94d1930af61a0b720e34e4c1b226d7e3a768d963c4a050d74  .github/workflows/release-sbom.yml
7d4b407a0c73d037d1b9d983fc0c78383ee64d5406d8acbb147515e5f26ce7c7  .agents/skills/secure-changes/SKILL.md
255af398df7bbd36d4780825b2a32674b21cd3fe050b352229e2f94c113fb320  .agents/skills/secure-changes/scripts/sbom.py
EOF
# Syft 1.58.0 published 2026-12-16 19:39:57 UTC. Its archives are pinned by the source SBOM helper.
test "$(date -u +%s)" -ge "$(( $(date -ju -f '%Y-%m-%d %T' '2026-12-16 19:39:57' +%s) + 7*86400 ))"
if grep -ERn '^[[:space:]-]*(uses|container|services|issue(s|_comment)?):' .github/workflows; then
  echo "External actions, containers and untrusted triggers require policy review." >&2
  exit 1
fi
if grep -ERh '^[[:space:]]*runs-on:' .github/workflows | grep -vE '^ +runs-on: nscloud-(macos-goldengate-arm64-4x7|ubuntu-24.04-amd64-1x2)$'; then
  echo "Expected a supported Namespace runner." >&2
  exit 1
fi
if grep -Ewn 'curl|wget|brew|pip|pip3|npm|npx|cargo|docker|gem|uv' .github/workflows/{ci,draft}.yml scripts/{build,release}.sh scripts/sbom.py; then
  echo "Build downloads or installs require policy review." >&2
  exit 1
fi
echo "Policy passed. No third-party packages or actions."
