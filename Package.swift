// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Tuck",
    platforms: [.macOS(.v13)],
    targets: [
        .executableTarget(
            name: "Tuck",
            path: "Sources/Tuck",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("Carbon"),
                .linkedFramework("QuickLookThumbnailing"),
                .linkedFramework("ServiceManagement"),
            ]
        ),
        .testTarget(
            name: "TuckTests",
            dependencies: ["Tuck"],
            path: "Tests/TuckTests"
        ),
    ]
)
