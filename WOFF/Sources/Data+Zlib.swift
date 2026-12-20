//
//  Data+Zlib.swift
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

#if canImport(Compression)
import Compression
#elseif os(Linux) && canImport(CZlib)
import CZlib
#endif

extension Data {

    /// Decompresses zlib-wrapped deflate data, as used by WOFF tables.
    /// - Parameter decompressedSize: The size of the decompressed data.
    /// - Returns: The decompressed data.
    /// - Throws: `ZlibError.decompressionFailed` if decompression fails.
    func decompressZlib(decompressedSize: Int) throws(ZlibError) -> Data {
        // 2-byte zlib header (CMF + FLG) and 4-byte Adler-32 trailer
        guard count > 6 else {
            throw .decompressionFailed
        }

        #if canImport(Compression)
        return try _decompressZlibCompression(decompressedSize: decompressedSize)
        #elseif os(Linux) && canImport(CZlib)
        return try _decompressZlibSystem(decompressedSize: decompressedSize)
        #else
        throw .decompressionFailed
        #endif
    }

    #if canImport(Compression)
    private func _decompressZlibCompression(decompressedSize: Int) throws(ZlibError) -> Data {
        // The Compression framework's COMPRESSION_ZLIB expects raw deflate,
        // so strip the zlib header and Adler-32 trailer.
        let rawDeflate = dropFirst(2).dropLast(4)

        var decompressedData = Data(count: decompressedSize)
        var actualSize = 0

        rawDeflate.withUnsafeBytes { srcBuffer in
            decompressedData.withUnsafeMutableBytes { dstBuffer in
                guard let srcPtr = srcBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self),
                    let dstPtr = dstBuffer.baseAddress?.assumingMemoryBound(to: UInt8.self)
                else {
                    return
                }
                actualSize = compression_decode_buffer(
                    dstPtr,
                    decompressedSize,
                    srcPtr,
                    rawDeflate.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }

        guard actualSize > 0 else {
            throw .decompressionFailed
        }

        decompressedData.count = actualSize
        return decompressedData
    }
    #endif

    #if os(Linux) && canImport(CZlib) && !canImport(Compression)
    private func _decompressZlibSystem(decompressedSize: Int) throws(ZlibError) -> Data {
        guard let srcLength = uLong(exactly: count),
            var actualSize = uLong(exactly: decompressedSize)
        else {
            throw .decompressionFailed
        }

        var decompressedData = Data(count: decompressedSize)

        let status = withUnsafeBytes { srcBuffer in
            decompressedData.withUnsafeMutableBytes { dstBuffer in
                uncompress(
                    dstBuffer.baseAddress?.assumingMemoryBound(to: Bytef.self),
                    &actualSize,
                    srcBuffer.baseAddress?.assumingMemoryBound(to: Bytef.self),
                    srcLength
                )
            }
        }

        guard status == Z_OK, actualSize > 0 else {
            throw .decompressionFailed
        }

        decompressedData.count = Int(actualSize)
        return decompressedData
    }
    #endif
}

enum ZlibError: Error {
    case decompressionFailed
}
