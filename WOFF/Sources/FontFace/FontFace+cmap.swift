//
//  FontFace+cmap.swift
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

// MARK: - cmap

extension FontFace {

    /// The `cmap` subtable glyphs are looked up in
    struct CharacterMap {
        enum Format {
            /// Format 4: the Basic Multilingual Plane
            case segmentMapping
            /// Format 12: all of Unicode
            case segmentedCoverage
        }

        var offset: Int
        var format: Format
    }

    /// The best Unicode subtable: format 12 (all of Unicode) before format 4 (the BMP)
    static func findCharacterMap(in table: Range<Int>, reader: SFNTReader) -> CharacterMap? {
        guard table.count >= 4 else { return nil }
        let count = reader.uint16(at: table.lowerBound + 2)
        var best: CharacterMap?
        for index in 0..<count {
            let record = table.lowerBound + 4 + index * 8
            guard record + 8 <= table.upperBound else { break }
            let platform = reader.uint16(at: record)
            let encoding = reader.uint16(at: record + 2)
            guard let subtable = reader.uint32(at: record + 4),
                subtable <= table.count - 2
            else { continue }
            // Unicode platform, or Windows Unicode BMP (1) and full repertoire (10)
            guard platform == 0 || (platform == 3 && (encoding == 1 || encoding == 10)) else { continue }
            let offset = table.lowerBound + subtable
            switch reader.uint16(at: offset) {
            case 12:
                best = CharacterMap(offset: offset, format: .segmentedCoverage)
            case 4 where best == nil:
                best = CharacterMap(offset: offset, format: .segmentMapping)
            default:
                continue
            }
        }
        return best
    }

    static func lookupFormat4(_ code: Int, at offset: Int, reader: SFNTReader) -> Int {
        guard code <= 0xFFFF, reader.contains(offset + 14) else { return 0 }
        let segCount = reader.uint16(at: offset + 6) / 2
        let ends = offset + 14
        let starts = ends + segCount * 2 + 2
        let deltas = starts + segCount * 2
        let rangeOffsets = deltas + segCount * 2
        guard reader.contains(rangeOffsets + segCount * 2) else { return 0 }
        // segments are sorted by end code
        for segment in 0..<segCount where code <= reader.uint16(at: ends + segment * 2) {
            let start = reader.uint16(at: starts + segment * 2)
            guard code >= start else { return 0 }
            let delta = reader.uint16(at: deltas + segment * 2)
            let rangeOffsetAt = rangeOffsets + segment * 2
            let rangeOffset = reader.uint16(at: rangeOffsetAt)
            if rangeOffset == 0 {
                return (code + delta) & 0xFFFF
            }
            let glyphAt = rangeOffsetAt + rangeOffset + (code - start) * 2
            guard reader.contains(glyphAt + 2) else { return 0 }
            let glyph = reader.uint16(at: glyphAt)
            return glyph == 0 ? 0 : (glyph + delta) & 0xFFFF
        }
        return 0
    }

    static func lookupFormat12(_ code: Int, at offset: Int, reader: SFNTReader) -> Int {
        guard reader.contains(offset + 16), let count = reader.uint32(at: offset + 12) else { return 0 }
        // only the groups that lie inside the font
        var lower = 0
        var upper = min(count, max(0, (reader.limit - offset - 16) / 12))
        // groups are sorted by start code
        while lower < upper {
            let mid = lower + (upper - lower) / 2
            let group = offset + 16 + mid * 12
            guard let start = reader.uint32(at: group),
                let end = reader.uint32(at: group + 4),
                let glyph = reader.uint32(at: group + 8)
            else { return 0 }
            if code < start {
                upper = mid
            } else if code > end {
                lower = mid + 1
            } else {
                return (glyph &+ (code - start)) & 0xFFFF
            }
        }
        return 0
    }
}
