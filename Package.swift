// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "DockOtter",
    platforms: [
        .macOS(.v13)
    ],
    products: [
        .library(name: "DockOtterCore", targets: ["DockOtterCore"]),
        .executable(name: "DockOtter", targets: ["DockOtter"])
    ],
    targets: [
        .target(
            name: "DockOtterCore",
            path: "Sources/DockOtterCore"
        ),
        .executableTarget(
            name: "DockOtter",
            dependencies: ["DockOtterCore"],
            path: "Sources/DockOtter",
            linkerSettings: [
                .linkedFramework("Carbon"),
                .linkedFramework("AppKit"),
                .linkedFramework("ServiceManagement")
            ]
        ),
        .testTarget(
            name: "DockOtterTests",
            dependencies: ["DockOtterCore"],
            path: "Tests/DockOtterTests"
        )
    ]
)
