// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "OpenPassword",
    platforms: [
        .macOS(.v14),
    ],
    dependencies: [
        // Signed auto-updates for the open-source macOS build (EdDSA-verified appcast).
        .package(url: "https://github.com/sparkle-project/Sparkle", from: "2.11.0"),
    ],
    targets: [
        .executableTarget(
            name: "OpenPassword",
            dependencies: [
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            path: "Sources/OpenPassword",
            resources: [
                .copy("Resources/Web"),
            ],
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ],
            linkerSettings: [
                // `swift build` puts Sparkle.framework next to the binary; the .app bundle
                // gets @executable_path/../Frameworks from Scripts/package_app.sh.
                .unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path"]),
            ]
        ),
        .executableTarget(
            name: "OpenPasswordCLI",
            path: "Sources/OpenPasswordCLI",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .testTarget(
            name: "OpenPasswordTests",
            dependencies: ["OpenPassword", "OpenPasswordBrowserHost"],
            path: "Tests/OpenPasswordTests",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .target(
            name: "OpenPasswordBridgeClient",
            path: "Sources/OpenPasswordBridgeClient",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        .executableTarget(
            name: "OpenPasswordBrowserHost",
            dependencies: ["OpenPasswordBridgeClient"],
            path: "Sources/OpenPasswordBrowserHost",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
        // macOS AutoFill credential provider. Scripts/package_app.sh wraps it as
        // Contents/PlugIns/OpenPassword AutoFill.appex (Info.plist, entitlements, profile).
        .executableTarget(
            name: "OpenPasswordAutoFill",
            dependencies: ["OpenPasswordBridgeClient"],
            path: "Sources/OpenPasswordAutoFill",
            swiftSettings: [
                .swiftLanguageMode(.v5),
                .unsafeFlags(["-application-extension"]),
            ],
            linkerSettings: [
                .unsafeFlags(["-Xlinker", "-e", "-Xlinker", "_NSExtensionMain", "-Xlinker", "-application_extension"]),
                .linkedFramework("AuthenticationServices"),
            ]
        ),
        .executableTarget(
            name: "OpenPasswordMCP",
            path: "Sources/OpenPasswordMCP",
            swiftSettings: [
                .swiftLanguageMode(.v5),
            ]
        ),
    ]
)
