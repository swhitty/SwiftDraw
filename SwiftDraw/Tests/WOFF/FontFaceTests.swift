//
//  FontFaceTests.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 20/12/26.
//  Copyright 2026 Simon Whitty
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

#if canImport(CoreText)
import CoreText
#endif
import Foundation
import SwiftDrawWOFF
import Testing

/// A few checks of the vendored `FontFace` in this repository; swift-woff2 has the full suite.
struct FontFaceTests {

    @Test
    func readsMetricsAndNamesOfRoboto() throws {
        let roboto = try FontFace.load("Roboto-Regular.ttf")
        #expect(roboto.unitsPerEm == 2048)
        #expect(roboto.ascender == 1900)
        #expect(roboto.descender == -500)
        #expect(roboto.lineGap == 0)
        #expect(roboto.capHeight == 1456)
        #expect(roboto.xHeight == 1082)
        #expect(roboto.weight == 400)
        #expect(!roboto.isItalic)
        #expect(roboto.glyphCount == 1250)
        // the fixture's name table gives "RobotoRegular" as its family, as CoreText reads it too
        #expect(roboto.familyName == "RobotoRegular")
        #expect(roboto.fullName == "Roboto")
        #expect(roboto.postScriptName == "RobotoRegular")
        #expect(roboto.outlineFormat == .trueType)
    }

    @Test
    func readsSimpleGlyph() throws {
        let outline = try FontFace.load("Roboto-Regular.ttf").outline(for: "O")
        #expect(outline.contourCount == 2)
        #expect(outline.bounds == Bounds(minX: 118, minY: -20, maxX: 1289, maxY: 1476))
        #expect(outline.segments.last == .close)
    }

    @Test
    func readsCompositeGlyph() throws {
        let font = try FontFace.load("Roboto-Regular.ttf")
        let a = font.outline(for: "A")
        let aAcute = font.outline(for: "Á")
        // the A, and the acute placed above it
        #expect(aAcute.contourCount == 3)
        #expect(Array(aAcute.segments.prefix(a.segments.count)) == a.segments)
        #expect(aAcute.bounds == Bounds(minX: 28, minY: 0, maxX: 1309, maxY: 1844))
    }

    @Test
    func readsCFFFontWithoutOutlines() throws {
        let font = try FontFace.load("SourceCodePro-Regular.otf")
        #expect(font.outlineFormat == .cff)
        #expect(font.postScriptName == "SourceCodePro-Regular")
        #expect(font.familyName == "Source Code Pro")
        #expect(font.unitsPerEm == 1000)

        let glyph = try #require(font.glyph(for: "A"))
        #expect(font.advance(of: glyph) == 600)
        #expect(font.outline(of: glyph).isEmpty)
    }

    #if canImport(CoreText)
    @Test(arguments: ["O", "Á"] as [Unicode.Scalar])
    func outlineMatchesCoreText(scalar: Unicode.Scalar) throws {
        let data = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        let font = try FontFace(data: data)
        let glyph = try #require(font.glyph(for: scalar))
        let provider = try #require(CGDataProvider(data: data as CFData))
        let cgFont = try #require(CGFont(provider))
        let ctFont = CTFontCreateWithGraphicsFont(cgFont, CGFloat(font.unitsPerEm), nil, nil)

        var expected = [GlyphOutline.Segment]()
        CTFontCreatePathForGlyph(ctFont, glyph.rawValue, nil)?.applyWithBlock { element in
            let p = element.pointee.points
            func point(_ index: Int) -> GlyphOutline.Point {
                GlyphOutline.Point(x: p[index].x, y: p[index].y)
            }
            switch element.pointee.type {
            case .moveToPoint: expected.append(.move(to: point(0)))
            case .addLineToPoint: expected.append(.line(to: point(0)))
            case .addQuadCurveToPoint: expected.append(.quadratic(control: point(0), to: point(1)))
            case .closeSubpath: expected.append(.close)
            default: Issue.record("unexpected cubic in glyph \(glyph.rawValue)")
            }
        }
        #expect(!expected.isEmpty)
        #expect(font.outline(of: glyph).segments == expected)
    }
    #endif
}

private struct Bounds: Equatable {
    var minX, minY, maxX, maxY: Double
}

private extension FontFace {

    static func load(_ name: String) throws -> FontFace {
        try FontFace(data: Data(contentsOf: Bundle.test.url(forResource: name)))
    }

    /// The outline of the glyph for a scalar, or of `.notdef` when the font has none
    func outline(for scalar: Unicode.Scalar) -> GlyphOutline {
        outline(of: glyph(for: scalar) ?? .notdef)
    }
}

private extension GlyphOutline {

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
