//
//  GlyfTransform.swift
//  swift-woff2
//
//  Created by Simon Whitty on 7/2/26.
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

// MARK: - GlyfTransform

/// Handles WOFF2 glyf/loca table transform reversal
/// Reference: https://www.w3.org/TR/WOFF2/ Section 5
struct GlyfTransform {

    /// Header from transformed glyf table (36 bytes)
    struct Header {
        let reserved: UInt16
        let optionFlags: UInt16
        let numGlyphs: UInt16
        let indexFormat: UInt16  // 0 = short loca (UInt16), 1 = long loca (UInt32)
        let nContourStreamSize: UInt32
        let nPointsStreamSize: UInt32
        let flagStreamSize: UInt32
        let glyphStreamSize: UInt32
        let compositeStreamSize: UInt32
        let bboxStreamSize: UInt32
        let instructionStreamSize: UInt32

        /// Whether the overlap simple bitmap is present
        var hasOverlapBitmap: Bool {
            (optionFlags & 0x0001) != 0
        }
    }

    /// Result of glyf/loca reconstruction
    struct ReconstructedTables {
        let glyf: Data
        let loca: Data
    }

    /// Parses the 36-byte transformed glyf header
    static func parseHeader(from data: Data) throws -> Header {
        guard data.count >= 36 else {
            throw GlyfTransformError.invalidHeader
        }

        var offset = 0
        let reserved = data.readUInt16BE(at: &offset)

        guard reserved == 0 else {
            throw GlyfTransformError.invalidHeader
        }

        let optionFlags = data.readUInt16BE(at: &offset)
        let numGlyphs = data.readUInt16BE(at: &offset)
        let indexFormat = data.readUInt16BE(at: &offset)
        let nContourStreamSize = data.readUInt32BE(at: &offset)
        let nPointsStreamSize = data.readUInt32BE(at: &offset)
        let flagStreamSize = data.readUInt32BE(at: &offset)
        let glyphStreamSize = data.readUInt32BE(at: &offset)
        let compositeStreamSize = data.readUInt32BE(at: &offset)
        let bboxStreamSize = data.readUInt32BE(at: &offset)
        let instructionStreamSize = data.readUInt32BE(at: &offset)

        return Header(
            reserved: reserved,
            optionFlags: optionFlags,
            numGlyphs: numGlyphs,
            indexFormat: indexFormat,
            nContourStreamSize: nContourStreamSize,
            nPointsStreamSize: nPointsStreamSize,
            flagStreamSize: flagStreamSize,
            glyphStreamSize: glyphStreamSize,
            compositeStreamSize: compositeStreamSize,
            bboxStreamSize: bboxStreamSize,
            instructionStreamSize: instructionStreamSize
        )
    }

    /// Finds each stream in the transformed glyf data from the sizes in its header.
    /// - Throws: `GlyfTransformError.invalidData` if a stream runs past the end of the data
    static func streamRanges(from header: Header, in data: Data) throws -> StreamRanges {
        var offset = 36  // After header

        func nextStream(_ size: UInt32) throws -> Range<Int> {
            guard let range = data.byteRange(offset: offset, length: size) else {
                throw GlyfTransformError.invalidData
            }
            offset = range.upperBound
            return range
        }

        return StreamRanges(
            nContour: try nextStream(header.nContourStreamSize),
            nPoints: try nextStream(header.nPointsStreamSize),
            flags: try nextStream(header.flagStreamSize),
            glyph: try nextStream(header.glyphStreamSize),
            composite: try nextStream(header.compositeStreamSize),
            bbox: try nextStream(header.bboxStreamSize),
            instruction: try nextStream(header.instructionStreamSize)
        )
    }

    /// Stream ranges within the transformed glyf data
    struct StreamRanges {
        let nContour: Range<Int>
        let nPoints: Range<Int>
        let flags: Range<Int>
        let glyph: Range<Int>
        let composite: Range<Int>
        let bbox: Range<Int>
        let instruction: Range<Int>
    }

    /// Reconstructs standard glyf and loca tables from transformed data
    static func reconstruct(from transformedGlyf: Data) throws -> ReconstructedTables {
        let header = try parseHeader(from: transformedGlyf)
        let streams = try streamRanges(from: header, in: transformedGlyf)

        // Create stream readers, each limited to its own stream
        var nContourReader = StreamReader(data: transformedGlyf, range: streams.nContour)
        var nPointsReader = StreamReader(data: transformedGlyf, range: streams.nPoints)
        var flagReader = StreamReader(data: transformedGlyf, range: streams.flags)
        var glyphReader = StreamReader(data: transformedGlyf, range: streams.glyph)
        var compositeReader = StreamReader(data: transformedGlyf, range: streams.composite)
        var bboxReader = StreamReader(data: transformedGlyf, range: streams.bbox)
        var instructionReader = StreamReader(data: transformedGlyf, range: streams.instruction)

        // Parse bbox bitmap - must be 4-byte aligned per WOFF2 spec
        let bboxBitmapSize = ((Int(header.numGlyphs) + 31) >> 5) << 2
        let bboxBitmap = try bboxReader.readData(bboxBitmapSize)

        // Build glyf table
        var glyfData = Data()
        var locaOffsets: [UInt32] = []

        for glyphIndex in 0..<Int(header.numGlyphs) {
            locaOffsets.append(UInt32(glyfData.count))

            // Read nContour (Int16) - positive = simple, 0 = empty, -1 = composite
            let nContour = try nContourReader.readInt16BE()

            if nContour == 0 {
                // Empty glyph - no data
                continue
            } else if nContour > 0 {
                // Simple glyph
                let glyphData = try reconstructSimpleGlyph(
                    nContours: Int(nContour),
                    glyphIndex: glyphIndex,
                    bboxBitmap: bboxBitmap,
                    nPointsReader: &nPointsReader,
                    flagReader: &flagReader,
                    glyphReader: &glyphReader,
                    bboxReader: &bboxReader,
                    instructionReader: &instructionReader
                )
                glyfData.append(glyphData)
            } else {
                // Composite glyph (nContour == -1)
                let glyphData = try reconstructCompositeGlyph(
                    glyphIndex: glyphIndex,
                    bboxBitmap: bboxBitmap,
                    compositeReader: &compositeReader,
                    glyphReader: &glyphReader,
                    bboxReader: &bboxReader,
                    instructionReader: &instructionReader
                )
                glyfData.append(glyphData)
            }

            // Pad to 4-byte boundary (per Google's reference implementation)
            while glyfData.count % 4 != 0 {
                glyfData.append(0)
            }
        }

        // Final loca entry
        locaOffsets.append(UInt32(glyfData.count))

        // Build loca table
        let locaData = try buildLocaTable(offsets: locaOffsets, indexFormat: header.indexFormat)

        return ReconstructedTables(glyf: glyfData, loca: locaData)
    }

    // MARK: - Simple Glyph Reconstruction

    private static func reconstructSimpleGlyph(
        nContours: Int,
        glyphIndex: Int,
        bboxBitmap: Data,
        nPointsReader: inout StreamReader,
        flagReader: inout StreamReader,
        glyphReader: inout StreamReader,
        bboxReader: inout StreamReader,
        instructionReader: inout StreamReader
    ) throws -> Data {
        // Read points per contour and build endPtsOfContours
        var endPtsOfContours: [UInt16] = []
        var totalPoints = 0

        for _ in 0..<nContours {
            let nPoints = try read255UInt16(from: &nPointsReader)
            totalPoints += Int(nPoints)
            // Like the reference decoder, reject end points past UInt16 and store
            // the -1 of an empty first contour as 0xFFFF.
            guard totalPoints <= 0x10000 else {
                throw GlyfTransformError.invalidData
            }
            endPtsOfContours.append(UInt16(truncatingIfNeeded: totalPoints - 1))
        }

        // Decode coordinate triplets
        var points: [(x: Int16, y: Int16, onCurve: Bool)] = []
        var x: Int = 0
        var y: Int = 0

        for _ in 0..<totalPoints {
            let (dx, dy, onCurve) = try decodeTriplet(flagReader: &flagReader, glyphReader: &glyphReader)
            x += dx
            y += dy
            points.append((Int16(clamping: x), Int16(clamping: y), onCurve))
        }

        // Read instruction length and instructions
        let instructionLength = try read255UInt16(from: &glyphReader)
        let instructions = instructionReader.readBytes(Int(instructionLength))

        // Get bounding box
        let bbox: (xMin: Int16, yMin: Int16, xMax: Int16, yMax: Int16)
        if hasBboxBit(bitmap: bboxBitmap, glyphIndex: glyphIndex) {
            // Read explicit bbox
            bbox = (
                try bboxReader.readInt16BE(),
                try bboxReader.readInt16BE(),
                try bboxReader.readInt16BE(),
                try bboxReader.readInt16BE()
            )
        } else {
            // Compute bbox from points
            bbox = computeBbox(from: points)
        }

        // Build TrueType simple glyph
        return buildSimpleGlyph(
            nContours: nContours,
            bbox: bbox,
            endPtsOfContours: endPtsOfContours,
            instructions: instructions,
            points: points
        )
    }

    // MARK: - Composite Glyph Reconstruction

    private static func reconstructCompositeGlyph(
        glyphIndex: Int,
        bboxBitmap: Data,
        compositeReader: inout StreamReader,
        glyphReader: inout StreamReader,
        bboxReader: inout StreamReader,
        instructionReader: inout StreamReader
    ) throws -> Data {
        var glyphData = Data()

        // numberOfContours = -1 for composite
        glyphData.appendInt16BE(-1)

        // Read bbox (always explicit for composites)
        let xMin = try bboxReader.readInt16BE()
        let yMin = try bboxReader.readInt16BE()
        let xMax = try bboxReader.readInt16BE()
        let yMax = try bboxReader.readInt16BE()

        glyphData.appendInt16BE(xMin)
        glyphData.appendInt16BE(yMin)
        glyphData.appendInt16BE(xMax)
        glyphData.appendInt16BE(yMax)

        // Read components
        var hasInstructions = false
        var moreComponents = true

        while moreComponents {
            let flags = try compositeReader.readUInt16BE()
            let glyphIdx = try compositeReader.readUInt16BE()

            glyphData.appendUInt16BE(flags)
            glyphData.appendUInt16BE(glyphIdx)

            // Read arguments
            if (flags & CompositeFlags.arg1And2AreWords) != 0 {
                try glyphData.appendInt16BE(compositeReader.readInt16BE())
                try glyphData.appendInt16BE(compositeReader.readInt16BE())
            } else {
                try glyphData.append(compositeReader.readUInt8())
                try glyphData.append(compositeReader.readUInt8())
            }

            // Read transform
            if (flags & CompositeFlags.weHaveAScale) != 0 {
                try glyphData.appendInt16BE(compositeReader.readInt16BE())
            } else if (flags & CompositeFlags.weHaveAnXAndYScale) != 0 {
                try glyphData.appendInt16BE(compositeReader.readInt16BE())
                try glyphData.appendInt16BE(compositeReader.readInt16BE())
            } else if (flags & CompositeFlags.weHaveATwoByTwo) != 0 {
                try glyphData.appendInt16BE(compositeReader.readInt16BE())
                try glyphData.appendInt16BE(compositeReader.readInt16BE())
                try glyphData.appendInt16BE(compositeReader.readInt16BE())
                try glyphData.appendInt16BE(compositeReader.readInt16BE())
            }

            if (flags & CompositeFlags.weHaveInstructions) != 0 {
                hasInstructions = true
            }

            moreComponents = (flags & CompositeFlags.moreComponents) != 0
        }

        // Read instructions if present
        // Note: instruction length is read from glyphReader, not compositeReader!
        if hasInstructions {
            let instructionLength = try read255UInt16(from: &glyphReader)
            let instructions = instructionReader.readBytes(Int(instructionLength))
            glyphData.appendUInt16BE(instructionLength)
            glyphData.append(contentsOf: instructions)
        }

        return glyphData
    }

    // MARK: - Triplet Decoding

    /// Decodes a coordinate triplet from the flag and glyph streams
    /// Returns (dx, dy, onCurve)
    private static func decodeTriplet(
        flagReader: inout StreamReader,
        glyphReader: inout StreamReader
    ) throws -> (dx: Int, dy: Int, onCurve: Bool) {
        let flag = try flagReader.readUInt8()
        let onCurve = (flag & 0x80) == 0  // Bit 7 clear = on curve
        let flagValue = Int(flag & 0x7F)

        // Triplet encoding - based on Google's TripletDecode
        let (dx, dy) = try decodeTripletCoordinates(flag: flagValue, glyphReader: &glyphReader)

        return (dx, dy, onCurve)
    }

    /// Applies sign based on flag bit - matches Google's WithSign function
    private static func withSign(_ flag: Int, _ baseval: Int) -> Int {
        return (flag & 1) != 0 ? baseval : -baseval
    }

    /// Decodes coordinate values based on flag index (0-127)
    /// This matches Google's TripletDecode implementation exactly
    private static func decodeTripletCoordinates(
        flag: Int,
        glyphReader: inout StreamReader
    ) throws -> (dx: Int, dy: Int) {
        let dx: Int
        let dy: Int

        if flag < 10 {
            // dx = 0, dy computed with sign
            let byte = try Int(glyphReader.readUInt8())
            dx = 0
            dy = withSign(flag, ((flag & 14) << 7) + byte)
        } else if flag < 20 {
            // dx computed with sign, dy = 0
            let byte = try Int(glyphReader.readUInt8())
            dx = withSign(flag, (((flag - 10) & 14) << 7) + byte)
            dy = 0
        } else if flag < 84 {
            // Both dx, dy from packed nibbles (1 byte)
            let b0 = flag - 20
            let b1 = try Int(glyphReader.readUInt8())
            dx = withSign(flag, 1 + (b0 & 0x30) + (b1 >> 4))
            dy = withSign(flag >> 1, 1 + ((b0 & 0x0c) << 2) + (b1 & 0x0f))
        } else if flag < 120 {
            // dx, dy each from separate bytes (2 bytes)
            let b0 = flag - 84
            let byte0 = try Int(glyphReader.readUInt8())
            let byte1 = try Int(glyphReader.readUInt8())
            dx = withSign(flag, 1 + ((b0 / 12) << 8) + byte0)
            dy = withSign(flag >> 1, 1 + (((b0 % 12) >> 2) << 8) + byte1)
        } else if flag < 124 {
            // 12-bit coordinates (3 bytes)
            let byte0 = try Int(glyphReader.readUInt8())
            let b2 = try Int(glyphReader.readUInt8())
            let byte2 = try Int(glyphReader.readUInt8())
            dx = withSign(flag, (byte0 << 4) + (b2 >> 4))
            dy = withSign(flag >> 1, ((b2 & 0x0f) << 8) + byte2)
        } else {
            // 16-bit coordinates (4 bytes)
            let byte0 = try Int(glyphReader.readUInt8())
            let byte1 = try Int(glyphReader.readUInt8())
            let byte2 = try Int(glyphReader.readUInt8())
            let byte3 = try Int(glyphReader.readUInt8())
            dx = withSign(flag, (byte0 << 8) + byte1)
            dy = withSign(flag >> 1, (byte2 << 8) + byte3)
        }

        return (dx, dy)
    }

    // MARK: - 255UInt16 Decoding

    /// Reads a 255UInt16 variable-length integer
    static func read255UInt16(from reader: inout StreamReader) throws -> UInt16 {
        let byte0 = try reader.readUInt8()

        if byte0 < 253 {
            return UInt16(byte0)
        } else if byte0 == 253 {
            let b1 = try UInt16(reader.readUInt8())
            let b2 = try UInt16(reader.readUInt8())
            return (b1 << 8) | b2
        } else if byte0 == 254 {
            let b1 = try UInt16(reader.readUInt8())
            return 506 + b1
        } else {  // byte0 == 255
            let b1 = try UInt16(reader.readUInt8())
            return 253 + b1
        }
    }

    // MARK: - Helper Functions

    private static func hasBboxBit(bitmap: Data, glyphIndex: Int) -> Bool {
        let byteIndex = glyphIndex / 8
        let bitIndex = 7 - (glyphIndex % 8)
        guard byteIndex < bitmap.count else { return false }
        return (bitmap[byteIndex] & (1 << bitIndex)) != 0
    }

    private static func computeBbox(
        from points: [(x: Int16, y: Int16, onCurve: Bool)]
    ) -> (xMin: Int16, yMin: Int16, xMax: Int16, yMax: Int16) {
        guard !points.isEmpty else {
            return (0, 0, 0, 0)
        }

        var xMin = points[0].x
        var yMin = points[0].y
        var xMax = points[0].x
        var yMax = points[0].y

        for point in points {
            xMin = min(xMin, point.x)
            yMin = min(yMin, point.y)
            xMax = max(xMax, point.x)
            yMax = max(yMax, point.y)
        }

        return (xMin, yMin, xMax, yMax)
    }

    private static func buildSimpleGlyph(
        nContours: Int,
        bbox: (xMin: Int16, yMin: Int16, xMax: Int16, yMax: Int16),
        endPtsOfContours: [UInt16],
        instructions: [UInt8],
        points: [(x: Int16, y: Int16, onCurve: Bool)]
    ) -> Data {
        var data = Data()

        // Header
        data.appendInt16BE(Int16(nContours))
        data.appendInt16BE(bbox.xMin)
        data.appendInt16BE(bbox.yMin)
        data.appendInt16BE(bbox.xMax)
        data.appendInt16BE(bbox.yMax)

        // End points of contours
        for endPt in endPtsOfContours {
            data.appendUInt16BE(endPt)
        }

        // Instructions
        data.appendUInt16BE(UInt16(instructions.count))
        data.append(contentsOf: instructions)

        // Encode flags and coordinates
        let (flags, xCoords, yCoords) = encodeCoordinates(points: points)
        data.append(contentsOf: flags)
        data.append(contentsOf: xCoords)
        data.append(contentsOf: yCoords)

        return data
    }

    private static func encodeCoordinates(
        points: [(x: Int16, y: Int16, onCurve: Bool)]
    ) -> (flags: [UInt8], xCoords: Data, yCoords: Data) {
        var flags: [UInt8] = []
        var xCoords = Data()
        var yCoords = Data()

        var prevX: Int = 0
        var prevY: Int = 0

        for point in points {
            let dx = Int(point.x) - prevX
            let dy = Int(point.y) - prevY

            var flag: UInt8 = point.onCurve ? 0x01 : 0x00

            // Encode X
            if dx == 0 {
                flag |= 0x10  // X is same
            } else if dx > -256 && dx < 256 {
                flag |= 0x02  // X is short
                if dx > 0 {
                    flag |= 0x10  // X is positive
                    xCoords.append(UInt8(dx))
                } else {
                    xCoords.append(UInt8(-dx))
                }
            } else {
                xCoords.appendInt16BE(Int16(clamping: dx))
            }

            // Encode Y
            if dy == 0 {
                flag |= 0x20  // Y is same
            } else if dy > -256 && dy < 256 {
                flag |= 0x04  // Y is short
                if dy > 0 {
                    flag |= 0x20  // Y is positive
                    yCoords.append(UInt8(dy))
                } else {
                    yCoords.append(UInt8(-dy))
                }
            } else {
                yCoords.appendInt16BE(Int16(clamping: dy))
            }

            flags.append(flag)
            prevX = Int(point.x)
            prevY = Int(point.y)
        }

        return (flags, xCoords, yCoords)
    }

    private static func buildLocaTable(offsets: [UInt32], indexFormat: UInt16) throws -> Data {
        var data = Data()

        if indexFormat == 0 {
            // Short format: UInt16 offsets divided by 2
            for offset in offsets {
                guard let short = UInt16(exactly: offset / 2) else {
                    throw GlyfTransformError.invalidData
                }
                data.appendUInt16BE(short)
            }
        } else {
            // Long format: UInt32 offsets
            for offset in offsets {
                data.appendUInt32BE(offset)
            }
        }

        return data
    }
}

// MARK: - Composite Glyph Flags

private struct CompositeFlags {
    static let arg1And2AreWords: UInt16 = 0x0001
    static let argsAreXYValues: UInt16 = 0x0002
    static let roundXYToGrid: UInt16 = 0x0004
    static let weHaveAScale: UInt16 = 0x0008
    static let moreComponents: UInt16 = 0x0020
    static let weHaveAnXAndYScale: UInt16 = 0x0040
    static let weHaveATwoByTwo: UInt16 = 0x0080
    static let weHaveInstructions: UInt16 = 0x0100
    static let useMyMetrics: UInt16 = 0x0200
    static let overlapCompound: UInt16 = 0x0400
}

// MARK: - Stream Reader

struct StreamReader {
    let data: Data
    var offset: Int
    let end: Int

    init(data: Data, range: Range<Int>) {
        self.data = data
        self.offset = range.lowerBound
        self.end = range.upperBound
    }

    /// Moves past `count` bytes, returning where they start.
    /// - Throws: `GlyfTransformError.invalidData` if the stream has fewer bytes left
    private mutating func advance(_ count: Int) throws -> Int {
        guard count <= end - offset else {
            throw GlyfTransformError.invalidData
        }
        defer { offset += count }
        return offset
    }

    mutating func readUInt8() throws -> UInt8 {
        data[try advance(1)]
    }

    mutating func readInt16BE() throws -> Int16 {
        Int16(bitPattern: try readUInt16BE())
    }

    mutating func readUInt16BE() throws -> UInt16 {
        let start = try advance(2)
        return UInt16(data[start]) << 8 | UInt16(data[start + 1])
    }

    mutating func readUInt32BE() throws -> UInt32 {
        let start = try advance(4)
        return UInt32(data[start]) << 24 | UInt32(data[start + 1]) << 16 | UInt32(data[start + 2]) << 8
            | UInt32(data[start + 3])
    }

    mutating func readData(_ count: Int) throws -> Data {
        let start = try advance(count)
        return data.subdata(in: start..<(start + count))
    }

    /// Reads up to `count` bytes, fewer if the stream ends first.
    mutating func readBytes(_ count: Int) -> [UInt8] {
        guard count > 0 else { return [] }
        let bytes = Array(data[offset..<(offset + min(count, end - offset))])
        offset += bytes.count
        return bytes
    }
}

// MARK: - Errors

enum GlyfTransformError: Error {
    case invalidHeader
    case invalidTripletFlag
    case invalidData
}

// MARK: - Data Extensions

private extension Data {
    func readUInt16BE(at offset: inout Int) -> UInt16 {
        let value = UInt16(self[offset]) << 8 | UInt16(self[offset + 1])
        offset += 2
        return value
    }

    func readUInt32BE(at offset: inout Int) -> UInt32 {
        let value =
            UInt32(self[offset]) << 24 | UInt32(self[offset + 1]) << 16 | UInt32(self[offset + 2]) << 8
            | UInt32(self[offset + 3])
        offset += 4
        return value
    }

    mutating func appendInt16BE(_ value: Int16) {
        let unsigned = UInt16(bitPattern: value)
        append(UInt8((unsigned >> 8) & 0xFF))
        append(UInt8(unsigned & 0xFF))
    }

    mutating func appendUInt16BE(_ value: UInt16) {
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8(value & 0xFF))
    }

    mutating func appendUInt32BE(_ value: UInt32) {
        append(UInt8((value >> 24) & 0xFF))
        append(UInt8((value >> 16) & 0xFF))
        append(UInt8((value >> 8) & 0xFF))
        append(UInt8(value & 0xFF))
    }
}
