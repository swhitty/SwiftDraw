//
//  FontNameTable.swift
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

/// Reads the names of a TrueType or OpenType font from its `name` table, without CoreText, so
/// `local()` can match supplied fonts on every platform.
enum FontNameTable {

    /// The full names (name ID 4) and PostScript names (name ID 6) in the font; empty when the data
    /// isn't an sfnt font or its `name` table can't be read.
    static func names(in data: Data) -> [String] {
        let bytes = [UInt8](data)
        guard let table = findTable("name", in: bytes),
            let count = bytes.uint16(at: table + 2),
            let storageOffset = bytes.uint16(at: table + 4)
        else { return [] }

        var names = [String]()
        for record in 0..<Int(count) {
            let offset = table + 6 + record * 12
            guard let platformID = bytes.uint16(at: offset),
                let encodingID = bytes.uint16(at: offset + 2),
                let nameID = bytes.uint16(at: offset + 6),
                let length = bytes.uint16(at: offset + 8),
                let stringOffset = bytes.uint16(at: offset + 10),
                nameID == 4 || nameID == 6
            else { continue }

            let start = table + Int(storageOffset) + Int(stringOffset)
            let end = start + Int(length)
            guard end <= bytes.count else { continue }
            let string = decodeString(bytes[start..<end], platformID: platformID, encodingID: encodingID)
            if let string, !string.isEmpty, !names.contains(string) {
                names.append(string)
            }
        }
        return names
    }

    /// The offset of a table, from the sfnt table directory
    private static func findTable(_ tag: String, in bytes: [UInt8]) -> Int? {
        guard let numTables = bytes.uint16(at: 4) else { return nil }
        let tag = Array(tag.utf8)
        for index in 0..<Int(numTables) {
            let record = 12 + index * 16
            guard record + 16 <= bytes.count else { return nil }
            if Array(bytes[record..<record + 4]) == tag {
                guard let offset = bytes.uint32(at: record + 8), Int(offset) < bytes.count else { return nil }
                return Int(offset)
            }
        }
        return nil
    }

    private static func decodeString(_ bytes: ArraySlice<UInt8>, platformID: UInt16, encodingID: UInt16) -> String? {
        switch platformID {
        case 0, 3:
            // Unicode and Windows: UTF-16BE
            guard bytes.count.isMultiple(of: 2) else { return nil }
            var units = [UInt16]()
            units.reserveCapacity(bytes.count / 2)
            var index = bytes.startIndex
            while index < bytes.endIndex {
                units.append(UInt16(bytes[index]) << 8 | UInt16(bytes[index + 1]))
                index += 2
            }
            return String(decoding: units, as: UTF16.self)
        case 1 where encodingID == 0:
            // Macintosh Roman; names are ASCII in practice
            guard bytes.allSatisfy({ $0 < 0x80 }) else { return nil }
            return String(decoding: bytes, as: UTF8.self)
        default:
            return nil
        }
    }
}

private extension [UInt8] {

    func uint16(at offset: Int) -> UInt16? {
        guard offset >= 0, offset + 2 <= count else { return nil }
        return UInt16(self[offset]) << 8 | UInt16(self[offset + 1])
    }

    func uint32(at offset: Int) -> UInt32? {
        guard offset >= 0, offset + 4 <= count else { return nil }
        return (0..<4).reduce(0) { $0 << 8 | UInt32(self[offset + $1]) }
    }
}
