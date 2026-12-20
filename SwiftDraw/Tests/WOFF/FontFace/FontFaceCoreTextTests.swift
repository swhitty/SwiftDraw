//
//  FontFaceCoreTextTests.swift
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

#if canImport(CoreText)
import CoreText
import Foundation
import Testing
@testable import SwiftDrawWOFF

/// Every glyph's outline is the one CoreText reads from the font
struct FontFaceCoreTextTests {

    @Test(arguments: fonts)
    func `has the glyphs CoreText has`(name: String, glyphCount: Int) throws {
        let font = try FontFace.load(name)
        let ctFont = try makeCTFont(name, size: font.unitsPerEm)
        #expect(font.glyphCount == glyphCount)
        #expect(CTFontGetGlyphCount(ctFont) == glyphCount)
    }

    @Test(arguments: fonts.map(\.0))
    func `line metrics match CoreText`(name: String) throws {
        let font = try FontFace.load(name)
        let ctFont = try makeCTFont(name, size: font.unitsPerEm)
        #expect(font.ascender == Int(CTFontGetAscent(ctFont).rounded()))
        #expect(font.descender == -Int(CTFontGetDescent(ctFont).rounded()))
        #expect(font.lineGap == Int(CTFontGetLeading(ctFont).rounded()))
        // CoreText reads these from OS/2 version 2 and later; for earlier versions it measures glyphs instead
        if let capHeight = font.capHeight {
            #expect(capHeight == Int(CTFontGetCapHeight(ctFont).rounded()))
        }
        if let xHeight = font.xHeight {
            #expect(xHeight == Int(CTFontGetXHeight(ctFont).rounded()))
        }
    }

    @Test(arguments: glyphs)
    func `outline matches CoreText`(name: String, glyph: UInt16) throws {
        let font = try FontFace.load(name)
        let ctFont = try makeCTFont(name, size: font.unitsPerEm)
        var expected = [GlyphOutline.Segment]()
        CTFontCreatePathForGlyph(ctFont, glyph, nil)?.applyWithBlock { element in
            let p = element.pointee.points
            func point(_ index: Int) -> GlyphOutline.Point {
                GlyphOutline.Point(x: p[index].x, y: p[index].y)
            }
            switch element.pointee.type {
            case .moveToPoint: expected.append(.move(to: point(0)))
            case .addLineToPoint: expected.append(.line(to: point(0)))
            case .addQuadCurveToPoint: expected.append(.quadratic(control: point(0), to: point(1)))
            case .closeSubpath: expected.append(.close)
            default: Issue.record("unexpected cubic in glyph \(glyph)")
            }
        }
        #expect(font.outline(of: GlyphID(glyph)).segments == expected)
    }
}

private let fonts: [(String, Int)] = [
    ("Roboto-Regular.ttf", 1250),
    ("Silkscreen-Regular.ttf", 220),
]

private let glyphs: [(String, UInt16)] = fonts.flatMap { name, count in
    (0..<count).map { (name, UInt16($0)) }
}

private func makeCTFont(_ name: String, size: Int) throws -> CTFont {
    let data = try Data(contentsOf: Bundle.test.url(forResource: name))
    let provider = try #require(CGDataProvider(data: data as CFData))
    let cgFont = try #require(CGFont(provider))
    return CTFontCreateWithGraphicsFont(cgFont, CGFloat(size), nil, nil)
}
#endif
