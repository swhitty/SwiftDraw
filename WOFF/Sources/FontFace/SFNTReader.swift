//
//  SFNTReader.swift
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

/// Big-endian reads of font tables that return 0 outside the readable bytes, so a malformed font reads as an empty
/// one instead of trapping. It reads the font's bytes in place, so a memory-mapped font isn't copied, and it can't
/// outlive them: the reader is non-escapable, so it lives no longer than the span it reads.
struct SFNTReader: ~Escapable {

    let bytes: Span<UInt8>
    /// The end of the readable bytes
    let limit: Int

    @_lifetime(copy bytes)
    init(bytes: Span<UInt8>, limit: Int? = nil) {
        self.bytes = bytes
        self.limit = min(limit ?? bytes.count, bytes.count)
    }

    /// A reader of the same bytes that stops at `end`
    @_lifetime(copy self)
    func limited(to end: Int) -> SFNTReader {
        SFNTReader(bytes: bytes, limit: min(end, limit))
    }

    /// Whether the bytes before `end` can be read
    func contains(_ end: Int) -> Bool {
        end <= limit
    }

    // Every read checks its offset against `limit`, which is never past the end of `bytes`, before it subscripts:
    // the span's own subscript traps out of bounds.

    func uint8(at offset: Int) -> UInt8 {
        guard offset >= 0, offset < limit else { return 0 }
        return bytes[offset]
    }

    func uint16(at offset: Int) -> Int {
        guard offset >= 0, offset <= limit - 2 else { return 0 }
        return Int(bytes[offset]) << 8 | Int(bytes[offset + 1])
    }

    func int16(at offset: Int) -> Int {
        Int(Int16(truncatingIfNeeded: uint16(at: offset)))
    }

    /// A `UInt32` as `Int`, or nil where it doesn't fit, which can happen where `Int` is 32 bits
    func uint32(at offset: Int) -> Int? {
        guard offset >= 0, offset <= limit - 4 else { return 0 }
        let value =
            UInt32(bytes[offset]) << 24 | UInt32(bytes[offset + 1]) << 16 | UInt32(bytes[offset + 2]) << 8
            | UInt32(bytes[offset + 3])
        return Int(exactly: value)
    }
}
