# Release process

Use SemVer tags `vMAJOR.MINOR.PATCH`. Cut a patch for a fix, a minor release for compatible features, and a major release for breaking behavior or incompatible vault formats. Ship on demand after the checks below. Never move a published tag or replace a published asset. Correct mistakes in a new version with recovery instructions for affected users.

## What is pinned

The app has no third-party Swift packages, binary targets, plugins or bundled libraries. It uses the macOS SDK and system libraries, including SQLite and libarchive. [Policy checks](scripts/policy.sh) reject new package resolution, external action references, containers and build downloads. GitHub also enforces full action SHAs. CI and drafts fetch the public commit without storing credentials.

[Namespace](https://namespace.so/docs/solutions/github-actions) runs Mac builds on `nscloud-macos-goldengate-arm64-4x7`. Policy and source inventory jobs use `nscloud-ubuntu-24.04-amd64-1x2`. Workflows have read-only or empty permissions by default. Draft creation and attaching the source SBOM have job-scoped write permission. No workflow publishes a release.

- Select [Xcode 27.1](https://developer.apple.com/news/releases/release-20261015a/) build `27A9275`. The policy checks Apple's compiler signature, exact build and reviewed Swift compiler SHA-256 for each build environment. OS tools and runner images are part of the trusted platform. Their contents can change.
- The [source inventory helper](.agents/skills/secure-changes/scripts/sbom.py) verifies the platform archive of [Syft 1.58.0](https://github.com/anchore/syft/releases/tag/v1.58.0) by SHA-256 before use. It runs separately from the application build.
- Before adding or updating any dependency, check the upstream owner, archived bytes or full commit, release date and transitive tree. Wait at least seven full days after publication. Record exact pins, hashes and dates, update the checks and inventories, then test with resolution frozen. Reject unknown dates or provenance.

## 1. Check the release commit

Update both bundle versions in `Resources/Info.plist` and review upgrade, compatibility and security notes. Test, check for secrets, inspect the staged diff and run `git diff --cached --check` before committing. Run `make release` in a clean checkout. It checks policy, runs tests with warnings as errors, repeats the two OCR tests with a constrained Swift worker pool, builds both slices and verifies the app, ZIP and platform inventory. Confirm the account, remote and full commit before pushing.

Wait for **CI** on that exact `main` commit and verify any other checks. Confirm [immutable releases](https://docs.github.com/en/code-security/concepts/supply-chain-security/immutable-releases) are enabled. Stop if the target is ambiguous, a check fails, or the release or tag already exists.

```sh
repo=sbabicz-labs/seatrail
sha=$(git rev-parse HEAD)
version=$(plutil -extract CFBundleShortVersionString raw Resources/Info.plist)
tag="v$version"
gh api "repos/$repo/immutable-releases" --jq .enabled
gh api "repos/$repo/commits/main" --jq .sha
gh run list -R "$repo" --commit "$sha"
```

## 2. Complete the draft

Run `gh workflow run draft.yml -R "$repo" --ref main`. Wait for **Draft release**. Confirm the target is the full release SHA, still at the tip of `main`. Run **Release SBOM** on the same commit using the numeric draft ID.

```sh
id=$(gh api "repos/$repo/releases" --jq ".[] | select(.draft and .tag_name == \"$tag\" and .target_commitish == \"$sha\") | .id")
test -n "$id" && gh workflow run release-sbom.yml -R "$repo" --ref main -f "draft_id=$id"
```

After that workflow succeeds, download the draft into a fresh, private directory. The two [CycloneDX 1.6](https://cyclonedx.org/schema/bom-1.6.schema.json) inventories are complementary.

| Asset | Review |
| --- | --- |
| `Sealtrail-VERSION-macOS-universal.zip` | Extract in a fresh folder. Check `codesign --verify --strict --all-architectures`, `lipo -archs`, `--version` and a synthetic issue and trace. |
| `Sealtrail-VERSION.cdx.json` | Check commit, ZIP hash, every bundled file, both slices' direct OS load commands and compiler pin. Linker versions are SDK information. |
| `source.cdx.json` | Check commit, owner/repository, tag and inventory against source manifests. A source scan may find no packages. |
| `SHA256SUMS` | Generate from the other three final files. Compare all four SHA-256 values against GitHub's stored asset digests. |

```sh
review=$(mktemp -d)
gh release download "$tag" -R "$repo" --dir "$review"
(
  cd "$review" || exit 1
  shasum -a 256 "Sealtrail-$version-macOS-universal.zip" "Sealtrail-$version.cdx.json" source.cdx.json > SHA256SUMS &&
    shasum -a 256 -c SHA256SUMS &&
    gh release upload "$tag" SHA256SUMS -R "$repo"
)
```

Check the workflow logs against the downloaded digests. Review both inventories against the schema. Inspect all assets for sensitive data and unexpected content. Add notes with the commit, build link, compatibility, installation, verification, signing status and known limitations.

## 3. Publish and verify

Only after review and authorization, confirm the repository still enforces immutability, the draft targets the intended full SHA, all four assets match, and any pre-existing tag resolves to the same commit. Publish the reviewed draft manually.

Confirm GitHub reports `immutable: true`, the tag resolves to the expected commit and **Release SBOM** succeeds on the published release. Follow the [GitHub verification guidance](https://docs.github.com/en/code-security/how-tos/secure-your-supply-chain/secure-your-dependencies/verify-release-integrity). Download into a fresh folder, verify the release and every asset using the [install commands](README.md#install), then update the public install instructions with the exact version and ZIP digest.
