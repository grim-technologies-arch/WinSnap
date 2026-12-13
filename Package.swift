// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "WinSnap",
    platforms: [
        .macOS(.v14)
    ],
    products: [
        .executable(name: "WinSnap", targets: ["WinSnap"])
    ],
    targets: [
        .executableTarget(
            name: "WinSnap",
            path: "Sources/WinSnap",
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("SwiftUI"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("CoreGraphics"),
                .linkedFramework("Carbon"),
                .linkedFramework("ScreenCaptureKit"),
                .linkedFramework("ServiceManagement")
            ]
        )
    ]
)
