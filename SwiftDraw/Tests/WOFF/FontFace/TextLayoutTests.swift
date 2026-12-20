//
//  TextLayoutTests.swift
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
import Testing
@testable import SwiftDrawWOFF

struct TextLayoutTests {

    @Test
    func `lays out in font units`() throws {
        let layout = try FontFace.load("Roboto-Regular.ttf").layout("AW")
        #expect(layout.glyphs.map(\.id) == [GlyphID(37), GlyphID(59)])
        #expect(layout.glyphs.map(\.x) == [0, 1336])
        #expect(layout.glyphs.map(\.advance) == [1336, 1817])
        #expect(layout.width == 3153)
        #expect(layout.missing.isEmpty)
    }

    @Test
    func `scales to a font size`() throws {
        // 1024 is half an em of 2048 units
        let layout = try FontFace.load("Roboto-Regular.ttf").layout("AW", size: 1024)
        #expect(layout.glyphs.map(\.x) == [0, 668])
        #expect(layout.glyphs.map(\.advance) == [668, 908.5])
        #expect(layout.width == 1576.5)
    }

    @Test
    func `lays out missing scalars as notdef`() throws {
        let font = try FontFace.load("Roboto-Regular.ttf")
        let notdef = Double(font.advance(of: .notdef))
        let layout = font.layout("A一😀一")

        #expect(layout.glyphs.map(\.id) == [GlyphID(37), .notdef, .notdef, .notdef])
        #expect(layout.glyphs.map(\.x) == [0, 1336, 1336 + notdef, 1336 + notdef * 2])
        #expect(layout.width == 1336 + notdef * 3)
        #expect(layout.missing == ["一", "😀"])
    }

    @Test(arguments: ["Á", "A\u{301}", "😀A", "e\u{301}e"])
    func `lays out one glyph per scalar`(text: String) throws {
        let layout = try FontFace.load("Roboto-Regular.ttf").layout(text)
        #expect(layout.glyphs.map { text.unicodeScalars[$0.index] } == Array(text.unicodeScalars))
    }

    @Test
    func `lays out empty text`() throws {
        let layout = try FontFace.load("Roboto-Regular.ttf").layout("")
        #expect(layout.glyphs.isEmpty)
        #expect(layout.width == 0)
        #expect(layout.missing.isEmpty)
    }
}
