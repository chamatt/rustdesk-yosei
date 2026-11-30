// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "YoseiDeskHelper",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "yoseidesk-helper", targets: ["YoseiDeskHelper"]),
    ],
    targets: [
        .target(
            name: "CGVirtualDisplayBridge",
            path: "Sources/CGVirtualDisplayBridge",
            publicHeadersPath: "include",
            linkerSettings: [
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Foundation"),
            ]
        ),
        .executableTarget(
            name: "YoseiDeskHelper",
            dependencies: ["CGVirtualDisplayBridge"],
            path: "Sources/YoseiDeskHelper",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Network"),
                .linkedFramework("Foundation"),
            ]
        ),
    ]
)
