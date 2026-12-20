//
//  TrueTypeFontTests.swift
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

import Foundation
import Testing
#if canImport(CoreText)
import CoreText
#endif
@testable import SwiftDrawWOFF

struct TrueTypeFontTests {

    @Test
    func readsMetricsAndNames() throws {
        let roboto = try TrueTypeFont.load("Roboto-Regular.ttf")
        #expect(roboto.unitsPerEm == 2048)
        #expect(roboto.ascender == 1900)
        #expect(roboto.descender == -500)
        #expect(roboto.weight == 400)
        #expect(!roboto.isItalic)
        #expect(roboto.postScriptName == "RobotoRegular")
        #expect(roboto.fullName == "Roboto")

        let silkscreen = try TrueTypeFont.load("Silkscreen-Regular.ttf")
        #expect(silkscreen.unitsPerEm == 1000)
        #expect(silkscreen.familyName == "Silkscreen")
    }

    @Test(
        arguments: [
            ("A", 37, 1336),
            ("W", 59, 1817),
            (" ", 4, 507),
            ("€", 858, 1150),
        ] as [(Character, UInt16, Int)]
    )
    func mapsCharactersToGlyphs(character: Character, glyph: UInt16, advance: Int) throws {
        let font = try TrueTypeFont.load("Roboto-Regular.ttf")
        #expect(font.glyph(for: character.unicodeScalars.first!) == glyph)
        #expect(font.advance(of: glyph) == advance)
    }

    @Test
    func unmappedCharacterIsNotdef() throws {
        let font = try TrueTypeFont.load("Roboto-Regular.ttf")
        #expect(font.glyph(for: "一") == 0)
        #expect(font.glyph(for: "😀") == 0)
    }

    @Test
    func readsSimpleGlyph() throws {
        let font = try TrueTypeFont.load("Roboto-Regular.ttf")
        let outline = font.outline(of: font.glyph(for: "O"))
        #expect(outline.contourCount == 2)
        #expect(outline.bounds == Bounds(minX: 118, minY: -20, maxX: 1289, maxY: 1476))
    }

    @Test
    func readsCompositeGlyph() throws {
        let font = try TrueTypeFont.load("Roboto-Regular.ttf")
        let a = font.outline(of: font.glyph(for: "A"))
        let aAcute = font.outline(of: font.glyph(for: "Á"))
        // the A, and the acute placed above it
        #expect(aAcute.contourCount == 3)
        #expect(Array(aAcute.prefix(a.count)) == a)
        #expect(aAcute.bounds == Bounds(minX: 28, minY: 0, maxX: 1309, maxY: 1844))
    }

    @Test
    func spaceHasNoOutline() throws {
        let font = try TrueTypeFont.load("Roboto-Regular.ttf")
        #expect(font.outline(of: font.glyph(for: " ")).isEmpty)
    }

    @Test
    func cffOutlinesAreUnsupported() throws {
        let data = try Data(contentsOf: Bundle.test.url(forResource: "SourceCodePro-Regular.otf"))
        #expect(throws: TrueTypeFont.Error.unsupportedOutlines) {
            try TrueTypeFont(data: data)
        }
    }

    @Test
    func truncatedFontReadsWithoutCrashing() throws {
        let data = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        for length in stride(from: 0, to: data.count, by: 997) {
            guard let font = try? TrueTypeFont(data: data.prefix(length)) else { continue }
            for scalar in "AOÁW€".unicodeScalars {
                let glyph = font.glyph(for: scalar)
                _ = font.advance(of: glyph)
                _ = font.outline(of: glyph)
            }
        }
    }

    #if canImport(CoreText)
    /// Every glyph's outline is the one CoreText reads from the font
    @Test(arguments: ["Roboto-Regular.ttf", "Silkscreen-Regular.ttf"])
    func outlinesMatchCoreText(name: String) throws {
        let data = try Data(contentsOf: Bundle.test.url(forResource: name))
        let font = try TrueTypeFont(data: data)
        let provider = try #require(CGDataProvider(data: data as CFData))
        let cgFont = try #require(CGFont(provider))
        let ctFont = CTFontCreateWithGraphicsFont(cgFont, CGFloat(font.unitsPerEm), nil, nil)
        for glyph in 0..<UInt16(CTFontGetGlyphCount(ctFont)) {
            var expected = [TrueTypeFont.Segment]()
            CTFontCreatePathForGlyph(ctFont, glyph, nil)?.applyWithBlock { element in
                let p = element.pointee.points
                switch element.pointee.type {
                case .moveToPoint: expected.append(.move(x: p[0].x, y: p[0].y))
                case .addLineToPoint: expected.append(.line(x: p[0].x, y: p[0].y))
                case .addQuadCurveToPoint: expected.append(.quad(x: p[1].x, y: p[1].y, cx: p[0].x, cy: p[0].y))
                case .closeSubpath: expected.append(.close)
                default: Issue.record("unexpected cubic in glyph \(glyph)")
                }
            }
            #expect(font.outline(of: glyph) == expected, "glyph \(glyph)")
        }
    }
    #endif
}

struct Bounds: Equatable {
    var minX, minY, maxX, maxY: Double
}

private extension TrueTypeFont {
    static func load(_ name: String) throws -> TrueTypeFont {
        try TrueTypeFont(data: Data(contentsOf: Bundle.test.url(forResource: name)))
    }
}

private extension [TrueTypeFont.Segment] {

    var contourCount: Int {
        filter { if case .move = $0 { true } else { false } }.count
    }

    /// The bounds of the on-curve points
    var bounds: Bounds {
        var bounds = Bounds(minX: .infinity, minY: .infinity, maxX: -.infinity, maxY: -.infinity)
        for segment in self {
            switch segment {
            case let .move(x, y), let .line(x, y), let .quad(x, y, _, _):
                bounds = Bounds(
                    minX: Swift.min(bounds.minX, x),
                    minY: Swift.min(bounds.minY, y),
                    maxX: Swift.max(bounds.maxX, x),
                    maxY: Swift.max(bounds.maxY, y)
                )
            case .close:
                break
            }
        }
        return bounds
    }
}
