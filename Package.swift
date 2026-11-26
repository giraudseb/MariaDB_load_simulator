// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "LoadSimulator",
    platforms: [.macOS(.v14)],
    dependencies: [
        .package(url: "https://github.com/vapor/mysql-nio.git", from: "1.7.0"),
        .package(url: "https://github.com/apple/swift-nio.git", from: "2.60.0")
    ],
    targets: [
        .executableTarget(
            name: "LoadSimulator",
            dependencies: [
                .product(name: "MySQLNIO", package: "mysql-nio"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio")
            ],
            resources: [.copy("Resources")]
        )
    ]
)
