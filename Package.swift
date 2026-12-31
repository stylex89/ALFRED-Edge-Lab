// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AlfredEdgeLab",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "EdgeLab", targets: ["EdgeApp"])],
    targets: [
        .target(name: "EdgeUSB"),
        .target(name: "EdgeMetrics"),
        .target(name: "EdgeCapture", dependencies: ["EdgeMetrics"]),
        .executableTarget(name: "EdgeApp", dependencies: ["EdgeUSB", "EdgeCapture", "EdgeMetrics"]),
        .testTarget(name: "EdgeAppTests", dependencies: ["EdgeApp", "EdgeCapture", "EdgeUSB"], path: "tests/EdgeAppTests"),
        .testTarget(name: "EdgeUSBTests", dependencies: ["EdgeUSB"], path: "tests/EdgeUSBTests"),
        .testTarget(name: "EdgeMetricsTests", dependencies: ["EdgeMetrics"], path: "tests/EdgeMetricsTests"),
        .testTarget(name: "EdgeCaptureTests", dependencies: ["EdgeCapture","EdgeMetrics"], path: "tests/EdgeCaptureTests")
    ]
)
