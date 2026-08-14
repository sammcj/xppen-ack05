// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "xppen",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "ack05d", targets: ["ack05d"]),
        .executable(name: "ACK05Mapper", targets: ["ACK05Mapper"]),
        .library(name: "ACK05Core", targets: ["ACK05Core"]),
    ],
    targets: [
        .target(
            name: "ACK05Core",
            path: "Sources/ACK05Core",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "ack05d",
            dependencies: ["ACK05Core"],
            path: "Sources/ack05d",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .executableTarget(
            name: "ACK05Mapper",
            dependencies: ["ACK05Core"],
            path: "Sources/ACK05Mapper",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
        .testTarget(
            name: "ACK05CoreTests",
            dependencies: ["ACK05Core"],
            path: "Tests/ACK05CoreTests",
            swiftSettings: [.swiftLanguageMode(.v6)]
        ),
    ]
)
