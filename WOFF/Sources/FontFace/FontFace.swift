//
//  FontFace.swift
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

package import Foundation

/// The metrics, names, glyphs and outlines of a font, read straight from its tables.
///
/// It needs no CoreText, CoreGraphics or Compression, so it works on Linux too. It reads TrueType and OpenType
/// fonts, and WOFF and WOFF2 fonts where they can be decompressed. Metrics, names, glyphs and layout work for every
/// font; outlines are read only from the TrueType `glyf` table (see ``outlineFormat``). There is no hinting.
package struct FontFace: Sendable {

    /// The font units in one em
    package let unitsPerEm: Int
    /// The `hhea` ascender, in font units above the baseline
    package let ascender: Int
    /// The `hhea` descender, in font units; negative below the baseline
    package let descender: Int
    /// The `hhea` line gap, in font units: the space between one line's descender and the next line's ascender
    package let lineGap: Int
    /// The `OS/2` typographic ascender (`sTypoAscender`), in font units above the baseline; nil when the font has no
    /// `OS/2` table or it's too short to hold it
    package let typographicAscender: Int?
    /// The `OS/2` typographic descender (`sTypoDescender`), in font units; negative below the baseline. Nil when the
    /// font has no `OS/2` table or it's too short to hold it
    package let typographicDescender: Int?
    /// The `OS/2` typographic line gap (`sTypoLineGap`), in font units; nil when the font has no `OS/2` table or it's
    /// too short to hold it
    package let typographicLineGap: Int?
    /// The height of capital letters (`OS/2` `sCapHeight`), in font units above the baseline; nil when the font has
    /// no `OS/2` table, or one before version 2
    package let capHeight: Int?
    /// The height of lowercase letters such as x (`OS/2` `sxHeight`), in font units above the baseline; nil when the
    /// font has no `OS/2` table, or one before version 2
    package let xHeight: Int?
    /// The `OS/2` weight class, from 100 (thin) to 900 (black); when the font has no `OS/2` table, 700 if `head` marks
    /// it bold, otherwise 400
    package let weight: Int
    /// The `OS/2` width class, from 1 (ultra-condensed) to 9 (ultra-expanded), where 5 is normal; when the font has no
    /// `OS/2` table, 3 if `head` marks it condensed or 7 if extended, otherwise 5
    package let width: Int
    /// Whether `OS/2` marks the font italic or oblique, or `head` marks it italic when there is no `OS/2`
    package let isItalic: Bool
    /// The typographic family name (name ID 16), or else the family name (name ID 1)
    package let familyName: String?
    /// The full name (name ID 4)
    package let fullName: String?
    /// The PostScript name (name ID 6)
    package let postScriptName: String?
    /// The number of glyphs in the font, from `maxp`
    package let glyphCount: Int
    /// The kind of outlines the font has, and so whether ``outline(of:)`` can read them
    package let outlineFormat: OutlineFormat

    /// The kind of outlines a font has
    package enum OutlineFormat: Hashable, Sendable {
        /// TrueType quadratic outlines in the `glyf` table, which ``FontFace/outline(of:)`` reads
        case trueType
        /// PostScript outlines in a `CFF ` or `CFF2` table, which are not read: ``FontFace/outline(of:)`` is empty
        case cff
        /// No outlines that can be read, such as a font of `sbix` or `CBDT` bitmaps: ``FontFace/outline(of:)`` is
        /// empty
        case none
    }

    /// The font's bytes and where its tables are, in a class so that describing a font doesn't list every byte
    final class Storage: Sendable {
        /// The TrueType or OpenType bytes, kept as given so that a memory-mapped font stays mapped
        let bytes: Data
        /// The `glyf` and `loca` tables, when the font has TrueType outlines
        let trueTypeOutlines: TrueTypeOutlines?
        let hmtx: Range<Int>
        let characterMap: CharacterMap?
        let numberOfHMetrics: Int

        init(
            bytes: Data,
            trueTypeOutlines: TrueTypeOutlines?,
            hmtx: Range<Int>,
            characterMap: CharacterMap?,
            numberOfHMetrics: Int
        ) {
            self.bytes = bytes
            self.trueTypeOutlines = trueTypeOutlines
            self.hmtx = hmtx
            self.characterMap = characterMap
            self.numberOfHMetrics = numberOfHMetrics
        }

        func withReader<Result>(_ body: (borrowing SFNTReader) -> Result) -> Result {
            body(SFNTReader(bytes: bytes.span))
        }
    }

    let storage: Storage

    var hmtx: Range<Int> { storage.hmtx }
    var characterMap: CharacterMap? { storage.characterMap }
    var numberOfHMetrics: Int { storage.numberOfHMetrics }

    /// Reads a TrueType (`.ttf`), OpenType (`.otf`), WOFF or WOFF2 font.
    ///
    /// - Throws: ``FontFaceError`` when the data is not a font this can read.
    package init(data: Data) throws(FontFaceError) {
        try self.init(sfnt: Self.decodeSFNT(data))
    }

    /// Reads a TrueType (`.ttf`), OpenType (`.otf`), WOFF or WOFF2 font file, memory-mapped.
    ///
    /// - Throws: ``FontFaceError/resourceNotFound(_:)`` when the file can't be read, or another ``FontFaceError``
    ///   when it is not a font this can read.
    package init(contentsOf url: URL) throws(FontFaceError) {
        let data: Data
        do {
            data = try Data(contentsOf: url, options: .mappedIfSafe)
        } catch {
            throw .resourceNotFound(url.lastPathComponent)
        }
        try self.init(sfnt: Self.decodeSFNT(data))
    }

    /// Reads a TrueType or OpenType font from its bytes, already decoded from WOFF or WOFF2.
    init(sfnt bytes: Data) throws(FontFaceError) {
        let tables = try Self.readTableDirectory(bytes)
        func table(_ tag: String, minimum: Int = 0) throws(FontFaceError) -> Range<Int> {
            guard let range = tables[tag], range.count >= minimum else { throw .missingTable(tag) }
            return range
        }

        // only what metrics and layout need: outlines are optional
        let head = try table("head", minimum: 54)
        let hhea = try table("hhea", minimum: 36)
        let maxp = try table("maxp", minimum: 6)
        let hmtx = try table("hmtx")

        let reader = SFNTReader(bytes: bytes.span)
        // OS/2 fields by the length of table that holds them: version 0 has fsSelection by 64 bytes and the
        // typographic metrics by 74; version 2 adds sxHeight and sCapHeight at 86 and 88
        let os2Table = tables["OS/2"]
        let os2 = os2Table.flatMap { $0.count >= 64 ? $0 : nil }
        let typographic = os2Table.flatMap { $0.count >= 74 ? $0.lowerBound : nil }
        let version2 = os2Table.flatMap {
            $0.count >= 90 && reader.uint16(at: $0.lowerBound) >= 2 ? $0.lowerBound : nil
        }
        // head macStyle: bit 0 bold, bit 1 italic, bit 5 condensed, bit 6 extended
        let macStyle = reader.uint16(at: head.lowerBound + 44)
        let fields = (
            unitsPerEm: reader.uint16(at: head.lowerBound + 18),
            // head indexToLocFormat: 1 for long loca offsets
            isLongLoca: reader.int16(at: head.lowerBound + 50) == 1,
            ascender: reader.int16(at: hhea.lowerBound + 4),
            descender: reader.int16(at: hhea.lowerBound + 6),
            lineGap: reader.int16(at: hhea.lowerBound + 8),
            typographicAscender: typographic.map { reader.int16(at: $0 + 68) },
            typographicDescender: typographic.map { reader.int16(at: $0 + 70) },
            typographicLineGap: typographic.map { reader.int16(at: $0 + 72) },
            xHeight: version2.map { reader.int16(at: $0 + 86) },
            capHeight: version2.map { reader.int16(at: $0 + 88) },
            numberOfHMetrics: reader.uint16(at: hhea.lowerBound + 34),
            glyphCount: reader.uint16(at: maxp.lowerBound + 4),
            // OS/2 usWeightClass, else head macStyle
            weight: os2.map { reader.uint16(at: $0.lowerBound + 4) } ?? (macStyle & 0x1 != 0 ? 700 : 400),
            // OS/2 usWidthClass, else head macStyle
            width: os2.map { reader.uint16(at: $0.lowerBound + 6) }
                ?? (macStyle & 0x20 != 0 ? 3 : macStyle & 0x40 != 0 ? 7 : 5),
            // OS/2 fsSelection bit 0 ITALIC or bit 9 OBLIQUE, else head macStyle
            isItalic: os2.map { reader.uint16(at: $0.lowerBound + 62) & 0x201 != 0 } ?? (macStyle & 0x2 != 0),
            characterMap: tables["cmap"].flatMap { Self.findCharacterMap(in: $0, reader: reader) },
            names: tables["name"].map { Self.readNames(in: $0, reader: reader) } ?? [:]
        )
        guard fields.unitsPerEm > 0, fields.glyphCount > 0, fields.numberOfHMetrics > 0 else { throw .invalidData }

        let trueTypeOutlines = tables["glyf"].flatMap { glyf in
            tables["loca"].map { TrueTypeOutlines(glyf: glyf, loca: $0, isLongLoca: fields.isLongLoca) }
        }
        if trueTypeOutlines != nil {
            self.outlineFormat = .trueType
        } else if tables["CFF "] != nil || tables["CFF2"] != nil {
            self.outlineFormat = .cff
        } else {
            self.outlineFormat = .none
        }
        self.storage = Storage(
            bytes: bytes,
            trueTypeOutlines: trueTypeOutlines,
            hmtx: hmtx,
            characterMap: fields.characterMap,
            numberOfHMetrics: fields.numberOfHMetrics
        )
        self.unitsPerEm = fields.unitsPerEm
        self.ascender = fields.ascender
        self.descender = fields.descender
        self.lineGap = fields.lineGap
        self.typographicAscender = fields.typographicAscender
        self.typographicDescender = fields.typographicDescender
        self.typographicLineGap = fields.typographicLineGap
        self.capHeight = fields.capHeight
        self.xHeight = fields.xHeight
        self.glyphCount = fields.glyphCount
        self.weight = fields.weight
        // a class outside 1 to 9 is not a width
        self.width = (1...9).contains(fields.width) ? fields.width : 5
        self.isItalic = fields.isItalic
        self.familyName = fields.names[16] ?? fields.names[1]
        self.fullName = fields.names[4]
        self.postScriptName = fields.names[6]
    }

    /// The glyph the font draws for a scalar, or nil when it has none
    package func glyph(for scalar: Unicode.Scalar) -> GlyphID? {
        guard let characterMap else { return nil }
        let glyph = storage.withReader { reader in
            switch characterMap.format {
            case .segmentMapping:
                Self.lookupFormat4(Int(scalar.value), at: characterMap.offset, reader: reader)
            case .segmentedCoverage:
                Self.lookupFormat12(Int(scalar.value), at: characterMap.offset, reader: reader)
            }
        }
        guard glyph > 0, glyph < glyphCount else { return nil }
        return GlyphID(UInt16(glyph))
    }

    /// How far a glyph moves the pen, in font units; 0 for a glyph the font doesn't have
    package func advance(of glyph: GlyphID) -> Int {
        guard Int(glyph.rawValue) < glyphCount else { return 0 }
        // glyphs past the last metric share its advance
        let index = min(Int(glyph.rawValue), numberOfHMetrics - 1)
        let offset = hmtx.lowerBound + index * 4
        guard offset + 2 <= hmtx.upperBound else { return 0 }
        return storage.withReader { $0.uint16(at: offset) }
    }

    #if !canImport(CoreText)
    /// The outline of a glyph, in font units with y up. The components of a composite glyph are placed by their
    /// offsets and transforms. Empty for a glyph with no outline, like a space, or one the font doesn't have, and for
    /// every glyph of a font whose ``outlineFormat`` is not ``OutlineFormat/trueType``: CFF and bitmap outlines are not
    /// read.
    package func outline(of glyph: GlyphID) -> GlyphOutline {
        var segments = [GlyphOutline.Segment]()
        var budget = OutlineBudget()
        storage.withReader { reader in
            appendOutline(
                of: Int(glyph.rawValue),
                reader: reader,
                transform: .identity,
                depth: 0,
                budget: &budget,
                to: &segments
            )
        }
        return GlyphOutline(segments: segments)
    }
    #endif

    /// Lays out `text` on one line: each Unicode scalar becomes the glyph `cmap` maps it to, placed after the last
    /// by its advance width. There is no kerning, no ligatures or other GSUB/GPOS features, no mark positioning and
    /// no bidirectional reordering.
    /// - Parameters:
    ///   - text: The text to lay out.
    ///   - size: The font size to scale positions and advances to, or nil to keep them in font units.
    package func layout(_ text: String, size: Double? = nil) -> TextLayout {
        let scale = size.map { $0 / Double(unitsPerEm) } ?? 1
        var glyphs = [TextLayout.Glyph]()
        var missing = [Unicode.Scalar]()
        var seen = Set<Unicode.Scalar>()
        var pen = 0
        for index in text.unicodeScalars.indices {
            let scalar = text.unicodeScalars[index]
            let glyph = self.glyph(for: scalar)
            if glyph == nil, seen.insert(scalar).inserted {
                missing.append(scalar)
            }
            let id = glyph ?? .notdef
            let advance = advance(of: id)
            glyphs.append(
                TextLayout.Glyph(id: id, x: Double(pen) * scale, advance: Double(advance) * scale, index: index)
            )
            pen += advance
        }
        return TextLayout(glyphs: glyphs, width: Double(pen) * scale, missing: missing)
    }
}

// MARK: - sfnt

extension FontFace {

    /// The TrueType or OpenType bytes of the font in `data`, decompressing WOFF and WOFF2. TrueType and OpenType
    /// data is returned as it is, so that memory-mapped data stays mapped.
    static func decodeSFNT(_ data: Data) throws(FontFaceError) -> Data {
        // the decoders read from index 0, which a slice of other data doesn't start at
        let data = data.startIndex == 0 ? data : data.withUnsafeBytes { Data($0) }
        guard data.count >= 4 else { throw .invalidData }
        let signature = UInt32(data[0]) << 24 | UInt32(data[1]) << 16 | UInt32(data[2]) << 8 | UInt32(data[3])
        switch signature {
        case 0x0001_0000, 0x7472_7565, 0x4F54_544F:  // TrueType, Apple TrueType ('true'), OpenType (OTTO)
            return data
        case 0x774F_4646:  // wOFF
            do { return try WOFF(data: data).fontData } catch { throw .invalidData }
        case 0x774F_4632:  // wOF2
            do { return try WOFF2(data: data).fontData } catch { throw .invalidData }
        default:  // including ttcf, a TrueType collection
            throw .unsupportedFormat
        }
    }

    /// The range of each table in `data` by tag, leaving out tables that don't lie inside it
    static func readTableDirectory(_ data: Data) throws(FontFaceError) -> [String: Range<Int>] {
        let ttf: TTF
        do { ttf = try TTF(data: data) } catch { throw .invalidData }
        var tables = [String: Range<Int>]()
        for table in ttf.tables {
            guard let range = data.byteRange(offset: table.offset, length: table.length) else { continue }
            tables[table.tag] = range
        }
        return tables
    }
}
