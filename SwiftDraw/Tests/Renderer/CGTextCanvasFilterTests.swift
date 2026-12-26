//
//  CGTextCanvasFilterTests.swift
//  SwiftDraw
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/SwiftDraw
//
//  This software is provided 'as-is', without any express or implied
//  warranty.  In no event will the authors be held liable for any damages
//  arising from the use of this software.
//
//  Permission is granted to anyone to use this software for any purpose,
//  including commercial applications, and to alter it and redistribute it
//  freely, subject to the following restrictions:
//
//  1. The origin of this software must not be misrepresented; you must not
//  claim that you wrote the original software. If you use this software
//  in a product, an acknowledgment in the product documentation would be
//  appreciated but is not required.
//
//  2. Altered source versions must be plainly marked as such, and must not be
//  misrepresented as being the original software.
//
//  3. This notice may not be removed or altered from any source distribution.
//

import Foundation
@testable import SwiftDraw
import Testing

/// Generated SwiftUI code, whose Canvas applies the filters that map unless `SVG.Options.softwareFilters`.
struct CGTextCanvasFilterTests {

    static let blurred = #"""
        <svg width="100" height="100" xmlns="http://www.w3.org/2000/svg">
            <filter id="blur"><feGaussianBlur stdDeviation="2" /></filter>
            <rect x="10" y="10" width="20" height="20" fill="red" filter="url(#blur)" />
            <rect x="50" y="50" width="20" height="20" fill="black" />
        </svg>
        """#

    static func lines(
        _ xml: String,
        options: SVG.Options,
        api: CGTextRenderer.API = .swiftUI
    ) throws -> [String] {
        try CGTextRenderer.render(data: Data(xml.utf8), options: options, api: api, precision: 2)
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
    }

    @Test
    func filterIsAppliedByGraphicsContext() throws {
        let lines = try Self.lines(Self.blurred, options: .default)

        #expect(!lines.contains { $0.hasPrefix("// warning: filter dropped") })
        // the filter region clips the result, and the input within the layer
        let region = try #require(lines.firstIndex(of: "let region = Path(CGRect(x: 8, y: 8, width: 24, height: 24))"))
        let filter = try #require(lines.firstIndex(of: "context.addFilter(.blur(radius: 2), options: .linearColor)"))
        let layer = try #require(lines.firstIndex(of: "context.drawLayer { context in"))
        // the result within a clip of wider bounds, which iOS 26 and macOS 26 need to blur up to its edge
        #expect(lines.contains("var clip = region"))
        #expect(lines.contains("clip.addRect(CGRect(x: -16, y: -16, width: 0, height: 0))"))
        #expect(lines.contains("clip.addRect(CGRect(x: 56, y: 56, width: 0, height: 0))"))
        #expect(lines.filter { $0 == "context.clip(to: clip)" }.count == 1)
        #expect(lines.filter { $0 == "context.clip(to: region)" }.count == 1)
        #expect(region < filter)
        #expect(filter < layer)

        // each run draws with CoreGraphics, declaring the colours it uses
        #expect(lines.filter { $0 == "Self.draw(in: context) { ctx in" }.count == 2)
        #expect(lines.filter { $0.hasPrefix("let rgb = CGColorSpace(") }.count == 2)
        #expect(lines.contains("private static func draw(in context: GraphicsContext, _ body: (CGContext) -> Void) {"))
        #expect(lines.contains("context.scaleBy(x: scale.width, y: scale.height)"))
        // a colour matrix is applied in the working space of the canvas
        #expect(lines.contains("colorMode: .nonLinear,"))
    }

    @Test
    func filtersAreAddedLastFirst() throws {
        // GraphicsContext applies the filter added last first
        let xml = #"""
            <svg width="100" height="100" xmlns="http://www.w3.org/2000/svg">
                <filter id="f" color-interpolation-filters="sRGB">
                    <feGaussianBlur stdDeviation="2" />
                    <feColorMatrix type="saturate" values="0.5" />
                </filter>
                <rect x="10" y="10" width="20" height="20" fill="red" filter="url(#f)" />
            </svg>
            """#
        let lines = try Self.lines(xml, options: .default)

        let blur = try #require(lines.firstIndex(of: "context.addFilter(.blur(radius: 2))"))
        let matrix = try #require(lines.firstIndex { $0.hasPrefix("context.addFilter(.colorMatrix(") })
        #expect(matrix < blur)
    }

    @Test
    func offsetIsProjectionTransform() throws {
        let xml = #"""
            <svg width="100" height="100" xmlns="http://www.w3.org/2000/svg">
                <filter id="f"><feOffset dx="3" dy="4" /></filter>
                <rect x="10" y="10" width="20" height="20" fill="red" filter="url(#f)" />
            </svg>
            """#
        let lines = try Self.lines(xml, options: .default)

        let offset = try #require(lines.first { $0.hasPrefix("context.addFilter(.projectionTransform(") })
        #expect(offset.contains("CGAffineTransform(translationX: 3, y: 4)"))
    }

    @Test
    func innerShadowIsShadowAboveLayer() throws {
        let xml = #"""
            <svg width="100" height="100" xmlns="http://www.w3.org/2000/svg">
                <filter id="f" color-interpolation-filters="sRGB">
                    <feColorMatrix in="SourceAlpha" values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 127 0" result="a"/>
                    <feOffset dx="6" dy="4"/>
                    <feGaussianBlur stdDeviation="3"/>
                    <feComposite in2="a" operator="arithmetic" k2="-1" k3="1"/>
                    <feColorMatrix values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0 0 0 0.75 0"/>
                    <feBlend mode="normal" in2="SourceGraphic"/>
                </filter>
                <rect x="10" y="10" width="20" height="20" fill="red" filter="url(#f)" />
            </svg>
            """#
        let lines = try Self.lines(xml, options: .default)

        let shadow = try #require(
            lines.firstIndex { $0.hasPrefix(".shadow(color: Color(.sRGB, red: 0, green: 0, blue: 1") }
        )
        #expect(lines[shadow].contains("radius: 3, x: 6, y: 4,"))
        #expect(lines[shadow + 1] == "blendMode: .sourceAtop, options: [.shadowAbove, .invertsAlpha])")
    }

    @Test
    func colorMatrixFiltersBitmap() throws {
        let xml = #"""
            <svg width="100" height="100" xmlns="http://www.w3.org/2000/svg">
                <rect x="10" y="10" width="20" height="20" fill="red" filter="grayscale(1)" />
            </svg>
            """#
        let lines = try Self.lines(xml, options: .default)

        let matrix = try #require(lines.firstIndex(of: "context.addFilter(.colorMatrix(colorMatrix1))"))
        let bitmap = try #require(lines.firstIndex(of: "context.addFilter(.blur(radius: 0.000001))"))
        #expect(lines.contains("var colorMatrix1 = ColorMatrix()"))
        // added after the matrix, to apply before it
        #expect(matrix < bitmap)
    }

    @Test
    func dropShadowIsShadowFilter() throws {
        let xml = #"""
            <svg width="100" height="100" xmlns="http://www.w3.org/2000/svg">
                <rect x="10" y="10" width="20" height="20" fill="red" filter="drop-shadow(3px 4px 2px blue)" />
            </svg>
            """#
        let lines = try Self.lines(xml, options: .default)

        #expect(
            lines.contains(
                "context.addFilter(.shadow(color: Color(.sRGB, red: 0, green: 0, blue: 1, opacity: 1), radius: 2, x: 3, y: 4))"
            )
        )
    }

    @Test
    func transformAroundFilterIsSetOnGraphicsContext() throws {
        let xml = #"""
            <svg width="100" height="100" xmlns="http://www.w3.org/2000/svg">
                <filter id="blur"><feGaussianBlur stdDeviation="2" /></filter>
                <g transform="translate(10 20)" opacity="0.5">
                    <rect width="20" height="20" fill="red" filter="url(#blur)" />
                    <rect x="30" width="20" height="20" fill="blue" />
                </g>
            </svg>
            """#
        let lines = try Self.lines(xml, options: .default)

        let translate = try #require(lines.firstIndex(of: "context.translateBy(x: 10, y: 20)"))
        let opacity = try #require(lines.firstIndex(of: "context.opacity *= 0.5"))
        let filter = try #require(lines.firstIndex(of: "context.addFilter(.blur(radius: 2), options: .linearColor)"))
        #expect(translate < opacity)
        #expect(opacity < filter)
        #expect(!lines.contains("ctx.translateBy(x: 10, y: 20)"))
    }

    @Test
    func unmappedFilterIsStillDropped() throws {
        let xml = Self.blurred.replacingOccurrences(
            of: #"<rect x="50""#,
            with: #"<filter id="m"><feMorphology radius="1"/></filter><rect filter="url(#m)" x="50""#
        )
        let lines = try Self.lines(xml, options: .default)

        #expect(lines.contains("context.addFilter(.blur(radius: 2), options: .linearColor)"))
        #expect(lines.contains { $0.hasPrefix("// warning: filter dropped (1 effect(s))") })
    }

    @Test
    func softwareFiltersOptionDropsFilters() throws {
        let lines = try Self.lines(Self.blurred, options: .softwareFilters)

        #expect(lines.contains { $0.hasPrefix("// warning: filter dropped") })
        #expect(lines.contains("context.withCGContext { ctx in"))
        #expect(lines.contains("colorMode: .linear,"))
        #expect(!lines.contains { $0.contains("addFilter") || $0.contains("drawLayer") })
    }

    @Test
    func codeIsUnchangedWithoutMappedFilter() throws {
        let xml = Self.blurred.replacingOccurrences(
            of: #"<feGaussianBlur stdDeviation="2" />"#,
            with: #"<feMorphology radius="1" />"#
        )

        #expect(xml != Self.blurred)
        #expect(try Self.lines(xml, options: .default) == Self.lines(xml, options: .softwareFilters))
    }

    @Test
    func blurThatDiffersBetweenDirectionsStretchesItsLayer() throws {
        // a ratio that is not written exactly: the layer is shrunk by what it was stretched by, as written
        let xml = Self.blurred.replacingOccurrences(of: #"stdDeviation="2""#, with: #"stdDeviation="7 3""#)
        let lines = try Self.lines(xml, options: .default)

        #expect(xml != Self.blurred)
        #expect(lines.contains("context.scaleBy(x: 2.333333, y: 1)"))
        #expect(lines.contains("context.addFilter(.blur(radius: 3), options: .linearColor)"))
        #expect(lines.contains("context.scaleBy(x: 1 / 2.333333, y: 1 / 1)"))
    }

    @Test(arguments: [false, true] as [Bool])
    func codeIsUnchangedForOtherAPI(isAppKit: Bool) throws {
        let api: CGTextRenderer.API = isAppKit ? .appKit : .uiKit
        #expect(
            try Self.lines(Self.blurred, options: .default, api: api)
                == Self.lines(Self.blurred, options: .softwareFilters, api: api)
        )
    }

    static let fading = #"""
        <svg width="100" height="100" xmlns="http://www.w3.org/2000/svg">
            <linearGradient id="g">
                <stop offset="0" stop-color="lime" stop-opacity="0" /><stop offset="1" stop-color="red" />
            </linearGradient>
            <rect width="100" height="100" fill="url(#g)" />
        </svg>
        """#

    // a Canvas interpolates gradient colours premultiplied by their alpha; SVG and a bitmap do not
    @Test(arguments: [0, 1, 2] as [Int])
    func gradientFadingIntoAnotherColourHasStopsForCanvas(_ index: Int) throws {
        let (api, stops) = ([(.swiftUI, 13), (.uiKit, 2), (.appKit, 2)] as [(CGTextRenderer.API, Int)])[index]
        let lines = try Self.lines(Self.fading, options: .default, api: api)
        let locations = try #require(lines.first { $0.hasPrefix("var locations") || $0.hasPrefix("let locations") })
        #expect(locations.split(separator: ",").count == stops)
    }

    #if os(macOS)
    // the code is only text to the other tests: have the compiler read it
    @Test(.timeLimit(.minutes(3)))
    func generatedCodeCompiles() throws {
        let xml = #"""
            <svg width="160" height="100" viewBox="0 0 160 100" xmlns="http://www.w3.org/2000/svg">
                <defs>
                    <filter id="blur"><feGaussianBlur stdDeviation="3"/></filter>
                    <filter id="dilate"><feMorphology operator="dilate" radius="2"/></filter>
                    <filter id="inner" color-interpolation-filters="sRGB">
                        <feColorMatrix in="SourceAlpha" values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 127 0" result="a"/>
                        <feOffset dx="2" dy="2"/>
                        <feGaussianBlur stdDeviation="2"/>
                        <feComposite in2="a" operator="arithmetic" k2="-1" k3="1"/>
                        <feColorMatrix values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0 0 0 0.75 0"/>
                        <feBlend mode="normal" in2="SourceGraphic"/>
                    </filter>
                    <linearGradient id="g">
                        <stop stop-color="lime" stop-opacity="0"/><stop offset="1" stop-color="red"/>
                    </linearGradient>
                    <pattern id="p" width="8" height="8" patternUnits="userSpaceOnUse">
                        <rect width="4" height="4" fill="navy"/>
                    </pattern>
                    <clipPath id="clip"><rect width="150" height="90"/><circle cx="20" cy="20" r="30"/></clipPath>
                    <mask id="m"><rect width="160" height="100" fill="white"/></mask>
                </defs>
                <rect width="160" height="100" fill="url(#p)"/>
                <g transform="translate(10 10) skewX(10)" clip-path="url(#clip)" opacity="0.8">
                    <g filter="url(#blur)">
                        <rect x="60" y="5" width="40" height="40" fill="url(#g)" filter="hue-rotate(120deg)"/>
                        <rect x="5" y="5" width="40" height="40" fill="url(#p)" stroke="black"/>
                    </g>
                    <rect x="105" y="5" width="30" height="30" fill="crimson" filter="drop-shadow(4px 5px 2px navy)"/>
                    <rect x="10" y="55" width="60" height="20" fill="steelblue" filter="url(#dilate)"/>
                    <g mask="url(#m)"><circle cx="100" cy="65" r="12" fill="teal" filter="url(#blur)"/></g>
                </g>
                <circle cx="140" cy="80" r="10" fill="orange" filter="url(#inner)"/>
            </svg>
            """#
        let code = try CGTextRenderer.render(data: Data(xml.utf8), options: .default, api: .swiftUI, precision: 2)
        #expect(code.contains("context.addFilter(.blur("))
        #expect(code.contains("context.addFilter(.shadow("))
        #expect(code.contains(".invertsAlpha"))

        let file = FileManager.default.temporaryDirectory
            .appendingPathComponent("SwiftDrawCanvasFilter-\(UUID().uuidString).swift")
        try Data(code.utf8).write(to: file)
        defer { try? FileManager.default.removeItem(at: file) }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/xcrun")
        process.arguments = ["swiftc", "-typecheck", "-parse-as-library", file.path]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        process.waitUntilExit()

        #expect(process.terminationStatus == 0, "\(text)")
    }
    #endif
}
