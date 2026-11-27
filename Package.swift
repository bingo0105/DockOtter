// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DockOtter",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .executable(
            name: "DockOtter",
            targets: ["DockOtter"]
        )
    ],
    targets: [
        .executableTarget(
            name: "DockOtter",
            path: "Sources/DockOtter",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
