// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Sealtrail",
    platforms: [.macOS(.v26)],
    targets: [
        .systemLibrary(name: "CArchive"),
        .executableTarget(name: "Sealtrail", dependencies: ["CArchive"]),
        .testTarget(name: "SealtrailTests", dependencies: ["Sealtrail"]),
    ]
)
