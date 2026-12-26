// swift-tools-version:6.2

// Private, macOS-only dev tool: renders an SVG to a PNG the way SwiftDraw's SwiftUI views draw it, an
// `SVGView` drawn by `ImageRenderer`. swiftdraw-diff runs it in place of swiftdrawcli with --canvas, to
// score the SwiftUI path (its Canvas, and the filters SwiftUI applies) against WebKit and resvg.
//
//   swift build -c release --package-path Tools/canvas-render
//   Tools/canvas-render/.build/release/canvas-render in.svg out.png --size 64x64 --scale 2
//
// It uses SwiftDraw's public API only, so swiftdraw-diff can build it against any SwiftDraw revision:
// SWIFTDRAW_PATH names that revision's checkout (default: this one).

import Foundation
import PackageDescription

let swiftDraw = ProcessInfo.processInfo.environment["SWIFTDRAW_PATH"] ?? "../.."

let package = Package(
    name: "canvas-render",
    platforms: [.macOS(.v26)],
    products: [
        .executable(name: "canvas-render", targets: ["canvas-render"])
    ],
    dependencies: [
        .package(name: "SwiftDraw", path: swiftDraw)
    ],
    targets: [
        .executableTarget(
            name: "canvas-render",
            dependencies: [
                .product(name: "SwiftDraw", package: "SwiftDraw")
            ],
            swiftSettings: [.swiftLanguageMode(.v6)]
        )
    ]
)
