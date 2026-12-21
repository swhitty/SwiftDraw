//
//  FontFaceStyleTests.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 21/12/26.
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
import Testing
@testable import SwiftDraw
@testable import SwiftDrawWOFF

struct FontFaceStyleTests {

    private let roboto: Data

    init() throws {
        roboto = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
    }

    /// Fonts such as macOS's Courier have no `OS/2` table: `head` marks their bold and italic faces
    @Test(
        arguments: [
            (0x00, 400, 5, false), (0x01, 700, 5, false), (0x02, 400, 5, true), (0x03, 700, 5, true),
            (0x20, 400, 3, false), (0x41, 700, 7, false),
        ] as [(UInt16, Int, Int, Bool)]
    )
    func styleIsReadFromHeadWithoutOS2(macStyle: UInt16, weight: Int, width: Int, isItalic: Bool) throws {
        let font = try FontFace(data: roboto.withoutOS2(macStyle: macStyle))
        #expect(font.weight == weight)
        #expect(font.width == width)
        #expect(font.isItalic == isItalic)
    }

    @Test(arguments: [(3, 3), (5, 5), (9, 9), (0, 5), (10, 5)] as [(UInt16, Int)])
    func widthIsReadFromOS2(widthClass: UInt16, width: Int) throws {
        #expect(try FontFace(data: roboto.withOS2(width: widthClass)).width == width)
    }

    @Test
    func boldFaceWithoutOS2IsMatched() throws {
        let regular = try roboto.withoutOS2(macStyle: 0)
        let bold = try roboto.withoutOS2(macStyle: 0x1)
        let fonts = SVGFonts([.monospace: [.faces([.data(regular), .data(bold)])]])
        let body = """
            <text font-family="monospace">a</text><text font-family="monospace" font-weight="bold">b</text>
            """
        #expect(try SVGFontsTests.fonts(body, fonts: fonts) == [[.truetype(regular)], [.truetype(bold)]])
    }

    /// The condensed face is first, and the only bold one, but every text asks for the normal width
    @Test
    func mappedFaceOfNormalWidthIsPreferred() throws {
        let condensed = try roboto.withOS2(weight: 700, width: 3)
        let fonts = SVGFonts([.fantasy: [.faces([.data(condensed), .data(roboto)])]])
        let body = """
            <text font-family="fantasy">a</text><text font-family="fantasy" font-weight="bold">b</text>
            """
        #expect(
            try SVGFontsTests.fonts(body, fonts: fonts) == [
                [.truetype(roboto)],
                [.synthesized(.truetype(roboto), .bold)],
            ]
        )
    }

    @Test
    func mappedCondensedFaceIsUsedWhenThereIsNoOther() throws {
        let condensed = try roboto.withOS2(width: 3)
        let fonts = SVGFonts([.fantasy: [.data(condensed)]])
        #expect(
            try SVGFontsTests.fonts(#"<text font-family="fantasy">a</text>"#, fonts: fonts) == [[.truetype(condensed)]]
        )
    }
}

extension Data {

    /// A copy of a TrueType font with its `OS/2` weight and width classes replaced
    func withOS2(weight: UInt16? = nil, width: UInt16? = nil) throws -> Data {
        var data = self
        let os2 = try data.tableOffset(at: data.tableRecord("OS/2"))
        if let weight { data.setUInt16(weight, at: os2 + 4) }
        if let width { data.setUInt16(width, at: os2 + 6) }
        return data
    }

    /// A copy of a TrueType font whose `OS/2` table can't be found, with its `head` macStyle replaced
    func withoutOS2(macStyle: UInt16) throws -> Data {
        var data = self
        let os2 = try data.tableRecord("OS/2")
        data.replaceSubrange(os2..<os2 + 4, with: Data("none".utf8))
        data.setUInt16(macStyle, at: try data.tableOffset(at: data.tableRecord("head")) + 44)
        return data
    }

    /// Where the table directory's record for a table is
    private func tableRecord(_ tag: String) throws -> Int {
        try #require((0..<uint16(at: 4)).map { 12 + $0 * 16 }.first { self[$0..<$0 + 4].elementsEqual(tag.utf8) })
    }

    private func tableOffset(at record: Int) -> Int {
        uint16(at: record + 8) << 16 | uint16(at: record + 10)
    }

    private func uint16(at offset: Int) -> Int {
        Int(self[offset]) << 8 | Int(self[offset + 1])
    }

    private mutating func setUInt16(_ value: UInt16, at offset: Int) {
        self[offset] = UInt8(value >> 8)
        self[offset + 1] = UInt8(value & 0xFF)
    }
}
