// swift-tools-version: 5.9
import PackageDescription

// The frontend build (Resources/dist) and the app icon are not SPM resources:
// scripts/build-swift-app.sh places them next to the executable or inside the
// .app bundle. Declaring them as resources would make SPM generate a
// Bundle.module accessor that embeds the absolute build path in the binary.
let package = Package(
    name: "HuntingMapGenerator",
    platforms: [.macOS(.v12)],
    targets: [
        .executableTarget(
            name: "HuntingMapGenerator",
            path: "Sources/HuntingMapGenerator",
            exclude: ["Resources"]
        )
    ]
)
