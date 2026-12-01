//
//  AVIFImageTests.swift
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

@testable import SwiftDraw
@testable import SwiftDrawDOM
import Foundation
import Testing

struct LayerTreeAVIFImageTests {

    @Test
    func mimeTypeCreatesAVIFBitmap() throws {
        let data = Data([0x66, 0x74, 0x79, 0x70])
        let image = try #require(LayerTree.Image(mimeType: "image/avif", data: data))
        #expect(image.bitmap == .avif(data))
        #expect(LayerTree.Image(mimeType: "image/avif", data: Data()) == nil)
    }

    @Test
    func elementCreatesAVIFImage() throws {
        let image = DOM.Image(href: try #require(URL(maybeData: "data:image/avif;base64,f00d")))
        let data = try #require(Data(base64Encoded: "f00d"))
        #expect(try LayerTree.Builder.makeImageContents(from: image) == .image(LayerTree.Image(bitmap: .avif(data))))
    }
}

#if canImport(AppKit) && !targetEnvironment(macCatalyst)
import AppKit

/// AVIF images through the CoreGraphics renderer, checked by pixel.
struct CGAVIFImageTests {

    // 32x32: red, lime over blue, and yellow (opaque) or nothing (transparent)
    static let opaque =
        "AAAAIGZ0eXBhdmlmAAAAAE1pUHJhdmlmbWlhZm1pZjEAAAEhbWV0YQAAAAAAAAAhaGRscgAAAAAAAAAAcGljdAAAAAAAAAAAAAAAAAAAAAAkZGluZgAAABxkcmVmAAAAAAAAAAEAAAAMdXJsIAAAAAEAAAAOcGl0bQAAAAAAAQAAACNpaW5mAAAAAAABAAAAFWluZmUCAAAAAAEAAGF2MDEAAAAAgWlwcnAAAABgaXBjbwAAABNjb2xybmNseAACAAIABoAAAAAMY2xsaQDLAEAAAAAUaXNwZQAAAAAAAAAgAAAAIAAAAAlpcm90AAAAABBwaXhpAAAAAAMICAgAAAAMYXYxQ4EADAAAAAAZaXBtYQAAAAAAAAABAAEGgQIDBYaEAAAAHmlsb2MAAAAARAAAAQABAAAAAQAAAVEAAABGAAAAAW1kYXQAAAAAAAAAVhIACg0AAAACJ/5//AgQEDQgMjMQAYwAAAIAtNS4qoqWZUi4t7rI7EiOMFHpDnVsaJkmaJ2NcglAKVHi4LGgMgHyjqn4C1w="
    static let transparent =
        "AAAAIGZ0eXBhdmlmAAAAAE1pUHJhdmlmbWlhZm1pZjEAAAG3bWV0YQAAAAAAAAAhaGRscgAAAAAAAAAAcGljdAAAAAAAAAAAAAAAAAAAAAAkZGluZgAAABxkcmVmAAAAAAAAAAEAAAAMdXJsIAAAAAEAAAAOcGl0bQAAAAAAAQAAADhpaW5mAAAAAAACAAAAFWluZmUCAAAAAAEAAGF2MDEAAAAAFWluZmUCAAABAAIAAGF2MDEAAAAAGmlyZWYAAAAAAAAADmF1eGwAAgABAAEAAADaaXBycAAAALFpcGNvAAAAE2NvbHJuY2x4AAIAAgAGgAAAAAxjbGxpAMsAQAAAABRpc3BlAAAAAAAAACAAAAAgAAAACWlyb3QAAAAAEHBpeGkAAAAAAwgICAAAAA5waXhpAAAAAAEIAAAAN2F1eEMAAAAAdXJuOm1wZWc6aGV2YzoyMDE1OmF1eGlkOjEAAAAADAAAAAhOAaUEAAH+QAAAAAxhdjFDgQAMAAAAAAxhdjFDgQAcAAAAACFpcG1hAAAAAAAAAAIAAQaBAgMFiIQAAgUDBoeJhAAAACxpbG9jAAAAAEQAAAIAAQAAAAEAAAHnAAAARQACAAAAAQAAAiwAAAAhAAAAAW1kYXQAAAAAAAAAdhIACg0AAAACJ/5//AgQEDQgMjIQAYwAAAIAtNS4qoqWZUi4t7rI7EiOMFHpDnVsaJkmaJ2NcglAKVHi4LGsOeB8cbroHBIACgkAAAACJ/5//BUyEhABjgAgiLTvznZYkg6DJ58rCA=="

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
    func opaqueImageIsDrawn() throws {
        let bitmap = try render(#"<image width="64" height="64" href="data:image/avif;base64,\#(Self.opaque)"/>"#)
        try expectColor([1, 0, 0, 1], in: bitmap, x: 16, y: 16)
        try expectColor([0, 1, 0, 1], in: bitmap, x: 48, y: 16)
        try expectColor([0, 0, 1, 1], in: bitmap, x: 16, y: 48)
        try expectColor([1, 1, 0, 1], in: bitmap, x: 48, y: 48)
    }

    @Test
    func imageKeepsTransparency() throws {
        let bitmap = try render(#"<image width="64" height="64" href="data:image/avif;base64,\#(Self.transparent)"/>"#)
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
                <feImage href="data:image/avif;base64,\(Self.transparent)"/>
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
