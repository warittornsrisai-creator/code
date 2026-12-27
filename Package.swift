// swift-tools-version:5.9
// ใช้รันเทสต์ของตัวอ่านสลิปเท่านั้น (swift test) ตัวแอปเปิดจาก SlipMonth.xcodeproj
import PackageDescription

let package = Package(
    name: "SlipCore",
    platforms: [.macOS(.v14), .iOS(.v17)],
    targets: [
        .target(name: "SlipCore", path: "Shared"),
        .testTarget(name: "SlipCoreTests", dependencies: ["SlipCore"], path: "Tests/SlipCoreTests"),
    ]
)
