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
            dependencies: ["SwiftDrawDOM", "SwiftDrawWOFF"],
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
            // for Mutex, in the vendored FontCache
            dependencies: ["SwiftDrawDOM"],
            path: "WOFF/Sources",
            // as swift-woff2's own target: its font reader is a non-escapable span
            swiftSettings: .upcomingFeatures + [
                .enableExperimentalFeature("Lifetimes")
            ]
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
            name: "SwiftDrawTests",
            dependencies: ["SwiftDraw", "SwiftDrawWOFF"],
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
