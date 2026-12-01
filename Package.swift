// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Unaru",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "unaru", targets: ["Unaru"])],
    dependencies: [
        .package(url: "https://github.com/apple/swift-argument-parser.git", from: "1.6.0"),
        .package(url: "https://github.com/ankitgoyalio/swiftkiteconnect.git", exact: "0.1.0"),
    ],
    targets: [
        .executableTarget(
            name: "Unaru",
            dependencies: [
                .product(name: "ArgumentParser", package: "swift-argument-parser"),
                .product(name: "KiteConnect", package: "swiftkiteconnect"),
            ],
            resources: [.copy("Auth/Setup/kite-setup.sh")]
        ),
        .testTarget(name: "UnaruTests", dependencies: ["Unaru"]),
    ]
)
