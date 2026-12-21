// swift-tools-version:6.2

import PackageDescription

let package = Package(
    name: "SwiftDraw",
    platforms: [
        .macOS(.v10_15), .iOS(.v13), .tvOS(.v13), .watchOS(.v6), .visionOS(.v1),
    ],
    products: [
        .executable(name: "swiftdrawcli", targets: ["CommandLine"]),
        .library(
            name: "SwiftDraw",
            targets: ["SwiftDraw"]
        ),
    ],
    dependencies: [],
    targets: [
        .target(
            name: "SwiftDraw",
            dependencies: ["SwiftDrawDOM", "SwiftDrawWOFF", "SwiftDrawBezierPath"],
            path: "SwiftDraw/Sources",
            swiftSettings: .upcomingFeatures,
            linkerSettings: [.linkedLibrary("z", .when(platforms: [.android]))]
        ),
        .target(
            name: "SwiftDrawDOM",
            dependencies: [],
            path: "DOM/Sources"
        ),
        .target(
            name: "SwiftDrawWOFF",
            dependencies: [
                // for Mutex, in the vendored FontCache
                "SwiftDrawDOM",
                // to decode WOFF and WOFF2 where there is no Compression framework
                .target(name: "CZlib", condition: .when(platforms: [.linux])),
                .target(name: "CBrotli", condition: .when(platforms: [.linux])),
            ],
            path: "WOFF/Sources",
            // as swift-woff2's own target: its font reader is a non-escapable span
            swiftSettings: .upcomingFeatures + [
                .enableExperimentalFeature("Lifetimes")
            ]
        ),
        .systemLibrary(
            name: "CZlib",
            path: "WOFF/CZlib",
            providers: [.apt(["zlib1g-dev"])]
        ),
        .systemLibrary(
            name: "CBrotli",
            path: "WOFF/CBrotli",
            pkgConfig: "libbrotlidec",
            providers: [.apt(["libbrotli-dev"])]
        ),
        .target(
            name: "SwiftDrawBezierPath",
            dependencies: [],
            path: "BezierPath/Sources",
            swiftSettings: .upcomingFeatures + .bezierPath
        ),
        .executableTarget(
            name: "CommandLine",
            dependencies: ["SwiftDraw"],
            path: "CommandLine",
            swiftSettings: .upcomingFeatures
        ),
        .testTarget(
            name: "SwiftDrawDOMTests",
            dependencies: ["SwiftDrawDOM"],
            path: "DOM/Tests",
            resources: [
                .copy("Test.bundle")
            ],
            swiftSettings: .upcomingFeatures
        ),
        .testTarget(
            name: "SwiftDrawBezierPathTests",
            dependencies: ["SwiftDrawBezierPath"],
            path: "BezierPath/Tests",
            swiftSettings: .upcomingFeatures + .bezierPath
        ),
        .testTarget(
            name: "SwiftDrawTests",
            dependencies: ["SwiftDraw", "SwiftDrawWOFF", "SwiftDrawBezierPath"],
            path: "SwiftDraw/Tests",
            resources: [
                .copy("Test.bundle")
            ],
            swiftSettings: .upcomingFeatures
        ),
    ]
)

extension Array where Element == SwiftSetting {

    static var upcomingFeatures: [SwiftSetting] {
        [
            .enableUpcomingFeature("ExistentialAny"),
            .enableUpcomingFeature("InternalImportsByDefault"),
            .enableUpcomingFeature("MemberImportVisibility"),
            .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
            .enableUpcomingFeature("InferIsolatedConformances"),
            .enableUpcomingFeature("ImmutableWeakCaptures"),
            .swiftLanguageMode(.v6),
        ]
    }
}

extension Array where Element == SwiftSetting {

    /// SwiftDrawBezierPath is vendored from swift-bezier-path, which needs Swift 6.4 and the OS releases of
    /// 2026: shims in `BezierPath/Sources/Compatibility` stand in for what is newer than SwiftDraw supports.
    static var bezierPath: [SwiftSetting] {
        var settings: [SwiftSetting] = [
            .enableExperimentalFeature("Lifetimes")
        ]
        #if compiler(>=6.4)
        settings.append(.strictMemorySafety())
        #endif
        return settings
    }
}
