//
//  WOFFMalformedTests.swift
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

#if canImport(Compression) || os(Linux)
import Foundation
import Testing
@testable import SwiftDrawWOFF

// Fonts whose headers claim offsets, lengths or counts that don't fit their data.
// Each of these used to trap; the 0x80000000 and larger values trap only where Int is 32 bits.
struct WOFFMalformedTests {

    @Test(arguments: [0, 4096, 0xFFFF] as [UInt16])
    func WOFF_rejects_table_count(_ numTables: UInt16) {
        var font = WOFFFile(numTables: numTables)
        for _ in 0..<numTables {
            font.table(offset: 0, compLength: 0, origLength: 0)
        }

        #expect(throws: WOFFError.invalidHeader) {
            try WOFF(data: font.data)
        }
    }

    @Test(
        arguments: [
            (0xFFFF_FFFF, 4),
            (0x8000_0000, 4),
            (64, 0xFFFF_FFFF),
            (64, 0x8000_0000),
            (0x7FFF_FFFF, 0x7FFF_FFFF),
        ] as [(UInt32, UInt32)]
    )
    func WOFF_rejects_table_outside_data(offset: UInt32, compLength: UInt32) {
        var font = WOFFFile(numTables: 1)
        font.table(offset: offset, compLength: compLength, origLength: compLength)
        font.bytes += [0, 0, 0, 0]

        #expect(throws: WOFFError.invalidCompressedData) {
            try WOFF(data: font.data)
        }
    }

    @Test
    func WOFF_rejects_tables_that_expand_too_far() {
        // tables that share the same data, none of them more than 100 times the size of the file
        var font = WOFFFile(numTables: 3)
        for _ in 0..<3 {
            font.table(offset: 104, compLength: 4, origLength: 5000)
        }
        font.bytes += [0, 0, 0, 0]

        #expect(throws: WOFFError.invalidCompressedData) {
            try WOFF(data: font.data)
        }
    }

    @Test(arguments: [0xFFFF_FFFF, 0x4000_0000, 100_000] as [UInt32])
    func WOFF2_rejects_size_it_cannot_expand_to(_ size: UInt32) {
        var font = WOFF2File(tables: [.plain(tag: 1, length: 4)], stream: [0, 0, 0, 0])
        font.totalSfntSize = size

        #expect(throws: WOFF2Error.invalidCompressedData) {
            try WOFF2(data: font.data)
        }
    }

    @Test(arguments: [0, 4096, 0xFFFF] as [UInt16])
    func WOFF2_rejects_table_count(_ numTables: UInt16) {
        let tables = [WOFF2File.Table](repeating: .plain(tag: 1, length: 0), count: Int(numTables))
        let font = WOFF2File(tables: tables, stream: [0])

        #expect(throws: WOFF2Error.invalidHeader) {
            try WOFF2(data: font.data)
        }
    }

    @Test(arguments: [0xFFFF_FFFF, 0x8000_0000] as [UInt32])
    func WOFF2_rejects_compressed_size_outside_data(_ size: UInt32) {
        var font = WOFF2File(tables: [.plain(tag: 1, length: 4)], stream: [0, 0, 0, 0])
        font.totalCompressedSize = size

        #expect(throws: WOFF2Error.invalidCompressedData) {
            try WOFF2(data: font.data)
        }
    }

    @Test
    func WOFF2_rejects_table_longer_than_stream() {
        let font = WOFF2File(tables: [.plain(tag: 1, length: 100)], stream: [UInt8](repeating: 1, count: 8))

        #expect(throws: WOFF2Error.invalidCompressedData) {
            try WOFF2(data: font.data)
        }
    }

    @Test(arguments: 0..<7)
    func WOFF2_rejects_glyf_stream_outside_data(_ stream: Int) {
        var glyf = TransformedGlyf(numGlyphs: 0)
        glyf.streamSizeOverrides[stream] = 0xFFFF_FFFF

        #expect(throws: GlyfTransformError.invalidData) {
            try WOFF2(data: glyf.font.data)
        }
    }

    @Test(arguments: [1, -1] as [Int16])
    func WOFF2_rejects_truncated_glyph(_ nContours: Int16) {
        // one simple or composite glyph whose other streams are empty
        var glyf = TransformedGlyf(numGlyphs: 1)
        glyf.nContour = bigEndian(UInt16(bitPattern: nContours))
        glyf.bbox = [0, 0, 0, 0]

        #expect(throws: GlyfTransformError.invalidData) {
            try WOFF2(data: glyf.font.data)
        }
    }

    @Test
    func WOFF2_rejects_more_points_than_UInt16() {
        // two contours of 65535 and 2 points
        var glyf = TransformedGlyf(numGlyphs: 1)
        glyf.nContour = bigEndian(UInt16(2))
        glyf.nPoints = [253, 0xFF, 0xFF, 2]
        glyf.bbox = [0, 0, 0, 0]

        #expect(throws: GlyfTransformError.invalidData) {
            try WOFF2(data: glyf.font.data)
        }
    }

    @Test
    func WOFF2_rejects_glyf_too_long_for_short_loca() {
        // 8192 composite glyphs of 16 bytes each make a glyf of 128 KiB,
        // whose final offset / 2 doesn't fit in a short loca entry
        let count = 8192
        var glyf = TransformedGlyf(numGlyphs: UInt16(count), indexFormat: 0)
        glyf.nContour = (0..<count).flatMap { _ in bigEndian(UInt16(0xFFFF)) }
        glyf.composite = (0..<count).flatMap { _ in [0, 0, 0, 0, 0, 0] }
        glyf.bbox = [UInt8](repeating: 0, count: count / 8 + count * 8)

        #expect(throws: GlyfTransformError.invalidData) {
            try WOFF2(data: glyf.font.data)
        }
    }

    @Test
    func WOFF2_decodes_well_formed_transformed_glyf() throws {
        // the same composite glyphs, few enough for a short loca
        let count = 8
        var glyf = TransformedGlyf(numGlyphs: UInt16(count), indexFormat: 0)
        glyf.nContour = (0..<count).flatMap { _ in bigEndian(UInt16(0xFFFF)) }
        glyf.composite = (0..<count).flatMap { _ in [0, 0, 0, 0, 0, 0] }
        glyf.bbox = [UInt8](repeating: 0, count: 4 + count * 8)

        let woff2 = try WOFF2(data: glyf.font.data)

        #expect(woff2.tables.map(\.tag) == ["glyf", "loca"])
    }
}

// MARK: - Font Builders

private func bigEndian(_ value: UInt16) -> [UInt8] {
    [UInt8(value >> 8), UInt8(value & 0xFF)]
}

private func bigEndian(_ value: UInt32) -> [UInt8] {
    [UInt8(value >> 24), UInt8((value >> 16) & 0xFF), UInt8((value >> 8) & 0xFF), UInt8(value & 0xFF)]
}

private struct WOFFFile {
    var bytes: [UInt8]

    init(numTables: UInt16) {
        bytes = bigEndian(UInt32(0x774F_4646)) + bigEndian(UInt32(0x0001_0000))
        bytes += bigEndian(UInt32(0)) + bigEndian(numTables)
        bytes += [UInt8](repeating: 0, count: 30)
    }

    mutating func table(offset: UInt32, compLength: UInt32, origLength: UInt32) {
        bytes += Array("head".utf8)
        bytes += bigEndian(offset) + bigEndian(compLength)
        bytes += bigEndian(origLength) + bigEndian(UInt32(0))
    }

    var data: Data { Data(bytes) }
}

private struct WOFF2File {
    enum Table {
        case plain(tag: UInt8, length: Int)
        case transformedGlyf(length: Int)
        case transformedLoca
    }

    var tables: [Table]
    var stream: [UInt8]
    var totalCompressedSize: UInt32?
    var totalSfntSize: UInt32?

    var data: Data {
        var directory: [UInt8] = []
        for table in tables {
            switch table {
            case let .plain(tag, length):
                directory += [tag] + base128(length)
            case let .transformedGlyf(length):
                directory += [10] + base128(length) + base128(length)
            case .transformedLoca:
                directory += [11] + base128(0) + base128(0)
            }
        }
        let compressed = brotliStored(stream)

        var bytes = bigEndian(UInt32(0x774F_4632)) + bigEndian(UInt32(0x0001_0000)) + bigEndian(UInt32(0))
        bytes += bigEndian(UInt16(tables.count)) + bigEndian(UInt16(0))
        bytes +=
            bigEndian(totalSfntSize ?? UInt32(stream.count))
            + bigEndian(totalCompressedSize ?? UInt32(compressed.count))
        bytes += [UInt8](repeating: 0, count: 24)
        return Data(bytes + directory + compressed)
    }
}

/// A transformed glyf table (WOFF2 section 5.1) with its seven streams.
private struct TransformedGlyf {
    var numGlyphs: UInt16
    var indexFormat: UInt16 = 1
    var nContour: [UInt8] = []
    var nPoints: [UInt8] = []
    var flags: [UInt8] = []
    var glyph: [UInt8] = []
    var composite: [UInt8] = []
    var bbox: [UInt8] = []
    var instruction: [UInt8] = []
    var streamSizeOverrides: [Int: UInt32] = [:]

    var bytes: [UInt8] {
        let streams = [nContour, nPoints, flags, glyph, composite, bbox, instruction]
        var bytes = bigEndian(UInt16(0)) + bigEndian(UInt16(0)) + bigEndian(numGlyphs) + bigEndian(indexFormat)
        for (index, stream) in streams.enumerated() {
            bytes += bigEndian(streamSizeOverrides[index] ?? UInt32(stream.count))
        }
        return bytes + streams.flatMap { $0 }
    }

    var font: WOFF2File {
        let bytes = bytes
        return WOFF2File(tables: [.transformedGlyf(length: bytes.count), .transformedLoca], stream: bytes)
    }
}

private func base128(_ value: Int) -> [UInt8] {
    var bytes = [UInt8(value & 0x7F)]
    var value = value >> 7
    while value > 0 {
        bytes.insert(UInt8(value & 0x7F) | 0x80, at: 0)
        value >>= 7
    }
    return bytes
}

/// A Brotli stream (RFC 7932) holding `bytes` in an uncompressed meta-block,
/// so the tests don't depend on a Brotli encoder.
private func brotliStored(_ bytes: [UInt8]) -> [UInt8] {
    var writer = BitWriter()
    writer.write(0, bits: 1)  // WBITS = 16
    if !bytes.isEmpty {
        let length = bytes.count - 1
        let nibbles = length < 1 << 16 ? 4 : length < 1 << 20 ? 5 : 6
        writer.write(0, bits: 1)  // ISLAST
        writer.write(nibbles - 4, bits: 2)  // MNIBBLES
        writer.write(length, bits: nibbles * 4)  // MLEN - 1
        writer.write(1, bits: 1)  // ISUNCOMPRESSED
        writer.appendAligned(bytes)
    }
    writer.write(1, bits: 1)  // ISLAST
    writer.write(1, bits: 1)  // ISLASTEMPTY
    return writer.bytes
}

/// Packs bits least significant first.
private struct BitWriter {
    private(set) var bytes: [UInt8] = []
    private var usedBits = 8

    /// Appends whole bytes, starting on the next byte boundary.
    mutating func appendAligned(_ newBytes: [UInt8]) {
        bytes += newBytes
        usedBits = 8
    }

    mutating func write(_ value: Int, bits: Int) {
        for bit in 0..<bits {
            if usedBits == 8 {
                bytes.append(0)
                usedBits = 0
            }
            bytes[bytes.count - 1] |= UInt8((value >> bit) & 1) << usedBits
            usedBits += 1
        }
    }
}
#endif
