//
//  Data+Bounds.swift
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

extension Data {

    /// The range of `length` bytes at `offset`, or nil when it doesn't lie inside the data.
    ///
    /// Font headers store offsets and lengths as `UInt32`. They are checked here without
    /// converting them to `Int` first, which traps where `Int` is 32 bits, or adding them,
    /// which can overflow.
    func byteRange(offset: some BinaryInteger, length: some BinaryInteger) -> Range<Int>? {
        guard
            let offset = Int(exactly: offset),
            let length = Int(exactly: length),
            offset >= 0,
            length >= 0,
            offset <= count,
            length <= count - offset
        else {
            return nil
        }
        return offset..<(offset + length)
    }

    /// Whether a font this size could decompress to `size` bytes. A few kilobytes can decompress to gigabytes, so
    /// more than 100 times the size of the file is refused, as Google's woff2 does; fonts reach about 5 times.
    func canDecompress(toSize size: UInt64) -> Bool {
        size <= UInt64(count) * 100
    }
}

/// The offset of the next sfnt table after one of `length` bytes at `offset`, padded to
/// 4 bytes, or nil when it doesn't fit in the `UInt32` an sfnt table directory stores.
func sfntOffset(_ offset: UInt32, advancedBy length: Int) -> UInt32? {
    guard
        let length = UInt32(exactly: length),
        case let (padded, false) = length.addingReportingOverflow(3),
        case let (next, false) = offset.addingReportingOverflow(padded & ~3)
    else {
        return nil
    }
    return next
}

/// An sfnt header stores `numTables * 16` and a search range in `UInt16`s, so it can
/// hold at most 4095 tables, and a font needs at least one.
let sfntTableCountLimit: ClosedRange<UInt16> = 1...4095
