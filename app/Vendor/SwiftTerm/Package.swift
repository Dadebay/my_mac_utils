// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SwiftTerm",
    platforms: [.macOS(.v11)],
    products: [.library(name: "SwiftTerm", targets: ["SwiftTerm"])],
    targets: [
        .target(
            name: "SwiftTerm",
            path: "Sources/SwiftTerm",
            // GlassDo uses SwiftTerm's CoreGraphics renderer. The optional
            // Metal shader would require Xcode's separate Metal Toolchain.
            exclude: ["Mac/README.md", "Apple/Metal/Shaders.metal"]
        )
    ],
    swiftLanguageVersions: [.v5]
)
