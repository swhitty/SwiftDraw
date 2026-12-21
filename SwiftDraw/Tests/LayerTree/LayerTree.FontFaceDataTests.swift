//
//  LayerTree.FontFaceDataTests.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 2/12/26.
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

#if canImport(Compression) || os(Linux)
@testable import SwiftDraw
@testable import SwiftDrawDOM
@testable import SwiftDrawWOFF
import Foundation
import Testing

struct LayerTreeFontFaceDataTests {

    @Test(arguments: [
        "url(data:font/woff;base64,%@)",
        "url(data:application/octet-stream;base64,%@) format('woff')",
    ])
    func decodesWOFF(src: String) throws {
        let data = try fixture("Roboto-Regular.woff")
        let expected = try WOFF(data: data).fontData
        #expect(!expected.isEmpty)
        #expect(try fonts(src, data: data) == [.truetype(expected)])
    }

    @Test(arguments: [
        "url(data:font/woff2;base64,%@)",
        "url(data:application/octet-stream;base64,%@) format('woff2')",
    ])
    func decodesWOFF2(src: String) throws {
        let data = try fixture("Roboto-Regular.woff2")
        let expected = try WOFF2(data: data).fontData
        #expect(!expected.isEmpty)
        #expect(try fonts(src, data: data) == [.truetype(expected)])
    }

    @Test(arguments: ["font/woff", "font/woff2"])
    func corruptDataFallsBackToTheFamilyName(mime: String) throws {
        #expect(try fonts("url(data:\(mime);base64,%@)", data: Data([1, 2, 3])) == [.name("F")])
    }
}

private extension LayerTreeFontFaceDataTests {

    func fixture(_ name: String) throws -> Data {
        try Data(contentsOf: Bundle.test.url(forResource: name))
    }

    func fonts(_ src: String, data: Data) throws -> [LayerTree.TextAttributes.Font] {
        let src = src.replacingOccurrences(of: "%@", with: data.base64EncodedString())
        let svg = try DOM.SVG.parse(
            xml: """
                <svg xmlns="http://www.w3.org/2000/svg" width="10" height="10"><style>
                  @font-face { font-family: 'F'; src: \(src); }
                </style></svg>
                """
        )
        return LayerTree.Builder(svg: svg).makeFonts(faceName: "F")
    }
}
#endif
