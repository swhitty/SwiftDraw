//
//  WebPImageTests.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 1/12/26.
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

@testable import SwiftDraw
@testable import SwiftDrawDOM
import Foundation
import Testing

struct LayerTreeWebPImageTests {

    @Test
    func mimeTypeCreatesWebPBitmap() throws {
        let data = Data([0x52, 0x49, 0x46, 0x46])
        let image = try #require(LayerTree.Image(mimeType: "image/webp", data: data))
        #expect(image.bitmap == .webp(data))
        #expect(LayerTree.Image(mimeType: "image/webp", data: Data()) == nil)
    }

    @Test
    func elementCreatesWebPImage() throws {
        let image = DOM.Image(href: try #require(URL(maybeData: "data:image/webp;base64,f00d")))
        guard case .image(let contents) = try LayerTree.Builder.makeImageContents(from: image) else {
            Issue.record("expected image contents")
            return
        }
        #expect(try contents.bitmap == .webp(#require(Data(base64Encoded: "f00d"))))
    }
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit

/// WebP images through the CoreGraphics renderer, checked by pixel.
struct CGWebPImageTests {

    // 32x32: red, lime over blue, and yellow (lossy) or transparent (lossless)
    static let lossy =
        "UklGRnAAAABXRUJQVlA4IGQAAABQBACdASogACAAAMASJaACdMoRwN4B+AH7AfyvnDNAuwH7Afx3P+xEhqVAAP76IZf/d2/bVu//WpPSLJyv+tdpBBmQ76x2geI/3/D7sNIud/SS3Tl2G/8y3UoMlf8NcKMNSAAA"
    static let lossless =
        "UklGRjgAAABXRUJQVlA4TCwAAAAvH8AHEB8gEEjaH3qN+RcQFPk/2vwH8KWAMNtokpOc5BHcP6L/sW1Vv6oAvw=="

    private func render(_ contents: String) throws -> NSBitmapImageRep {
        let xml = """
            <svg xmlns="http://www.w3.org/2000/svg" width="64" height="64">\(contents)</svg>
            """
        let svg = SVG(dom: try DOM.SVG.parse(xml: xml), options: .default)
        return try #require(NSBitmapImageRep(data: svg.pngData(scale: 1)))
    }

    private func components(_ bitmap: NSBitmapImageRep, x: Int, y: Int) throws -> [CGFloat] {
        let color = try #require(bitmap.colorAt(x: x, y: y))
        return [color.redComponent, color.greenComponent, color.blueComponent, color.alphaComponent]
    }

    private func expectColor(
        _ expected: [CGFloat],
        in bitmap: NSBitmapImageRep,
        x: Int,
        y: Int,
        sourceLocation: SourceLocation = #_sourceLocation
    ) throws {
        let actual = try components(bitmap, x: x, y: y)
        let isClose = zip(actual, expected).allSatisfy { abs($0 - $1) < 0.06 }
        #expect(isClose, "\(actual) is not \(expected)", sourceLocation: sourceLocation)
    }

    @Test
    func lossyImageIsDrawn() throws {
        let bitmap = try render(#"<image width="64" height="64" href="data:image/webp;base64,\#(Self.lossy)"/>"#)
        try expectColor([1, 0, 0, 1], in: bitmap, x: 16, y: 16)
        try expectColor([0, 1, 0, 1], in: bitmap, x: 48, y: 16)
        try expectColor([0, 0, 1, 1], in: bitmap, x: 16, y: 48)
        try expectColor([1, 1, 0, 1], in: bitmap, x: 48, y: 48)
    }

    @Test
    func losslessImageKeepsTransparency() throws {
        let bitmap = try render(#"<image width="64" height="64" href="data:image/webp;base64,\#(Self.lossless)"/>"#)
        try expectColor([1, 0, 0, 1], in: bitmap, x: 16, y: 16)
        try expectColor([0, 1, 0, 1], in: bitmap, x: 48, y: 16)
        try expectColor([0, 0, 1, 1], in: bitmap, x: 16, y: 48)
        #expect(try components(bitmap, x: 48, y: 48).last == 0)
    }

    @Test
    func feImageIsDrawn() throws {
        let bitmap = try render(
            """
            <filter id="f" x="0" y="0" width="1" height="1">
                <feImage href="data:image/webp;base64,\(Self.lossless)"/>
            </filter>
            <rect width="64" height="64" filter="url(#f)"/>
            """
        )
        try expectColor([1, 0, 0, 1], in: bitmap, x: 16, y: 16)
        try expectColor([0, 0, 1, 1], in: bitmap, x: 16, y: 48)
        #expect(try components(bitmap, x: 48, y: 48).last == 0)
    }
}
#endif
