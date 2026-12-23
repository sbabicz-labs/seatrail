"""CycloneDX 1.6 inventory of both slices and the exact macOS distribution ZIP."""
import hashlib
import json
from pathlib import Path
import re
import subprocess
import sys
from zipfile import ZipFile

REPO = "https://github.com/sbabicz-labs/seatrail"


def run(*command):
    return subprocess.check_output(command, text=True).strip()


def hashes(data):
    return [{"alg": "SHA-256", "content": hashlib.sha256(data).hexdigest()}]


def libraries(binary):
    linked = {}
    for arch in ("arm64", "x86_64"):
        for row in run("xcrun", "otool", "-arch", arch, "-L", binary).splitlines()[1:]:
            match = re.fullmatch(r"\s*(\S+) \(compatibility version ([\d.]+), current version ([\d.]+)(, weak)?\)", row)
            if not match or not match[1].startswith(("/usr/lib/", "/System/Library/Frameworks/")):
                raise SystemExit("Review unsupported load command before publishing")
            path, compat, current, weak = match.groups()
            linked.setdefault((path, compat, current, weak), []).append(arch)
    for (path, compat, current, weak), architectures in sorted(linked.items()):
        yield {
            "bom-ref": "macos:" + path + ":" + ",".join(architectures),
            "name": Path(path).name, "type": "framework" if ".framework/" in path else "library",
            "supplier": {"name": "Apple Inc."}, "scope": "optional" if weak else "required",
            "properties": [{"name": "macos:" + key, "value": value} for key, value in {
                "path": path, "linker_compatibility": compat, "linker_current": current,
                "architectures": ",".join(architectures)}.items()],
        }


def inventory(archive):
    commit = run("git", "rev-parse", "HEAD")
    binary = archive.parent / "Sealtrail.app/Contents/MacOS/Sealtrail"
    version = run(binary, "--version")
    if not re.fullmatch(r"\d+\.\d+\.\d+", version) or archive.name != f"Sealtrail-{version}-macOS-universal.zip":
        raise SystemExit("Invalid version or archive name")
    components = list(libraries(binary))
    if not components:
        raise SystemExit("Missing macOS load commands")
    with ZipFile(archive) as bundle:
        names = sorted(name for name in bundle.namelist() if not name.endswith("/"))
        expected = ["Info.plist", "MacOS/Sealtrail", "Resources/Sealtrail.icns", "_CodeSignature/CodeResources"]
        if names != ["Sealtrail.app/Contents/" + item for item in expected]:
            raise SystemExit("Review unexpected bundle contents")
        for name in names:
            body = bundle.read(name)
            if body != (archive.parent / name).read_bytes():
                raise SystemExit("Archive does not match local bundle")
            components.append({"type": "file", "name": name, "bom-ref": "file:" + name, "hashes": hashes(body)})
    digest = hashes(archive.read_bytes())
    component = {
        "bom-ref": "urn:sha256:" + digest[0]["content"], "type": "application",
        "name": "seatrail", "version": version, "hashes": digest,
        "description": "Sealtrail for macOS. The root hash covers the universal release ZIP.",
        "supplier": {"name": "sbabicz-labs", "url": ["https://github.com/sbabicz-labs"]},
        "licenses": [{"license": {"id": "MIT"}}],
        "externalReferences": [{"type": "vcs", "url": REPO + "/commit/" + commit},
            {"type": "distribution", "url": f"{REPO}/releases/download/v{version}/{archive.name}"}],
        "properties": [{"name": "git:commit", "value": commit},
            {"name": "apple:architectures", "value": "arm64,x86_64"},
            {"name": "apple:xcode", "value": run("xcodebuild", "-version").replace("\n", " ")},
            {"name": "apple:swiftc:sha256", "value": hashes(Path(run("xcrun", "--find", "swiftc")).read_bytes())[0]["content"]}],
    }
    return {
        "$schema": "http://cyclonedx.org/schema/bom-1.6.schema.json", "bomFormat": "CycloneDX",
        "specVersion": "1.6", "version": 1,
        "metadata": {"component": component, "properties": [{"name": "sealtrail:scope",
            "value": "All bundle files and direct OS load commands. Linker versions describe the SDK. Transitive OS dependencies are outside this inventory."}]},
        "components": components, "dependencies": [{"ref": component["bom-ref"],
            "dependsOn": [c["bom-ref"] for c in components]}],
        "compositions": [{"aggregate": "incomplete", "assemblies": [component["bom-ref"]]}],
    }


if __name__ == "__main__":
    print(json.dumps(inventory(Path(sys.argv[1])), indent=2, sort_keys=True))
