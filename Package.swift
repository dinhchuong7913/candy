// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "Candy",
    platforms: [.macOS(.v13)],
    targets: [
        // Lõi xử lý tiếng Việt: thuần Swift, không phụ thuộc AppKit (test được ở mọi nơi).
        .target(name: "VNEngine", path: "Sources/VNEngine"),
        // Bộ test tự chạy: `swift run EngineSelfTest`
        .executableTarget(name: "EngineSelfTest", dependencies: ["VNEngine"], path: "Sources/EngineSelfTest"),
        // Ứng dụng menu bar.
        .executableTarget(name: "Candy", dependencies: ["VNEngine"], path: "Sources/Candy"),
    ]
)
