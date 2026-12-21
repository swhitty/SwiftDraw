//
//  Renderer.SFSymbolTrueTypeTextTests.swift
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

#if !canImport(CoreText)
import Foundation
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

/// Without CoreText, SF Symbol export outlines text with the glyphs of TrueType fonts, laid out one
/// glyph per character by advance width. The font is embedded, as a CI container has no system fonts.
struct SFSymbolTrueTypeTextTests {

    /// Roboto's W, in its 2048 units per em: ink from x 61 to 1773 and y 0 to 1456, advance 1817
    static func scaled(_ units: LayerTree.Float, size: LayerTree.Float = 35) -> LayerTree.Float {
        units * size / 2048
    }

    @Test
    func textIsOutlined() throws {
        let paths = try Self.symbolPaths(#"<text font-family="Test" font-size="35" x="14" y="45">W</text>"#)
        try #require(paths.count == 1)
        let bounds = paths[0].path.bounds
        #expect(bounds.minX.isApproximately(14 + Self.scaled(61), tolerance: 0.001))
        #expect(bounds.maxX.isApproximately(14 + Self.scaled(1773), tolerance: 0.001))
        #expect(bounds.minY.isApproximately(45 - Self.scaled(1456), tolerance: 0.001))
        #expect(bounds.maxY.isApproximately(45, tolerance: 0.001))
    }

    @Test
    func textAnchorMovesByAdvance() throws {
        let paths = try Self.symbolPaths(
            #"<text font-family="Test" font-size="35" x="50" y="45" text-anchor="end">W</text>"#
        )
        try #require(paths.count == 1)
        let origin = 50 - Self.scaled(1817)
        #expect(paths[0].path.bounds.minX.isApproximately(origin + Self.scaled(61), tolerance: 0.001))
    }

    /// Letter spacing places each glyph on its own, drawn as a glyph run
    @Test
    func letterSpacingSeparatesGlyphs() throws {
        let paths = try Self.symbolPaths(
            #"<text font-family="Test" font-size="35" x="0" y="45" letter-spacing="10">WW</text>"#
        )
        try #require(paths.count == 1)
        let second = Self.scaled(1817) + 10
        #expect(paths[0].path.bounds.maxX.isApproximately(second + Self.scaled(1773), tolerance: 0.001))
    }

    @Test
    func symbolHasTextInEveryWeight() throws {
        let svg = try Self.makeSVG(#"<text font-family="Test" font-size="35" x="14" y="45">W</text>"#)
        let renderer = SFSymbolRenderer(
            size: .small,
            options: [],
            insets: .init(),
            insetsUltralight: .init(),
            insetsBlack: .init(),
            precision: 3,
            isLegacyInsets: false
        )
        let template = try SFSymbolTemplate.parse(renderer.render(default: svg, ultralight: nil, black: nil))
        #expect(template.ultralight.contents.paths.count == 1)
        #expect(template.regular.contents.paths.count == 1)
        #expect(template.black.contents.paths.count == 1)
    }

    /// A generic family mapped to a font file is outlined with that font's glyphs, as if the SVG embedded it
    @Test(arguments: ["Roboto-Regular.ttf", "Silkscreen-Regular.ttf"])
    func mappedFontIsOutlined(fontName: String) throws {
        let url = try Bundle.test.url(forResource: fontName)
        let fonts = SVGFonts([.sansSerif: [.file(url)]])
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="64" height="64" xmlns="http://www.w3.org/2000/svg">
                  <text font-family="sans-serif" font-size="35" x="14" y="45">W</text>
                </svg>
                """
        )
        let embedded = try DOM.SVG.parse(
            xml: """
                <svg width="64" height="64" xmlns="http://www.w3.org/2000/svg">
                  <style>
                    @font-face { font-family: Test; src: url(data:font/truetype;base64,\(
                        try Data(contentsOf: url).base64EncodedString()
                    )); }
                  </style>
                  <text font-family="Test" font-size="35" x="14" y="45">W</text>
                </svg>
                """
        )
        let paths = try #require(SFSymbolRenderer.getPaths(for: svg, fonts: fonts))
        let expected = try #require(SFSymbolRenderer.getPaths(for: embedded))
        try #require(paths.count == 1)
        try #require(expected.count == 1)
        #expect(paths[0].path.bounds == expected[0].path.bounds)

        let renderer = SFSymbolRenderer(
            size: .small,
            options: [],
            insets: .init(),
            insetsUltralight: .init(),
            insetsBlack: .init(),
            precision: 3,
            isLegacyInsets: false,
            fonts: fonts
        )
        let template = try SFSymbolTemplate.parse(renderer.render(default: svg, ultralight: nil, black: nil))
        #expect(template.regular.contents.paths.count == 1)
    }

    /// The two fixtures' W differ, so matching bounds above means the mapped font was used
    @Test
    func mappedFontsGiveDifferentOutlines() throws {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg width="64" height="64" xmlns="http://www.w3.org/2000/svg">
                  <text font-family="sans-serif" font-size="35" x="14" y="45">W</text>
                </svg>
                """
        )
        let roboto = SVGFonts([.sansSerif: [.file(try Bundle.test.url(forResource: "Roboto-Regular.ttf"))]])
        let silkscreen = SVGFonts([.sansSerif: [.file(try Bundle.test.url(forResource: "Silkscreen-Regular.ttf"))]])
        let a = try #require(SFSymbolRenderer.getPaths(for: svg, fonts: roboto)?.first)
        let b = try #require(SFSymbolRenderer.getPaths(for: svg, fonts: silkscreen)?.first)
        #expect(a.path.bounds != b.path.bounds)
    }

    /// A family that is neither mapped nor installed is drawn with the mapped serif, as CoreText draws it with Times
    @Test
    func unmappedFamilyFallsBackToMappedSerif() throws {
        let roboto = try Bundle.test.url(forResource: "Roboto-Regular.ttf")
        let silkscreen = try Bundle.test.url(forResource: "Silkscreen-Regular.ttf")
        let fonts = SVGFonts([.serif: [.file(silkscreen)], .sansSerif: [.file(roboto)]])
        func bounds(_ family: String) throws -> LayerTree.Rect {
            let svg = try DOM.SVG.parse(
                xml: """
                    <svg width="64" height="64" xmlns="http://www.w3.org/2000/svg">
                      <text font-family="\(family)" font-size="35" x="14" y="45">W</text>
                    </svg>
                    """
            )
            return try #require(SFSymbolRenderer.getPaths(for: svg, fonts: fonts)?.first).path.bounds
        }
        #expect(try bounds("No Such Font") == bounds("serif"))
        // and with the generic family it lists, where there is one
        #expect(try bounds("No Such Font, sans-serif") == bounds("sans-serif"))
        #expect(try bounds("serif") != bounds("sans-serif"))
    }

    @Test
    func fallbackFontsAreMappedForTheWeight() throws {
        let roboto = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        let bold = try roboto.withOS2(weight: 700)
        let fonts = SVGFonts([.serif: [.faces([.data(roboto), .data(bold)])]])
        let builder = LayerTree.Builder(svg: try DOM.SVG.parse(xml: "<svg width='1' height='1'/>"), fonts: fonts)
        #expect(
            builder.makeFallbackFonts(weight: 700, style: .normal) == [
                .truetype(bold), .name("Helvetica"), .name("Courier"),
            ]
        )
    }

    /// A character the text's own font lacks is drawn with a fallback font that has it
    @Test
    func missingCharacterUsesFallbackFont() throws {
        let roboto = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        let silkscreen = try Data(contentsOf: Bundle.test.url(forResource: "Silkscreen-Regular.ttf"))
        // Greek is in Roboto only
        var attributes = LayerTree.TextAttributes(
            color: .none,
            font: [.truetype(silkscreen)],
            size: 35,
            anchor: .start,
            baseline: .auto
        )
        attributes.fallbackFonts = [.truetype(roboto)]
        let (_, usage) = TrueTypeText.shape("W\u{3A9}", with: attributes)
        #expect(usage.map(\.isFallback) == [false, true])
        #expect(usage.flatMap(\.missing) == [])
    }

    /// Each run records the face it used, and the characters no face has
    @Test
    func shapingRecordsTheFaceEachRunUsed() throws {
        let font = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        let attributes = LayerTree.TextAttributes(
            color: .none,
            font: [.truetype(font)],
            size: 35,
            anchor: .start,
            baseline: .auto
        )
        let (runs, usage) = TrueTypeText.shape("W\u{4E00}", with: attributes)
        try #require(runs.count == 1)
        #expect(runs[0].glyphs.map(\.glyph) == [59, 0])
        #expect(
            usage == [
                TrueTypeText.FaceUsage(fontName: runs[0].fontName, isFallback: false, missing: ["\u{4E00}"])
            ]
        )
    }

    static func symbolPaths(_ text: String) throws -> [SFSymbolRenderer.SymbolPath] {
        try SFSymbolRenderer.getPaths(for: makeSVG(text)) ?? []
    }

    static func makeSVG(_ text: String) throws -> DOM.SVG {
        let font = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf")).base64EncodedString()
        return try DOM.SVG.parse(
            xml: """
                <svg width="64" height="64" xmlns="http://www.w3.org/2000/svg">
                  <style>
                    @font-face { font-family: Test; src: url(data:font/truetype;base64,\(font)); }
                  </style>
                  \(text)
                </svg>
                """
        )
    }
}
#endif
