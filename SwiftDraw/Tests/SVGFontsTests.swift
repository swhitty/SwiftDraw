//
//  SVGFontsTests.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 15/11/26.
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

@testable import SwiftDraw
@testable import SwiftDrawDOM
import Foundation
import Testing

struct SVGFontsTests {

    private let roboto: Data
    private let silkscreen: Data

    init() throws {
        roboto = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        silkscreen = try Data(contentsOf: Bundle.test.url(forResource: "Silkscreen-Regular.ttf"))
    }

    /// The fonts of each `<text>`, through `DOM.SVG.parse` and `LayerTree` so this runs on every platform.
    private func fonts(
        _ body: String,
        styles: String = "",
        fonts: SVGFonts?
    ) throws -> [[LayerTree.TextAttributes.Font]] {
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="100" height="100"><style>\(styles)</style>\(body)</svg>
                """
        )
        func collect(_ layer: LayerTree.Layer) -> [[LayerTree.TextAttributes.Font]] {
            layer.contents.flatMap { contents -> [[LayerTree.TextAttributes.Font]] in
                switch contents {
                case let .text(_, _, attributes): return [attributes.font]
                case .layer(let child): return collect(child)
                default: return []
                }
            }
        }
        return collect(LayerTree.Builder(svg: svg, fonts: fonts).makeLayer())
    }

    @Test
    func suppliedFaceFillsInFamilyTheDocumentDoesNotEmbed() throws {
        let supplied = SVGFonts(faces: [.init(family: "Brand", data: roboto)])
        let body = #"<text font-family="Brand, serif">a</text>"#

        #expect(try fonts(body, fonts: supplied) == [[.truetype(roboto), .name("Times")]])
        #expect(try fonts(body, fonts: nil) == [[.name("Brand"), .name("Times")]])
    }

    @Test
    func suppliedFaceIsReadFromFile() throws {
        let url = try Bundle.test.url(forResource: "Silkscreen-Regular.ttf")
        let supplied = SVGFonts(faces: [.init(family: "Brand", fileURL: url)])
        #expect(try fonts(#"<text font-family="Brand">a</text>"#, fonts: supplied) == [[.truetype(silkscreen)]])
    }

    @Test
    func suppliedFaceIsReadFromBundle() throws {
        let supplied = SVGFonts(
            faces: [
                .init(family: "Brand", filename: "Silkscreen-Regular.ttf", in: .test),
                .init(family: "Brand", filename: "Roboto-Regular.ttf", in: .test, weight: 700),
            ]
        )
        let body = #"<text font-family="Brand">a</text><text font-family="Brand" font-weight="bold">b</text>"#
        #expect(try fonts(body, fonts: supplied) == [[.truetype(silkscreen)], [.truetype(roboto)]])
    }

    @Test
    func faceMissingFromBundleIsSkipped() throws {
        let supplied = SVGFonts(faces: [.init(family: "Brand", filename: "No-Such-Font.ttf", in: .test)])
        #expect(try fonts(#"<text font-family="Brand">a</text>"#, fonts: supplied) == [[.name("Brand")]])
    }

    @Test
    func sourcesAreComparedByValue() throws {
        let url = try Bundle.test.url(forResource: "Roboto-Regular.ttf")
        #expect(SVGFonts.Face.Source.fileURL(url) == .file(named: "Roboto-Regular.ttf", in: .test))
        #expect(SVGFonts.Face.Source.data(roboto) == .data(roboto))
        #expect(SVGFonts.Face.Source.data(roboto) != .data(silkscreen))
        #expect(SVGFonts.Face.Source.data(roboto) != .fileURL(url))
    }

    @Test
    func unreadableFaceIsSkipped() throws {
        let missing = URL(fileURLWithPath: "/no/such/font-\(UUID().uuidString).ttf")
        let supplied = SVGFonts(faces: [.init(family: "Brand", fileURL: missing)])
        #expect(try fonts(#"<text font-family="Brand">a</text>"#, fonts: supplied) == [[.name("Brand")]])
    }

    @Test
    func genericMappingPicksSuppliedFace() throws {
        let supplied = SVGFonts(
            faces: [.init(family: "Brand", data: roboto)],
            families: [.keyword(.sansSerif): ["Brand", "Helvetica"]]
        )
        let body = #"<text font-family="sans-serif">a</text><text font-family="serif">b</text>"#

        #expect(
            try fonts(body, fonts: supplied) == [
                [.truetype(roboto), .name("Helvetica")],
                [.name("Times")],
            ]
        )
    }

    @Test
    func familyNameMappingPicksSuppliedFace() throws {
        let supplied = SVGFonts(
            faces: [.init(family: "Brand", data: roboto)],
            families: [.name("Arial"): ["Brand"]]
        )
        #expect(try fonts(#"<text font-family="Arial">a</text>"#, fonts: supplied) == [[.truetype(roboto)]])
    }

    @Test
    func mappedFamiliesAreNotMappedAgain() throws {
        let supplied = SVGFonts(
            families: [
                .keyword(.serif): ["A"],
                .name("A"): ["B"],
            ]
        )
        #expect(try fonts(#"<text font-family="serif">a</text>"#, fonts: supplied) == [[.name("A")]])
    }

    @Test
    func documentFontFaceWins() throws {
        let supplied = SVGFonts(
            faces: [.init(family: "Brand", data: roboto)],
            families: [.name("Brand"): ["Helvetica"]]
        )
        let styles = """
            @font-face { font-family: 'Brand'; src: url(data:font/truetype;base64,\(silkscreen.base64EncodedString())); }
            """
        #expect(
            try fonts(#"<text font-family="Brand">a</text>"#, styles: styles, fonts: supplied) == [
                [.truetype(silkscreen)]
            ]
        )
    }

    @Test
    func documentFontFaceThatDoesNotLoadFallsBackToSuppliedFace() throws {
        let supplied = SVGFonts(faces: [.init(family: "Brand", data: roboto)])
        let styles = "@font-face { font-family: 'Brand'; src: url(data:font/unknown;base64,AAAA); }"
        #expect(
            try fonts(#"<text font-family="Brand">a</text>"#, styles: styles, fonts: supplied) == [
                [.truetype(roboto)]
            ]
        )
    }

    @Test(arguments: [
        ("Silkscreen", "silkscreen"), ("SILKSCREEN", "silkscreen"),
        ("Roboto", "roboto"), ("RobotoRegular", "roboto"), ("robotoregular", "roboto"),
    ])
    func localFindsSuppliedFaceByFullOrPostScriptName(name: String, expected: String) throws {
        let supplied = SVGFonts(
            faces: [
                .init(family: "One", data: silkscreen),
                .init(family: "Two", data: roboto),
            ]
        )
        let styles = "@font-face { font-family: 'F'; src: local('\(name)'); }"
        let data = expected == "roboto" ? roboto : silkscreen
        #expect(try fonts(#"<text font-family="F">a</text>"#, styles: styles, fonts: supplied) == [[.truetype(data)]])
    }

    @Test
    func localFallsBackToNextSourceWhenNoSuppliedFaceMatches() throws {
        let supplied = SVGFonts(faces: [.init(family: "One", data: roboto)])
        let styles = """
            @font-face { font-family: 'F'; src: local('No Such Font'), \
            url(data:font/truetype;base64,\(silkscreen.base64EncodedString())); }
            """
        #if canImport(CoreText)
        let expected: [LayerTree.TextAttributes.Font] = [.truetype(silkscreen)]
        #else
        // without CoreText, local() can't tell whether a font is installed, so names it
        let expected: [LayerTree.TextAttributes.Font] = [.postScript("No Such Font")]
        #endif
        #expect(try fonts(#"<text font-family="F">a</text>"#, styles: styles, fonts: supplied) == [expected])
    }

    @Test
    func weightMatchingPicksBoldFace() throws {
        let supplied = SVGFonts(
            faces: [
                .init(family: "Brand", data: silkscreen),
                .init(family: "Brand", data: roboto, weight: 700),
            ]
        )
        let body = """
            <text font-family="Brand">a</text>
            <text font-family="Brand" font-weight="bold">b</text>
            <text font-family="Brand" font-weight="300">c</text>
            """
        #expect(
            try fonts(body, fonts: supplied) == [
                [.truetype(silkscreen)],
                [.truetype(roboto)],
                [.truetype(silkscreen)],
            ]
        )
    }

    @Test
    func missingWeightAndStyleAreSynthesized() throws {
        let supplied = SVGFonts(faces: [.init(family: "Brand", data: roboto)])
        let body = """
            <text font-family="Brand" font-weight="bold" font-style="italic">a</text>
            """
        #expect(try fonts(body, fonts: supplied) == [[.synthesized(.truetype(roboto), [.bold, .oblique])]])
    }

    @Test
    func styleMatchingPicksItalicFace() throws {
        let supplied = SVGFonts(
            faces: [
                .init(family: "Brand", data: silkscreen),
                .init(family: "Brand", data: roboto, style: .italic),
            ]
        )
        #expect(
            try fonts(#"<text font-family="Brand" font-style="italic">a</text>"#, fonts: supplied) == [
                [.truetype(roboto)]
            ]
        )
    }

    @Test
    func configurationsAreComparedByIdentity() {
        let a = SVGFonts(faces: [.init(family: "Brand", data: roboto)])
        let b = SVGFonts(faces: [.init(family: "Brand", data: roboto)])

        #expect(SVGFonts.Identity(a) == SVGFonts.Identity(a))
        #expect(SVGFonts.Identity(a) != SVGFonts.Identity(b))
        #expect(SVGFonts.Identity(a) != SVGFonts.Identity(nil))
        #expect(SVGFonts.Identity(nil) == SVGFonts.Identity(nil))
    }

    #if canImport(Compression)
    @Test
    func woff2FaceIsDecoded() throws {
        let woff2 = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.woff2"))
        let supplied = SVGFonts(faces: [.init(family: "Brand", data: woff2)])
        let result = try fonts(#"<text font-family="Brand">a</text>"#, fonts: supplied)

        guard case .truetype(let data)? = result.first?.first else {
            Issue.record("expected a TrueType font")
            return
        }
        #expect(FontNameTable.names(in: data).contains("Roboto"))
    }
    #endif

    @Test
    func fontNamesAreReadFromNameTable() {
        #expect(Set(FontNameTable.names(in: roboto)) == ["Roboto", "RobotoRegular"])
        #expect(FontNameTable.names(in: silkscreen) == ["Silkscreen"])
    }

    @Test(arguments: [0, 4, 12, 64, 300])
    func truncatedFontHasNoNames(length: Int) {
        #expect(FontNameTable.names(in: roboto.prefix(length)).isEmpty)
    }

    @Test
    func invalidFontHasNoNames() {
        #expect(FontNameTable.names(in: Data("not a font at all, but long enough to read".utf8)).isEmpty)
    }
}

#if canImport(CoreGraphics)
struct SVGFontsCacheTests {

    @Test
    func cacheKeepsConfigurationsApart() throws {
        let roboto = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        let a = SVGFonts(faces: [.init(family: "Brand", data: roboto)])
        let b = SVGFonts(faces: [.init(family: "Brand", data: roboto)])
        let cache = SVGGCache(totalCostLimit: 10 * 1024 * 1024)
        let url = URL(fileURLWithPath: "/test/fonts.svg")
        let svg = try #require(SVG(xml: #"<svg xmlns="http://www.w3.org/2000/svg" width="1" height="1"/>"#))

        cache.setSVG(svg, for: url, fonts: a)

        #expect(cache.svg(fileURL: url, fonts: a) != nil)
        #expect(cache.svg(fileURL: url, fonts: b) == nil)
        #expect(cache.svg(fileURL: url) == nil)
        #expect(cache.svg(fileURL: url, options: .disableFilters, fonts: a) == nil)
    }

    @Test
    func fileLoadedWithDifferentFontsIsNotShared() throws {
        let roboto = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        let silkscreen = try Data(contentsOf: Bundle.test.url(forResource: "Silkscreen-Regular.ttf"))
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("cache-fonts-\(UUID().uuidString).svg")
        try Data(
            """
            <svg xmlns="http://www.w3.org/2000/svg" width="100" height="40">
              <text x="5" y="30" font-family="Brand" font-size="20">Hello</text>
            </svg>
            """.utf8
        ).write(to: url)
        defer { try? FileManager.default.removeItem(at: url) }

        let a = SVGFonts(faces: [.init(family: "Brand", data: roboto)])
        let b = SVGFonts(faces: [.init(family: "Brand", data: silkscreen)])

        let svgA = try #require(SVG(fileURL: url, fonts: a))
        let svgB = try #require(SVG(fileURL: url, fonts: b))

        #expect(svgA != svgB)
        #expect(SVG(fileURL: url, fonts: a) == svgA)
        #expect(SVG(fileURL: url, fonts: b) == svgB)
    }
}
#endif
