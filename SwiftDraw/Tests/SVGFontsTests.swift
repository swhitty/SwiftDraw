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
@testable import SwiftDrawWOFF
import Foundation
import Testing

struct SVGFontsTests {

    private let roboto: Data
    private let silkscreen: Data
    private let sourceCodePro: Data
    private let robotoURL: URL
    private let silkscreenURL: URL

    init() throws {
        robotoURL = try Bundle.test.url(forResource: "Roboto-Regular.ttf")
        silkscreenURL = try Bundle.test.url(forResource: "Silkscreen-Regular.ttf")
        roboto = try Data(contentsOf: robotoURL)
        silkscreen = try Data(contentsOf: silkscreenURL)
        sourceCodePro = try Data(contentsOf: Bundle.test.url(forResource: "SourceCodePro-Regular.otf"))
    }

    /// The fonts of each `<text>`, through `DOM.SVG.parse` and `LayerTree` so this runs on every platform.
    static func fonts(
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

    private func fonts(
        _ body: String,
        styles: String = "",
        fonts: SVGFonts?
    ) throws -> [[LayerTree.TextAttributes.Font]] {
        try Self.fonts(body, styles: styles, fonts: fonts)
    }

    // MARK: - Families

    @Test(
        arguments: [
            ("serif", SVGFonts.Family.serif), ("sans-serif", .sansSerif), ("SANS-SERIF", .sansSerif),
            ("monospace", .monospace), ("cursive", .cursive), ("fantasy", .fantasy),
            ("Helvetica", .name("Helvetica")), ("sans", .name("sans")),
        ] as [(String, SVGFonts.Family)]
    )
    func familyIsKeywordOrName(text: String, family: SVGFonts.Family) {
        #expect(SVGFonts.Family(text) == family)
    }

    @Test
    func familyDescriptionIsTheCSSName() {
        let family = SVGFonts.Family.sansSerif
        #expect(family.description == "sans-serif")
        #expect(SVGFonts.Family.name("Inter").description == "Inter")
    }

    @Test
    func keywordMappingUsesTargetsInOrder() throws {
        let mapped = SVGFonts([.sansSerif: [.file(silkscreenURL), .family(.name("Helvetica"))]])
        let body = #"<text font-family="sans-serif">a</text><text font-family="serif">b</text>"#

        #expect(
            try fonts(body, fonts: mapped) == [
                [.truetype(silkscreen), .name("Helvetica")],
                [.name("Times")],
            ]
        )
    }

    @Test
    func keywordMappingToFamily() throws {
        let mapped = SVGFonts([.monospace: [.family(.name("Menlo"))]])
        #expect(try fonts(#"<text font-family="monospace">a</text>"#, fonts: mapped) == [[.name("Menlo")]])
    }

    @Test
    func nameMappingReplacesFamily() throws {
        let mapped = SVGFonts([.name("Arial"): [.data(roboto)]])
        let body = #"<text font-family="Arial, serif">a</text><text font-family="Verdana">b</text>"#

        #expect(
            try fonts(body, fonts: mapped) == [
                [.truetype(roboto), .name("Times")],
                [.name("Verdana")],
            ]
        )
        #expect(try fonts(body, fonts: nil) == [[.name("Arial"), .name("Times")], [.name("Verdana")]])
    }

    @Test
    func nameSpelledLikeKeywordDoesNotMapKeyword() throws {
        let mapped = SVGFonts([.name("serif"): [.data(roboto)]])
        #expect(try fonts(#"<text font-family="serif">a</text>"#, fonts: mapped) == [[.name("Times")]])
    }

    // MARK: - Targets

    @Test
    func targetThatDoesNotLoadIsSkipped() throws {
        let missing = URL(fileURLWithPath: "/no/such/font-\(UUID().uuidString).ttf")
        let mapped = SVGFonts([
            .name("Brand"): [
                .file(missing), .resource("No-Such-Font.ttf", in: .test), .data(Data("bad".utf8)), .data(roboto),
            ]
        ])
        #expect(try fonts(#"<text font-family="Brand">a</text>"#, fonts: mapped) == [[.truetype(roboto)]])
    }

    @Test
    func familyIsKeptWhenNoTargetLoads() throws {
        let missing = URL(fileURLWithPath: "/no/such/font-\(UUID().uuidString).ttf")
        let mapped = SVGFonts([.name("Brand"): [.file(missing)], .serif: [.file(missing)]])
        let body = #"<text font-family="Brand">a</text><text font-family="serif">b</text>"#
        #expect(try fonts(body, fonts: mapped) == [[.name("Brand")], [.name("Times")]])
    }

    @Test
    func resourceTargetIsReadFromBundle() throws {
        let mapped = SVGFonts([.name("Brand"): [.resource("Silkscreen-Regular.ttf", in: .test)]])
        #expect(try fonts(#"<text font-family="Brand">a</text>"#, fonts: mapped) == [[.truetype(silkscreen)]])
    }

    @Test
    func familyTargetUsesItsOwnMapping() throws {
        let mapped = SVGFonts([
            .serif: [.family(.name("A"))], .name("A"): [.family(.name("B"))], .cursive: [.family(.sansSerif)],
        ])
        let body = #"<text font-family="serif">a</text><text font-family="cursive">b</text>"#
        #expect(try fonts(body, fonts: mapped) == [[.name("B")], [.name("Helvetica")]])
    }

    @Test
    func familyTargetsDoNotLoop() throws {
        let mapped = SVGFonts([
            .name("A"): [.family(.name("B"))],
            .name("B"): [.family(.name("A")), .data(roboto)],
            .serif: [.family(.serif)],
        ])
        let body = #"<text font-family="A">a</text><text font-family="serif">b</text>"#
        #expect(try fonts(body, fonts: mapped) == [[.name("A"), .truetype(roboto)], [.name("Times")]])
    }

    @Test
    func familyTargetUsesDocumentFontFace() throws {
        let mapped = SVGFonts([.serif: [.family(.name("Brand"))]])
        let styles = """
            @font-face { font-family: 'Brand'; src: url(data:font/truetype;base64,\(silkscreen.base64EncodedString())); }
            """
        #expect(
            try fonts(#"<text font-family="serif">a</text>"#, styles: styles, fonts: mapped) == [
                [.truetype(silkscreen)]
            ]
        )
    }

    // MARK: - @font-face

    @Test
    func documentFontFaceWins() throws {
        let mapped = SVGFonts([.name("Brand"): [.data(roboto)]])
        let styles = """
            @font-face { font-family: 'Brand'; src: url(data:font/truetype;base64,\(silkscreen.base64EncodedString())); }
            """
        #expect(
            try fonts(#"<text font-family="Brand">a</text>"#, styles: styles, fonts: mapped) == [
                [.truetype(silkscreen)]
            ]
        )
    }

    @Test
    func documentFontFaceThatDoesNotLoadFallsBackToMapping() throws {
        let mapped = SVGFonts([.name("Brand"): [.data(roboto)]])
        let styles = "@font-face { font-family: 'Brand'; src: url(data:font/unknown;base64,AAAA); }"
        #expect(
            try fonts(#"<text font-family="Brand">a</text>"#, styles: styles, fonts: mapped) == [
                [.truetype(roboto)]
            ]
        )
    }

    @Test(arguments: [
        ("Silkscreen", "silkscreen"), ("SILKSCREEN", "silkscreen"),
        ("Roboto", "roboto"), ("RobotoRegular", "roboto"), ("robotoregular", "roboto"),
    ])
    func localFindsMappedFaceByFullOrPostScriptName(name: String, expected: String) throws {
        let mapped = SVGFonts([.name("One"): [.data(silkscreen)], .serif: [.faces([.file(robotoURL)])]])
        let styles = "@font-face { font-family: 'F'; src: local('\(name)'); }"
        let data = expected == "roboto" ? roboto : silkscreen
        #expect(try fonts(#"<text font-family="F">a</text>"#, styles: styles, fonts: mapped) == [[.truetype(data)]])
    }

    @Test
    func localFallsBackToNextSourceWhenNoMappedFaceMatches() throws {
        let mapped = SVGFonts([.name("One"): [.data(roboto)]])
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
        #expect(try fonts(#"<text font-family="F">a</text>"#, styles: styles, fonts: mapped) == [expected])
    }

    // MARK: - Weight and style

    @Test
    func facesAreMatchedByWeightAndStyle() throws {
        let bold = try roboto.withOS2(weight: 700, italic: false)
        let italic = try sourceCodePro.withOS2(weight: 400, italic: true)
        let mapped = SVGFonts([
            .sansSerif: [
                .faces([
                    .data(silkscreen),
                    .data(bold),
                    .data(italic),
                ])
            ]
        ])
        let body = """
            <text font-family="sans-serif">a</text>
            <text font-family="sans-serif" font-weight="bold">b</text>
            <text font-family="sans-serif" font-weight="300">c</text>
            <text font-family="sans-serif" font-style="italic">d</text>
            <text font-family="sans-serif" font-style="italic" font-weight="bold">e</text>
            <text font-family="sans-serif" font-style="oblique">f</text>
            """
        #expect(
            try fonts(body, fonts: mapped) == [
                [.truetype(silkscreen)],
                [.truetype(bold)],
                [.truetype(silkscreen)],
                [.truetype(italic)],
                // the italic face has no bold: only the bold is synthesized
                [.synthesized(.truetype(italic), .bold)],
                [.truetype(italic)],
            ]
        )
    }

    @Test
    func weightAndStyleAreReadFromTheFont() throws {
        let face = try #require(SVGFonts.load(.data(roboto)))
        #expect(face.weight == 400...400)
        #expect(face.style == .normal)

        let boldItalic = try #require(SVGFonts.load(.data(try roboto.withOS2(weight: 700, italic: true))))
        #expect(boldItalic.weight == 700...700)
        #expect(boldItalic.style == .italic)
    }

    @Test
    func missingWeightAndStyleAreSynthesized() throws {
        let mapped = SVGFonts([.name("Brand"): [.file(robotoURL)]])
        let body = #"<text font-family="Brand" font-weight="bold" font-style="italic">a</text>"#
        #expect(try fonts(body, fonts: mapped) == [[.synthesized(.truetype(roboto), [.bold, .oblique])]])
    }

    #if canImport(Compression) || os(Linux)
    @Test
    func woff2FaceIsDecoded() throws {
        let woff2 = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.woff2"))
        let mapped = SVGFonts([.name("Brand"): [.data(woff2)]])
        let result = try fonts(#"<text font-family="Brand">a</text>"#, fonts: mapped)

        guard case .truetype(let data)? = result.first?.first else {
            Issue.record("expected a TrueType font")
            return
        }
        #expect(try FontFace(data: data).postScriptName == "RobotoRegular")
    }
    #else
    @Test
    func woff2FaceIsSkippedWhereItCannotBeDecompressed() throws {
        let woff2 = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.woff2"))
        let mapped = SVGFonts([.name("Brand"): [.data(woff2), .data(roboto)]])
        #expect(try fonts(#"<text font-family="Brand">a</text>"#, fonts: mapped) == [[.truetype(roboto)]])
    }
    #endif

    // MARK: - Cache

    @Test
    func fileIsReadOnceThroughTheSharedCache() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("svgfonts-\(UUID().uuidString).ttf")
        try roboto.write(to: url)
        let body = #"<text font-family="sans-serif">a</text>"#

        #expect(try fonts(body, fonts: SVGFonts([.sansSerif: [.file(url)]])) == [[.truetype(roboto)]])
        #expect(FontCache.shared.contains(.url(url.standardizedFileURL)))

        // another configuration of the same file loads it from the cache, not the file
        try FileManager.default.removeItem(at: url)
        #expect(
            try fonts(body, fonts: SVGFonts([.name("Other"): [], .sansSerif: [.file(url)]])) == [[.truetype(roboto)]]
        )
    }

    @Test
    func mappedDataAndFontFaceShareTheCache() throws {
        // bytes no other test uses, so the cache can't hold them already
        var unique = roboto
        unique.append(contentsOf: Array(UUID().uuidString.utf8))
        let styles =
            "@font-face { font-family: 'Doc'; src: url(data:font/woff;base64,\(unique.base64EncodedString())); }"

        #expect(!FontCache.shared.contains(.data(unique)))
        _ = try fonts(#"<text font-family="Doc">a</text>"#, styles: styles, fonts: nil)
        #expect(FontCache.shared.contains(.data(unique)))

        let mapped = SVGFonts([.name("Brand"): [.data(unique)]])
        #expect(try fonts(#"<text font-family="Brand">a</text>"#, fonts: mapped) == [[.truetype(unique)]])
    }

    @Test
    func configurationsAreComparedByIdentity() {
        let a = SVGFonts([.name("Brand"): [.data(roboto)]])
        let b = SVGFonts([.name("Brand"): [.data(roboto)]])

        #expect(SVGFonts.Identity(a) == SVGFonts.Identity(a))
        #expect(SVGFonts.Identity(a) != SVGFonts.Identity(b))
        #expect(SVGFonts.Identity(a) != SVGFonts.Identity(nil))
        #expect(SVGFonts.Identity(nil) == SVGFonts.Identity(nil))
    }

    @Test
    func targetsAreComparedByValue() {
        #expect(SVGFonts.Target.file(robotoURL) == .faces([.file(robotoURL)]))
        #expect(SVGFonts.Target.resource("Roboto-Regular.ttf", in: .test) == .file(robotoURL))
        #expect(SVGFonts.Target.data(roboto) != .data(silkscreen))
        #expect(SVGFonts.Target.family(.name("A")) != .family(.name("B")))
    }
}

/// `SVGFonts.default` is global, so it is set only here; an empty configuration changes no other test's fonts.
@Suite(.serialized)
struct SVGFontsDefaultTests {

    @Test
    func defaultIsUsedWhenNoFontsArePassed() {
        let fonts = SVGFonts()
        let other = SVGFonts()
        SVGFonts.default = fonts
        defer { SVGFonts.default = nil }

        #expect(SVGFonts.resolve(nil) === fonts)
        #expect(SVGFonts.resolve(other) === other)
    }
}

#if canImport(CoreGraphics)
struct SVGFontsCacheTests {

    @Test
    func cacheKeepsConfigurationsApart() throws {
        let roboto = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        let a = SVGFonts([.name("Brand"): [.data(roboto)]])
        let b = SVGFonts([.name("Brand"): [.data(roboto)]])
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

        let a = SVGFonts([.name("Brand"): [.data(roboto)]])
        let b = SVGFonts([.name("Brand"): [.data(silkscreen)]])

        let svgA = try #require(SVG(fileURL: url, fonts: a))
        let svgB = try #require(SVG(fileURL: url, fonts: b))

        #expect(svgA != svgB)
        #expect(SVG(fileURL: url, fonts: a) == svgA)
        #expect(SVG(fileURL: url, fonts: b) == svgB)
    }

    @Test
    func graphicsFontIsMadeOnce() throws {
        let roboto = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        let font = try #require(FontCache.shared.graphicsFont(for: .data(roboto)))
        #expect(FontCache.shared.graphicsFont(for: .data(roboto)) === font)
        #expect(FontCache.shared.graphicsFont(for: .data(Data("not a font".utf8))) == nil)
    }
}
#endif

extension Data {

    /// A copy of a TrueType or OpenType font with its `OS/2` weight class and italic bit replaced, standing in for
    /// the bold and italic faces the fixtures lack
    fileprivate func withOS2(weight: UInt16, italic: Bool) throws -> Data {
        var data = self
        let bytes = [UInt8](self)
        func uint16(_ offset: Int) -> Int { Int(bytes[offset]) << 8 | Int(bytes[offset + 1]) }
        func uint32(_ offset: Int) -> Int { uint16(offset) << 16 | uint16(offset + 2) }
        let record = try #require(
            (0..<uint16(4)).lazy.map { 12 + $0 * 16 }.first { bytes[$0..<$0 + 4].elementsEqual("OS/2".utf8) }
        )
        let os2 = startIndex + uint32(record + 8)
        data[os2 + 4] = UInt8(weight >> 8)
        data[os2 + 5] = UInt8(weight & 0xFF)
        let selection = UInt16(uint16(uint32(record + 8) + 62)) & ~0x201 | (italic ? 0x1 : 0x40)
        data[os2 + 62] = UInt8(selection >> 8)
        data[os2 + 63] = UInt8(selection & 0xFF)
        return data
    }
}
