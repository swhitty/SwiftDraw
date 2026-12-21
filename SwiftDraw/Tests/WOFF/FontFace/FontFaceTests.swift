//
//  FontFaceTests.swift
//  swift-woff2
//
//  Created by Simon Whitty on 20/12/26.
//  Copyright 2026 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/swift-woff2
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
import Testing
@testable import SwiftDrawWOFF

struct FontFaceTests {

    @Test
    func `reads metrics and names`() throws {
        let roboto = try FontFace.load("Roboto-Regular.ttf")
        #expect(roboto.unitsPerEm == 2048)
        #expect(roboto.ascender == 1900)
        #expect(roboto.descender == -500)
        #expect(roboto.weight == 400)
        #expect(!roboto.isItalic)
        #expect(roboto.glyphCount == 1250)
        #expect(roboto.postScriptName == "RobotoRegular")
        #expect(roboto.fullName == "Roboto")

        let silkscreen = try FontFace.load("Silkscreen-Regular.ttf")
        #expect(silkscreen.unitsPerEm == 1000)
        #expect(silkscreen.familyName == "Silkscreen")
    }

    @Test(arguments: [
        // Roboto has an OS/2 table version 3
        Metrics("Roboto-Regular.ttf", lineGap: 0, typographic: (1536, -512, 102), capHeight: 1456, xHeight: 1082),
        // Silkscreen has an OS/2 table version 0, without cap or x-height
        Metrics("Silkscreen-Regular.ttf", lineGap: 9, typographic: (1000, -250, 30), capHeight: nil, xHeight: nil),
    ])
    func `reads line metrics`(metrics: Metrics) throws {
        let font = try FontFace.load(metrics.name)
        #expect(font.lineGap == metrics.lineGap)
        #expect(font.typographicAscender == metrics.typographicAscender)
        #expect(font.typographicDescender == metrics.typographicDescender)
        #expect(font.typographicLineGap == metrics.typographicLineGap)
        #expect(font.capHeight == metrics.capHeight)
        #expect(font.xHeight == metrics.xHeight)
    }

    struct Metrics: Sendable, CustomTestStringConvertible {
        var name: String
        var lineGap: Int
        var typographicAscender: Int?
        var typographicDescender: Int?
        var typographicLineGap: Int?
        var capHeight: Int?
        var xHeight: Int?

        init(_ name: String, lineGap: Int, typographic: (Int, Int, Int)?, capHeight: Int?, xHeight: Int?) {
            self.name = name
            self.lineGap = lineGap
            self.typographicAscender = typographic?.0
            self.typographicDescender = typographic?.1
            self.typographicLineGap = typographic?.2
            self.capHeight = capHeight
            self.xHeight = xHeight
        }

        var testDescription: String { name }
    }

    @Test(
        arguments: [
            ("A", 37, 1336),
            ("W", 59, 1817),
            (" ", 4, 507),
            ("€", 858, 1150),
        ] as [(Unicode.Scalar, UInt16, Int)]
    )
    func `maps scalars to glyphs`(scalar: Unicode.Scalar, glyph: UInt16, advance: Int) throws {
        let font = try FontFace.load("Roboto-Regular.ttf")
        #expect(font.glyph(for: scalar) == GlyphID(glyph))
        #expect(font.advance(of: GlyphID(glyph)) == advance)
    }

    @Test(arguments: ["一", "😀"] as [Unicode.Scalar])
    func `unmapped scalar has no glyph`(scalar: Unicode.Scalar) throws {
        let font = try FontFace.load("Roboto-Regular.ttf")
        #expect(font.glyph(for: scalar) == nil)
    }

    #if !canImport(CoreText)
    @Test
    func `reads simple glyph`() throws {
        let outline = try FontFace.load("Roboto-Regular.ttf").outline(for: "O")
        #expect(outline.contourCount == 2)
        #expect(outline.bounds == Bounds(minX: 118, minY: -20, maxX: 1289, maxY: 1476))
    }

    @Test
    func `reads composite glyph`() throws {
        let font = try FontFace.load("Roboto-Regular.ttf")
        let a = font.outline(for: "A")
        let aAcute = font.outline(for: "Á")
        // the A, and the acute placed above it
        #expect(aAcute.contourCount == 3)
        #expect(Array(aAcute.segments.prefix(a.segments.count)) == a.segments)
        #expect(aAcute.bounds == Bounds(minX: 28, minY: 0, maxX: 1309, maxY: 1844))
    }

    @Test
    func `space has no outline`() throws {
        let outline = try FontFace.load("Roboto-Regular.ttf").outline(for: " ")
        #expect(outline.isEmpty)
        #expect(Array(outline).isEmpty)
    }

    @Test
    func `outline is a sequence of its segments`() throws {
        let outline = try FontFace.load("Roboto-Regular.ttf").outline(for: "O")
        #expect(Array(outline) == outline.segments)
        #expect(outline.segments.first.map { if case .move = $0 { true } else { false } } == true)
        #expect(outline.segments.last == .close)
    }
    #endif

    @Test
    func `reads a CFF font without its outlines`() throws {
        let font = try FontFace.load("SourceCodePro-Regular.otf")
        #expect(font.outlineFormat == .cff)
        #expect(font.postScriptName == "SourceCodePro-Regular")
        #expect(font.familyName == "Source Code Pro")
        #expect(font.unitsPerEm == 1000)
        #expect(font.ascender > 0)
        #expect(font.descender < 0)

        let glyph = try #require(font.glyph(for: "A"))
        #expect(font.advance(of: glyph) == 600)
        #if !canImport(CoreText)
        #expect(font.outline(of: glyph).isEmpty)
        #endif

        let layout = font.layout("AB", size: 10)
        #expect(layout.glyphs.map(\.id) == ["A", "B"].compactMap { font.glyph(for: $0) })
        #expect(layout.width == 12)
        #expect(layout.missing.isEmpty)
    }

    // SwiftDraw decodes WOFF and WOFF2 with Compression, or with zlib and Brotli on Linux
    #if canImport(Compression) || os(Linux)
    @Test(arguments: ["Roboto-Regular.ttf", "Roboto-Regular.woff2", "Silkscreen-Regular.ttf"])
    func `TrueType fonts report TrueType outlines`(name: String) throws {
        #expect(try FontFace.load(name).outlineFormat == .trueType)
    }
    #endif

    @Test
    func `reads the Apple TrueType signature`() throws {
        var data = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        data.replaceSubrange(0..<4, with: Data("true".utf8))
        let font = try FontFace(data: data)
        let original = try FontFace.load("Roboto-Regular.ttf")
        #expect(font.postScriptName == original.postScriptName)
        #expect(font.outlineFormat == .trueType)
        #if !canImport(CoreText)
        #expect(font.outline(for: "A") == original.outline(for: "A"))
        #endif
    }

    // SwiftDraw decodes WOFF and WOFF2 with Compression, or with zlib and Brotli on Linux
    #if canImport(Compression) || os(Linux)
    @Test(arguments: ["Roboto-Regular.woff", "Roboto-Regular.woff2", "Silkscreen-Regular.woff2"])
    func `reads WOFF and WOFF2`(name: String) throws {
        let font = try FontFace.load(name)
        #expect(font.postScriptName != nil)
        #expect(font.glyph(for: "A") != nil)
        #if !canImport(CoreText)
        #expect(!font.outline(for: "A").isEmpty)
        #endif
    }

    @Test(arguments: ["A", "O", "W", "€", " "] as [Unicode.Scalar])
    func `WOFF2 reads the same glyphs as its TTF`(scalar: Unicode.Scalar) throws {
        let ttf = try FontFace.load("Silkscreen-Regular.ttf")
        let woff2 = try FontFace.load("Silkscreen-Regular.woff2")
        #expect(woff2.glyphCount == ttf.glyphCount)
        #expect(woff2.glyph(for: scalar) == ttf.glyph(for: scalar))
        #if !canImport(CoreText)
        #expect(woff2.outline(for: scalar) == ttf.outline(for: scalar))
        #endif
        #expect(woff2.glyph(for: scalar).map(woff2.advance) == ttf.glyph(for: scalar).map(ttf.advance))
    }
    #endif

    @Test
    func `description leaves out the font's bytes`() throws {
        let font = try FontFace.load("Silkscreen-Regular.ttf")
        #expect(String(describing: font).count < 1000)
    }

    @Test
    func `reads font from a slice of other data`() throws {
        let data = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        let slice = (Data(repeating: 0xFF, count: 3) + data).dropFirst(3)
        #expect(slice.startIndex == 3)

        let font = try FontFace(data: slice)
        #expect(font.postScriptName == "RobotoRegular")
        #if !canImport(CoreText)
        #expect(try font.outline(for: "O") == FontFace.load("Roboto-Regular.ttf").outline(for: "O"))
        #endif
    }
}

#if !canImport(CoreText)
struct Bounds: Equatable {
    var minX, minY, maxX, maxY: Double
}
#endif

extension FontFace {

    static func load(_ name: String) throws -> FontFace {
        try FontFace(data: Data(contentsOf: Bundle.test.url(forResource: name)))
    }

    #if !canImport(CoreText)
    /// The outline of the glyph for a scalar, or of `.notdef` when the font has none
    func outline(for scalar: Unicode.Scalar) -> GlyphOutline {
        outline(of: glyph(for: scalar) ?? .notdef)
    }
    #endif
}

#if !canImport(CoreText)
extension GlyphOutline {

    var contourCount: Int {
        segments.filter { if case .move = $0 { true } else { false } }.count
    }

    /// The bounds of the on-curve points
    var bounds: Bounds {
        var bounds = Bounds(minX: .infinity, minY: .infinity, maxX: -.infinity, maxY: -.infinity)
        for segment in segments {
            switch segment {
            case let .move(point), let .line(point), let .quadratic(_, point):
                bounds = Bounds(
                    minX: Swift.min(bounds.minX, point.x),
                    minY: Swift.min(bounds.minY, point.y),
                    maxX: Swift.max(bounds.maxX, point.x),
                    maxY: Swift.max(bounds.maxY, point.y)
                )
            case .close:
                break
            }
        }
        return bounds
    }
}
#endif
