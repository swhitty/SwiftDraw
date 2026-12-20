//
//  FontFace+name.swift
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

// MARK: - name

extension FontFace {

    /// Names 1 (family), 4 (full), 6 (PostScript) and 16 (typographic family) by ID, preferring English: Unicode or
    /// Windows US English, then Macintosh English, then any other language
    static func readNames(in table: Range<Int>, reader: SFNTReader) -> [Int: String] {
        guard table.count >= 6 else { return [:] }
        let count = reader.uint16(at: table.lowerBound + 2)
        let storage = table.lowerBound + reader.uint16(at: table.lowerBound + 4)
        var names = [Int: (string: String, rank: Int)]()
        for index in 0..<count {
            let record = table.lowerBound + 6 + index * 12
            guard record + 12 <= table.upperBound else { break }
            let platform = reader.uint16(at: record)
            let language = reader.uint16(at: record + 4)
            let id = reader.uint16(at: record + 6)
            let length = reader.uint16(at: record + 8)
            let start = storage + reader.uint16(at: record + 10)
            guard [1, 4, 6, 16].contains(id), start + length <= table.upperBound else { continue }
            let raw = reader.bytes.extracting(start..<(start + length))
            let string: String
            let rank: Int
            switch platform {
            case 0, 3:
                // UTF-16BE
                var units = [UInt16]()
                units.reserveCapacity(raw.count / 2)
                for index in stride(from: 0, to: raw.count - 1, by: 2) {
                    units.append(UInt16(raw[index]) << 8 | UInt16(raw[index + 1]))
                }
                string = String(decoding: units, as: UTF16.self)
                rank = platform == 0 || language == 0x409 ? 3 : 1
            case 1:
                // Mac Roman: only its ASCII names are read
                var ascii = [UInt8]()
                ascii.reserveCapacity(raw.count)
                for index in raw.indices {
                    ascii.append(raw[index] < 0x80 ? raw[index] : 0x3F)
                }
                string = String(decoding: ascii, as: UTF8.self)
                rank = language == 0 ? 2 : 0
            default:
                continue
            }
            if !string.isEmpty, rank >= names[id]?.rank ?? -1 {
                names[id] = (string, rank)
            }
        }
        return names.mapValues(\.string)
    }
}
