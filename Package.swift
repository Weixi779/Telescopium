// swift-tools-version: 6.2
// The swift-tools-version declares the minimum version of Swift required to build this package.

import CompilerPluginSupport
import PackageDescription

let package = Package(
    name: "Telescopium",
    platforms: [
        .iOS(.v16),
        .macOS(.v13),
        .tvOS(.v16),
        .watchOS(.v9),
    ],
    products: [
        // Products define the executables and libraries a package produces, making them visible to other packages.
        .library(
            name: "Telescopium",
            targets: ["Telescopium"],
        ),
        .library(
            name: "TelescopiumIntegrations",
            targets: ["TelescopiumIntegrations"],
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/swiftlang/swift-syntax.git", "602.0.0"..<"605.0.0"),
    ],
    targets: [
        // Targets are the basic building blocks of a package, defining a module or a test suite.
        // Targets can depend on other targets in this package and products from dependencies.
        .target(
            name: "Telescopium",
            dependencies: ["TelescopiumMacros"],
        ),
        .macro(
            name: "TelescopiumMacros",
            dependencies: [
                .product(name: "SwiftCompilerPlugin", package: "swift-syntax"),
                .product(name: "SwiftSyntaxMacros", package: "swift-syntax"),
            ],
        ),
        .target(
            name: "TelescopiumIntegrations",
            dependencies: ["Telescopium"],
            path: "Sources/Integrations",
        ),
        .testTarget(
            name: "TelescopiumTests",
            dependencies: ["Telescopium"],
        ),
        .testTarget(
            name: "TelescopiumIntegrationsTests",
            dependencies: ["Telescopium", "TelescopiumIntegrations"],
            swiftSettings: [.enableUpcomingFeature("MemberImportVisibility")],
        ),
    ],
)
