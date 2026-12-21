//
//  Data+BrotliTests.swift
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

#if canImport(Compression) || os(Linux)
import Foundation
import Testing
@testable import SwiftDrawWOFF

struct DataBrotliTests {

    @Test
    func brotli_decompresses_string() throws {
        let base64 = "CwaASGVsbG8sIFdvcmxkIQM="
        let compressed = Data(base64Encoded: base64)!
        let decompressed = try compressed.decompressBrotli(decompressedSize: 13)
        #expect(
            String(data: decompressed, encoding: .utf8) == "Hello, World!"
        )
    }

    @Test
    func brotli_throws_on_invalid_data() {
        let invalidData = Data([0x00, 0x01, 0x02, 0x03])

        #expect(throws: BrotliError.self) {
            try invalidData.decompressBrotli(decompressedSize: 100)
        }
    }
}
#endif
