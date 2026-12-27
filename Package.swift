// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "MacSysinfo",
    platforms: [
        .macOS(.v13)
    ],
    targets: [
        .target(
            name: "CSMC",
            path: "Sources/CSMC",
            publicHeadersPath: "include"
        ),
        .target(
            name: "MonitorCore",
            dependencies: ["CSMC"],
            path: "Sources/MonitorCore"
        ),
        .executableTarget(
            name: "MacSysinfo",
            dependencies: ["MonitorCore"],
            path: "Sources/MacSysinfo"
        ),
        .testTarget(
            name: "MonitorCoreTests",
            dependencies: ["MonitorCore"],
            path: "Tests/MonitorCoreTests"
        )
    ]
)
