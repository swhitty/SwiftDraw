//
//  TrueTypeFont.swift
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

package import Foundation

/// The glyph outlines, advances and names of a TrueType font, read straight from its tables, for
/// platforms without CoreText. Deliberately crude: one glyph per character from `cmap`, advances from
/// `hmtx`, no shaping, kerning or hinting. Fonts with CFF outlines (no `glyf` table) are not read.
package struct TrueTypeFont: Sendable {

    package let unitsPerEm: Int
    /// `hhea` ascender and descender (descender is negative), in font units
    package let ascender: Int
    package let descender: Int
    /// `OS/2` usWeightClass, 400 when the font has no OS/2 table
    package let weight: Int
    package let isItalic: Bool
    /// Typographic family (name ID 16), or the family (name ID 1)
    package let familyName: String?
    package let fullName: String?
    package let postScriptName: String?

    private let bytes: [UInt8]
    private let glyf: Range<Int>
    private let loca: Range<Int>
    private let hmtx: Range<Int>
    private let cmap: (offset: Int, format: Int)?
    private let numGlyphs: Int
    private let numberOfHMetrics: Int
    private let isLongLoca: Bool

    package enum Error: Swift.Error, Equatable {
        case missingTable(String)
        case unsupportedOutlines
        case invalid
    }

    /// One step of a glyph outline, in font units with y up
    package enum Segment: Equatable, Sendable {
        case move(x: Double, y: Double)
        case line(x: Double, y: Double)
        case quad(x: Double, y: Double, cx: Double, cy: Double)
        case close
    }

    package init(data: Data) throws {
        let ttf = try TTF(data: data)
        let bytes = [UInt8](data)
        var tables = [String: Range<Int>]()
        for table in ttf.tables {
            let start = Int(table.offset)
            let end = start + Int(table.length)
            guard start <= end, end <= bytes.count else { continue }
            tables[table.tag] = start..<end
        }
        func table(_ tag: String, minimum: Int = 0) throws -> Range<Int> {
            guard let range = tables[tag], range.count >= minimum else { throw Error.missingTable(tag) }
            return range
        }
        let reader = Reader(bytes: bytes)

        guard tables["glyf"] != nil else {
            throw tables["CFF "] != nil || tables["CFF2"] != nil
                ? Error.unsupportedOutlines : Error.missingTable("glyf")
        }
        let head = try table("head", minimum: 54)
        let hhea = try table("hhea", minimum: 36)
        let maxp = try table("maxp", minimum: 6)

        self.bytes = bytes
        self.glyf = try table("glyf")
        self.loca = try table("loca")
        self.hmtx = try table("hmtx")
        self.unitsPerEm = reader.uint16(at: head.lowerBound + 18)
        self.isLongLoca = reader.int16(at: head.lowerBound + 50) == 1
        self.ascender = reader.int16(at: hhea.lowerBound + 4)
        self.descender = reader.int16(at: hhea.lowerBound + 6)
        self.numberOfHMetrics = reader.uint16(at: hhea.lowerBound + 34)
        self.numGlyphs = reader.uint16(at: maxp.lowerBound + 4)
        guard unitsPerEm > 0, numGlyphs > 0, numberOfHMetrics > 0 else { throw Error.invalid }

        if let os2 = tables["OS/2"], os2.count >= 64 {
            self.weight = reader.uint16(at: os2.lowerBound + 4)
            // fsSelection bit 0 ITALIC, bit 9 OBLIQUE
            let selection = reader.uint16(at: os2.lowerBound + 62)
            self.isItalic = selection & 0x201 != 0
        } else {
            self.weight = 400
            // macStyle bit 1
            self.isItalic = reader.uint16(at: head.lowerBound + 44) & 0x2 != 0
        }

        self.cmap = tables["cmap"].flatMap { Self.findCharacterMap(in: $0, reader: reader) }

        let names = tables["name"].map { Self.readNames(in: $0, reader: reader) } ?? [:]
        self.familyName = names[16] ?? names[1]
        self.fullName = names[4]
        self.postScriptName = names[6]
    }

    /// The glyph of a character, 0 (`.notdef`) when the font has none
    package func glyph(for scalar: Unicode.Scalar) -> UInt16 {
        guard let cmap else { return 0 }
        let reader = Reader(bytes: bytes)
        let code = Int(scalar.value)
        switch cmap.format {
        case 4:
            return Self.lookupFormat4(code, at: cmap.offset, reader: reader)
        case 12:
            return Self.lookupFormat12(code, at: cmap.offset, reader: reader)
        default:
            return 0
        }
    }

    /// The advance width of a glyph, in font units
    package func advance(of glyph: UInt16) -> Int {
        let index = min(Int(glyph), numberOfHMetrics - 1)
        let offset = hmtx.lowerBound + index * 4
        guard offset + 2 <= hmtx.upperBound else { return 0 }
        return Reader(bytes: bytes).uint16(at: offset)
    }

    /// The outline of a glyph in font units, y up: quadratic contours, components of composite glyphs
    /// placed by their offsets and transforms. Empty for a glyph with no outline (a space).
    package func outline(of glyph: UInt16) -> [Segment] {
        var segments = [Segment]()
        appendOutline(of: Int(glyph), transform: .identity, depth: 0, to: &segments)
        return segments
    }
}

// MARK: - glyf

private extension TrueTypeFont {

    struct Transform {
        var a = 1.0, b = 0.0, c = 0.0, d = 1.0, tx = 0.0, ty = 0.0
        static let identity = Transform()

        func apply(_ x: Double, _ y: Double) -> (x: Double, y: Double) {
            (a * x + c * y + tx, b * x + d * y + ty)
        }

        /// `other` applied first, then self
        func concatenating(_ other: Transform) -> Transform {
            Transform(
                a: a * other.a + c * other.b,
                b: b * other.a + d * other.b,
                c: a * other.c + c * other.d,
                d: b * other.c + d * other.d,
                tx: a * other.tx + c * other.ty + tx,
                ty: b * other.tx + d * other.ty + ty
            )
        }
    }

    /// The bytes of a glyph in `glyf`, nil when it has none
    func glyphRange(_ glyph: Int) -> Range<Int>? {
        guard glyph >= 0, glyph < numGlyphs else { return nil }
        let reader = Reader(bytes: bytes)
        let start: Int
        let end: Int
        if isLongLoca {
            let offset = loca.lowerBound + glyph * 4
            guard offset + 8 <= loca.upperBound else { return nil }
            start = reader.uint32(at: offset)
            end = reader.uint32(at: offset + 4)
        } else {
            let offset = loca.lowerBound + glyph * 2
            guard offset + 4 <= loca.upperBound else { return nil }
            start = reader.uint16(at: offset) * 2
            end = reader.uint16(at: offset + 2) * 2
        }
        guard start < end, glyf.lowerBound + end <= glyf.upperBound else { return nil }
        return (glyf.lowerBound + start)..<(glyf.lowerBound + end)
    }

    func appendOutline(of glyph: Int, transform: Transform, depth: Int, to segments: inout [Segment]) {
        guard depth < 8, let range = glyphRange(glyph), range.count >= 10 else { return }
        let reader = Reader(bytes: bytes, limit: range.upperBound)
        let contourCount = reader.int16(at: range.lowerBound)
        if contourCount >= 0 {
            appendSimpleOutline(
                contourCount,
                at: range.lowerBound + 10,
                reader: reader,
                transform: transform,
                to: &segments
            )
        } else {
            appendCompositeOutline(
                at: range.lowerBound + 10,
                reader: reader,
                transform: transform,
                depth: depth,
                to: &segments
            )
        }
    }

    func appendSimpleOutline(
        _ contourCount: Int,
        at start: Int,
        reader: Reader,
        transform: Transform,
        to segments: inout [Segment]
    ) {
        var offset = start
        var ends = [Int]()
        for _ in 0..<contourCount {
            ends.append(reader.uint16(at: offset))
            offset += 2
        }
        guard let last = ends.last, reader.contains(offset + 2) else { return }
        let pointCount = last + 1
        offset += 2 + reader.uint16(at: offset)

        var flags = [UInt8]()
        flags.reserveCapacity(pointCount)
        while flags.count < pointCount {
            guard reader.contains(offset + 1) else { return }
            let flag = reader.uint8(at: offset)
            offset += 1
            flags.append(flag)
            if flag & 0x08 != 0 {
                guard reader.contains(offset + 1) else { return }
                let repeats = reader.uint8(at: offset)
                offset += 1
                flags.append(contentsOf: repeatElement(flag, count: min(Int(repeats), pointCount - flags.count)))
            }
        }

        func readCoordinates(short: UInt8, same: UInt8) -> [Int]? {
            var values = [Int]()
            values.reserveCapacity(pointCount)
            var value = 0
            for flag in flags {
                if flag & short != 0 {
                    guard reader.contains(offset + 1) else { return nil }
                    let delta = reader.uint8(at: offset)
                    offset += 1
                    value += flag & same != 0 ? Int(delta) : -Int(delta)
                } else if flag & same == 0 {
                    guard reader.contains(offset + 2) else { return nil }
                    value += reader.int16(at: offset)
                    offset += 2
                }
                values.append(value)
            }
            return values
        }
        guard let xs = readCoordinates(short: 0x02, same: 0x10),
            let ys = readCoordinates(short: 0x04, same: 0x20)
        else { return }

        var contourStart = 0
        for end in ends {
            guard end >= contourStart, end < pointCount else { return }
            let points = (contourStart...end).map { index in
                let p = transform.apply(Double(xs[index]), Double(ys[index]))
                return (x: p.x, y: p.y, onCurve: flags[index] & 0x01 != 0)
            }
            Self.appendContour(points, to: &segments)
            contourStart = end + 1
        }
    }

    /// A contour of on- and off-curve points as quadratic segments: two off-curve points in a row
    /// have an implied on-curve point midway between them.
    static func appendContour(_ points: [(x: Double, y: Double, onCurve: Bool)], to segments: inout [Segment]) {
        guard points.count > 1 else { return }
        // start on an on-curve point, or midway between the first two off-curve ones
        let first = points.firstIndex(where: \.onCurve)
        let start: (x: Double, y: Double)
        let ordered: ArraySlice<(x: Double, y: Double, onCurve: Bool)>
        if let first {
            start = (points[first].x, points[first].y)
            ordered = (points[(first + 1)...] + points[...first])[...]
        } else {
            start = ((points[0].x + points[1].x) / 2, (points[0].y + points[1].y) / 2)
            ordered = (points[1...] + [points[0]])[...]
        }
        segments.append(.move(x: start.x, y: start.y))
        var control: (x: Double, y: Double)?
        for point in ordered {
            if point.onCurve {
                if let c = control {
                    segments.append(.quad(x: point.x, y: point.y, cx: c.x, cy: c.y))
                } else {
                    segments.append(.line(x: point.x, y: point.y))
                }
                control = nil
            } else {
                if let c = control {
                    let mid = ((c.x + point.x) / 2, (c.y + point.y) / 2)
                    segments.append(.quad(x: mid.0, y: mid.1, cx: c.x, cy: c.y))
                }
                control = (point.x, point.y)
            }
        }
        if let c = control {
            segments.append(.quad(x: start.x, y: start.y, cx: c.x, cy: c.y))
        } else if segments.last == .line(x: start.x, y: start.y) {
            // closing the contour draws that line
            segments.removeLast()
        }
        segments.append(.close)
    }

    func appendCompositeOutline(
        at start: Int,
        reader: Reader,
        transform: Transform,
        depth: Int,
        to segments: inout [Segment]
    ) {
        var offset = start
        while reader.contains(offset + 4) {
            let flags = reader.uint16(at: offset)
            let component = reader.uint16(at: offset + 2)
            offset += 4
            var local = Transform()
            if flags & 0x0001 != 0 {  // ARG_1_AND_2_ARE_WORDS
                guard reader.contains(offset + 4) else { return }
                local.tx = Double(reader.int16(at: offset))
                local.ty = Double(reader.int16(at: offset + 2))
                offset += 4
            } else {
                guard reader.contains(offset + 2) else { return }
                local.tx = Double(Int8(bitPattern: reader.uint8(at: offset)))
                local.ty = Double(Int8(bitPattern: reader.uint8(at: offset + 1)))
                offset += 2
            }
            // ARGS_ARE_XY_VALUES unset: the arguments are points to match, which this reader ignores
            if flags & 0x0002 == 0 {
                local.tx = 0
                local.ty = 0
            }
            func f2dot14(_ at: Int) -> Double { Double(reader.int16(at: at)) / 16384 }
            if flags & 0x0008 != 0 {  // WE_HAVE_A_SCALE
                guard reader.contains(offset + 2) else { return }
                local.a = f2dot14(offset)
                local.d = local.a
                offset += 2
            } else if flags & 0x0040 != 0 {  // WE_HAVE_AN_X_AND_Y_SCALE
                guard reader.contains(offset + 4) else { return }
                local.a = f2dot14(offset)
                local.d = f2dot14(offset + 2)
                offset += 4
            } else if flags & 0x0080 != 0 {  // WE_HAVE_A_TWO_BY_TWO
                guard reader.contains(offset + 8) else { return }
                local.a = f2dot14(offset)
                local.b = f2dot14(offset + 2)
                local.c = f2dot14(offset + 4)
                local.d = f2dot14(offset + 6)
                offset += 8
            }
            appendOutline(
                of: component,
                transform: transform.concatenating(local),
                depth: depth + 1,
                to: &segments
            )
            guard flags & 0x0020 != 0 else { return }  // MORE_COMPONENTS
        }
    }
}

// MARK: - cmap

private extension TrueTypeFont {

    /// The best Unicode subtable: format 12 (all of Unicode) before format 4 (the BMP)
    static func findCharacterMap(in table: Range<Int>, reader: Reader) -> (offset: Int, format: Int)? {
        guard table.count >= 4 else { return nil }
        let count = reader.uint16(at: table.lowerBound + 2)
        var best: (offset: Int, format: Int, rank: Int)?
        for index in 0..<count {
            let record = table.lowerBound + 4 + index * 8
            guard record + 8 <= table.upperBound else { break }
            let platform = reader.uint16(at: record)
            let encoding = reader.uint16(at: record + 2)
            let offset = table.lowerBound + reader.uint32(at: record + 4)
            guard offset + 2 <= table.upperBound else { continue }
            // Unicode platform, or Windows Unicode BMP (1) and full repertoire (10)
            guard platform == 0 || (platform == 3 && (encoding == 1 || encoding == 10)) else { continue }
            let format = reader.uint16(at: offset)
            let rank: Int
            switch format {
            case 12: rank = 2
            case 4: rank = 1
            default: continue
            }
            if rank > best?.rank ?? 0 {
                best = (offset, format, rank)
            }
        }
        return best.map { ($0.offset, $0.format) }
    }

    static func lookupFormat4(_ code: Int, at offset: Int, reader: Reader) -> UInt16 {
        guard code <= 0xFFFF, reader.contains(offset + 14) else { return 0 }
        let segCount = reader.uint16(at: offset + 6) / 2
        let ends = offset + 14
        let starts = ends + segCount * 2 + 2
        let deltas = starts + segCount * 2
        let rangeOffsets = deltas + segCount * 2
        guard reader.contains(rangeOffsets + segCount * 2) else { return 0 }
        for segment in 0..<segCount where code <= reader.uint16(at: ends + segment * 2) {
            let start = reader.uint16(at: starts + segment * 2)
            guard code >= start else { return 0 }
            let delta = reader.uint16(at: deltas + segment * 2)
            let rangeOffsetAt = rangeOffsets + segment * 2
            let rangeOffset = reader.uint16(at: rangeOffsetAt)
            if rangeOffset == 0 {
                return UInt16(truncatingIfNeeded: code + delta)
            }
            let glyphAt = rangeOffsetAt + rangeOffset + (code - start) * 2
            guard reader.contains(glyphAt + 2) else { return 0 }
            let glyph = reader.uint16(at: glyphAt)
            return glyph == 0 ? 0 : UInt16(truncatingIfNeeded: glyph + delta)
        }
        return 0
    }

    static func lookupFormat12(_ code: Int, at offset: Int, reader: Reader) -> UInt16 {
        guard reader.contains(offset + 16) else { return 0 }
        let count = reader.uint32(at: offset + 12)
        var lower = 0
        var upper = count
        // groups are sorted by start code
        while lower < upper {
            let mid = (lower + upper) / 2
            let group = offset + 16 + mid * 12
            guard reader.contains(group + 12) else { return 0 }
            let start = reader.uint32(at: group)
            let end = reader.uint32(at: group + 4)
            if code < start {
                upper = mid
            } else if code > end {
                lower = mid + 1
            } else {
                return UInt16(truncatingIfNeeded: reader.uint32(at: group + 8) + code - start)
            }
        }
        return 0
    }
}

// MARK: - name

private extension TrueTypeFont {

    /// The names by ID, English (Windows or Unicode platform, then Macintosh) preferred
    static func readNames(in table: Range<Int>, reader: Reader) -> [Int: String] {
        guard table.count >= 6 else { return [:] }
        let count = reader.uint16(at: table.lowerBound + 2)
        let storage = table.lowerBound + reader.uint16(at: table.lowerBound + 4)
        var names = [Int: (String, rank: Int)]()
        for index in 0..<count {
            let record = table.lowerBound + 6 + index * 12
            guard record + 12 <= table.upperBound else { break }
            let platform = reader.uint16(at: record)
            let language = reader.uint16(at: record + 4)
            let id = reader.uint16(at: record + 6)
            let length = reader.uint16(at: record + 8)
            let start = storage + reader.uint16(at: record + 10)
            guard [1, 4, 6, 16].contains(id), start + length <= table.upperBound else { continue }
            let raw = reader.bytes[start..<(start + length)]
            let string: String
            let rank: Int
            switch platform {
            case 0, 3:
                var units = [UInt16]()
                var index = raw.startIndex
                while index + 1 < raw.endIndex {
                    units.append(UInt16(raw[index]) << 8 | UInt16(raw[index + 1]))
                    index += 2
                }
                string = String(decoding: units, as: UTF16.self)
                rank = platform == 0 || language == 0x409 ? 3 : 1
            case 1:
                // Mac Roman: ASCII names are all that matter here
                string = String(decoding: raw.map { $0 < 0x80 ? $0 : 0x3F }, as: UTF8.self)
                rank = language == 0 ? 2 : 0
            default:
                continue
            }
            if !string.isEmpty, rank >= names[id]?.rank ?? -1 {
                names[id] = (string, rank)
            }
        }
        return names.mapValues(\.0)
    }
}

// MARK: - Reader

/// Big-endian reads that return 0 past the end, so a malformed font reads as an empty one
private struct Reader {
    let bytes: [UInt8]
    var limit: Int

    init(bytes: [UInt8], limit: Int? = nil) {
        self.bytes = bytes
        self.limit = min(limit ?? bytes.count, bytes.count)
    }

    /// Whether the bytes before `end` can be read
    func contains(_ end: Int) -> Bool {
        end <= limit
    }

    func uint8(at offset: Int) -> UInt8 {
        guard offset >= 0, offset < limit else { return 0 }
        return bytes[offset]
    }

    func uint16(at offset: Int) -> Int {
        guard offset >= 0, offset + 2 <= limit else { return 0 }
        return Int(bytes[offset]) << 8 | Int(bytes[offset + 1])
    }

    func int16(at offset: Int) -> Int {
        Int(Int16(truncatingIfNeeded: uint16(at: offset)))
    }

    func uint32(at offset: Int) -> Int {
        guard offset >= 0, offset + 4 <= limit else { return 0 }
        return Int(bytes[offset]) << 24 | Int(bytes[offset + 1]) << 16 | Int(bytes[offset + 2]) << 8
            | Int(bytes[offset + 3])
    }
}
