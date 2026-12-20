//
//  FontFaceMalformedTests.swift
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

// Fonts that are cut short, mislabelled or built to make a reader do too much: each reads as an error or as
// missing glyphs, never a trap or a hang.
struct FontFaceMalformedTests {

    @Test(arguments: 0..<100, ["A", "O", "Á", "W", "€"] as [Unicode.Scalar])
    func `truncated font reads without trapping`(percent: Int, scalar: Unicode.Scalar) throws {
        let data = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        guard let font = try? FontFace(data: data.prefix(data.count * percent / 100)) else { return }
        let glyph = font.glyph(for: scalar) ?? .notdef
        _ = font.advance(of: glyph)
        #if !canImport(CoreText)
        _ = font.outline(of: glyph)
        #endif
        _ = font.layout(String(scalar))
    }

    @Test(
        arguments: [
            ([], .invalidData),
            ([0x00, 0x01, 0x00], .invalidData),
            (Array("ttcf".utf8) + [UInt8](repeating: 0, count: 12), .unsupportedFormat),
            (Array("true".utf8) + [UInt8](repeating: 0, count: 12), .missingTable("head")),
            ([0x01, 0x02, 0x03, 0x04], .unsupportedFormat),
            (Array("wOFF".utf8) + [UInt8](repeating: 0, count: 60), .invalidData),
            (Array("wOF2".utf8) + [UInt8](repeating: 0, count: 60), .invalidData),
            ([0x00, 0x01, 0x00, 0x00, 0x00, 0x01], .invalidData),
        ] as [([UInt8], FontFaceError)]
    )
    func `rejects data that is not a font`(bytes: [UInt8], error: FontFaceError) {
        #expect(throws: error) {
            try FontFace(data: Data(bytes))
        }
    }

    @Test(arguments: ["head", "hhea", "maxp", "hmtx"])
    func `rejects font missing a table`(tag: String) throws {
        let data = try Data.roboto(renamingTable: tag)
        #expect(throws: FontFaceError.missingTable(tag)) {
            try FontFace(data: data)
        }
    }

    @Test(arguments: [
        // too short for even fsSelection: weight and italic fall back to defaults and head
        (40, false, false),
        // version 0 without the typographic metrics, as some old fonts have
        (70, false, false),
        // the typographic metrics, but cut short of version 2's cap and x-height
        (80, true, false),
        (89, true, false),
        (90, true, true),
    ])
    func `truncated OS-2 table reads only the fields it holds`(length: Int, typographic: Bool, version2: Bool) throws {
        let font = try FontFace(data: Data.roboto(settingLengthOf: "OS/2", to: length))
        #expect((font.typographicAscender != nil) == typographic)
        #expect((font.typographicDescender != nil) == typographic)
        #expect((font.typographicLineGap != nil) == typographic)
        #expect((font.capHeight != nil) == version2)
        #expect((font.xHeight != nil) == version2)
        if typographic {
            #expect(font.typographicAscender == 1536)
        }
        if version2 {
            #expect(font.capHeight == 1456)
        }
        #expect(font.weight == 400)
        #expect(!font.isItalic)
    }

    @Test
    func `OS-2 table before version 2 has no cap or x-height`() throws {
        var data = try Data.roboto(settingLengthOf: "OS/2", to: 96)
        let os2 = try #require(FontFace.readTableDirectory(data)["OS/2"])
        data[os2.lowerBound] = 0
        data[os2.lowerBound + 1] = 1
        let font = try FontFace(data: data)
        #expect(font.typographicAscender == 1536)
        #expect(font.capHeight == nil)
        #expect(font.xHeight == nil)
    }

    @Test(arguments: ["glyf", "loca"])
    func `font missing TrueType outlines reads without them`(tag: String) throws {
        let font = try FontFace(data: Data.roboto(renamingTable: tag))
        #expect(font.outlineFormat == .none)
        #expect(font.postScriptName == "RobotoRegular")
        let glyph = try #require(font.glyph(for: "A"))
        #expect(font.advance(of: glyph) > 0)
        #if !canImport(CoreText)
        #expect(font.outline(of: glyph).isEmpty)
        #endif
        #expect(font.layout("AO").glyphs.count == 2)
    }

    @Test
    func `rejects font with no units per em`() {
        var font = TestFont()
        font.unitsPerEm = 0
        #expect(throws: FontFaceError.invalidData) {
            try FontFace(data: font.data)
        }
    }

    #if !canImport(CoreText)
    @Test
    func `reads a hand-built square`() throws {
        let font = try FontFace(data: TestFont(glyphs: [[], .square]).data)
        let point = GlyphOutline.Point.init
        #expect(
            font.outline(of: GlyphID(1)).segments == [
                .move(to: point(0, 0)),
                .line(to: point(100, 0)),
                .line(to: point(100, 100)),
                .line(to: point(0, 100)),
                .close,
            ]
        )
    }
    #endif

    @Test
    func `glyph the font doesn't have reads as empty`() throws {
        let font = try FontFace.load("Roboto-Regular.ttf")
        let glyph = GlyphID(UInt16(font.glyphCount))
        #expect(font.advance(of: glyph) == 0)
        #if !canImport(CoreText)
        #expect(font.outline(of: glyph).isEmpty)
        #endif
    }

    #if !canImport(CoreText)
    @Test
    func `composite glyph that repeats itself stops`() throws {
        // glyph 0 is 64 copies of itself: nested 8 deep that would be 64^8 components to place
        let components: [UInt8] = (0..<64).flatMap { index -> [UInt8] in
            // MORE_COMPONENTS (until the last) | ARGS_ARE_XY_VALUES, glyph 0, byte offsets 0, 0
            let flags: UInt16 = index < 63 ? 0x0022 : 0x0002
            return bigEndian(flags) + bigEndian(UInt16(0)) + [0, 0]
        }
        let glyph: [UInt8] = bigEndian(UInt16(0xFFFF)) + [UInt8](repeating: 0, count: 8) + components
        let font = try FontFace(data: TestFont(glyphs: [glyph]).data)

        #expect(font.outline(of: .notdef).isEmpty)
    }
    #endif

    @Test
    func `format 12 cmap claiming more groups than it has`() throws {
        // a format 12 subtable with numGroups 0xFFFFFFFF and one group mapping "A" to glyph 1
        let subtable =
            bigEndian(UInt16(12)) + bigEndian(UInt16(0)) + bigEndian(UInt32(28)) + bigEndian(UInt32(0))
            + bigEndian(UInt32(0xFFFF_FFFF)) + bigEndian(UInt32(0x41)) + bigEndian(UInt32(0x41))
            + bigEndian(UInt32(1))
        // version 0, one encoding record: Windows (3), Unicode full repertoire (10), at offset 12
        let cmap =
            bigEndian(UInt16(0)) + bigEndian(UInt16(1)) + bigEndian(UInt16(3)) + bigEndian(UInt16(10))
            + bigEndian(UInt32(12)) + subtable
        let font = try FontFace(data: TestFont(glyphs: [[], .square], cmap: cmap).data)

        #expect(font.glyph(for: "A") == GlyphID(1))
        #expect(font.glyph(for: "B") == nil)
        #expect(font.glyph(for: "😀") == nil)
    }
}

// MARK: - Font Builder

/// A TrueType font of the tables `FontFace` needs, with short `loca` offsets
private struct TestFont {
    var unitsPerEm: UInt16 = 1000
    var glyphs: [[UInt8]] = [[]]
    var cmap: [UInt8]?

    var data: Data {
        var head = [UInt8](repeating: 0, count: 54)
        head.replaceSubrange(18..<20, with: bigEndian(unitsPerEm))
        var hhea = [UInt8](repeating: 0, count: 36)
        hhea.replaceSubrange(34..<36, with: bigEndian(UInt16(1)))  // numberOfHMetrics
        let maxp = bigEndian(UInt32(0x0000_5000)) + bigEndian(UInt16(glyphs.count))
        let hmtx = bigEndian(UInt16(500)) + bigEndian(UInt16(0))

        var glyf = [UInt8]()
        var loca = bigEndian(UInt16(0))
        for glyph in glyphs {
            glyf += glyph + (glyph.count.isMultiple(of: 2) ? [] : [0])
            loca += bigEndian(UInt16(glyf.count / 2))
        }

        var tables = [("head", head), ("hhea", hhea), ("maxp", maxp), ("hmtx", hmtx), ("loca", loca), ("glyf", glyf)]
        if let cmap {
            tables.append(("cmap", cmap))
        }

        var font = bigEndian(UInt32(0x0001_0000)) + bigEndian(UInt16(tables.count)) + [UInt8](repeating: 0, count: 6)
        var offset = font.count + tables.count * 16
        var contents = [UInt8]()
        for (tag, table) in tables {
            font += Array(tag.utf8) + bigEndian(UInt32(0)) + bigEndian(UInt32(offset)) + bigEndian(UInt32(table.count))
            let padded = table + [UInt8](repeating: 0, count: (4 - table.count % 4) % 4)
            contents += padded
            offset += padded.count
        }
        return Data(font + contents)
    }
}

private extension Data {

    /// Roboto-Regular.ttf with a table renamed in the table directory, so it reads as missing
    static func roboto(renamingTable tag: String) throws -> Data {
        var data = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        let directory = data.prefix(12 + 16 * Int(data[5]))
        let range = try #require(directory.firstRange(of: Data(tag.utf8)))
        data.replaceSubrange(range, with: Data("none".utf8))
        return data
    }

    /// Roboto-Regular.ttf with the length of a table changed in the table directory
    static func roboto(settingLengthOf tag: String, to length: Int) throws -> Data {
        var data = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        let directory = data.prefix(12 + 16 * Int(data[5]))
        let range = try #require(directory.firstRange(of: Data(tag.utf8)))
        let offset = range.lowerBound + 12
        data.replaceSubrange(
            offset..<(offset + 4),
            with: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: length >> $0) }
        )
        return data
    }
}

private extension [UInt8] {
    /// A square from (0, 0) to (100, 100), one contour of four on-curve points
    static var square: [UInt8] {
        let header = bigEndian(UInt16(1)) + [UInt8](repeating: 0, count: 8)
        // endPtsOfContours, instructionLength, flags (on curve, 16-bit coordinates)
        let points = bigEndian(UInt16(3)) + bigEndian(UInt16(0)) + [0x01, 0x01, 0x01, 0x01]
        let xs = [0, 100, 0, -100].flatMap { bigEndian(UInt16(bitPattern: Int16($0))) }
        let ys = [0, 0, 100, 0].flatMap { bigEndian(UInt16(bitPattern: Int16($0))) }
        return header + points + xs + ys
    }
}

private func bigEndian(_ value: UInt16) -> [UInt8] {
    [UInt8(value >> 8), UInt8(value & 0xFF)]
}

private func bigEndian(_ value: UInt32) -> [UInt8] {
    [UInt8(value >> 24), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
}
