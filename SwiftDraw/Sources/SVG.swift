//
//  SVG.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 24/5/17.
//  Copyright 2020 Simon Whitty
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

import SwiftDrawDOM
public import Foundation

#if compiler(<6.2)
// #warning("SwiftDraw will soon remove support for Swift 6.1")
#endif

#if canImport(CoreGraphics)
import CoreGraphics

public struct SVG: Hashable, Sendable {
    public private(set) var size: CGSize

    // What a renderer draws the image from: made once, and shared by every copy.
    // see: RenderTree.swift
    private(set) var tree: RenderTree<CGTypes>

    // From the space of the tree to that of the image, which sized, scaled, translated and expanded change
    // in place of the tree.
    private(set) var transform: CGAffineTransform = .identity

    // The commands a renderer performs to draw the image.
    var commands: [RendererCommand<CGTypes>] {
        let commands = tree.commands
        return transform.isIdentity ? commands : [.concatenate(transform: transform)] + commands
    }

    // Whether a SwiftUI GraphicsContext is to draw any of the filters: none when created with
    // Options.softwareFilters, or where its filters were not measured.
    var hasCanvasFilters: Bool {
        Self.hasNativeFilters && tree.hasCanvasFilters
    }

    // The systems the filters of GraphicsContext were measured on: the order they apply in, the radius of
    // a blur, when a colour matrix is clamped. Earlier ones are given SwiftDraw's own filters.
    private static var hasNativeFilters: Bool {
        if #available(iOS 17.0, macOS 14.0, tvOS 17.0, watchOS 10.0, *) {
            return true
        }
        return false
    }

    /// Loads an SVG file, using the copy in `SVGGCache.shared` when the file was loaded before with the
    /// same options and fonts.
    ///
    /// - Parameter fonts: The fonts to use for the families the SVG asks for; `SVGFonts.default` when nil.
    ///   Fonts are chosen while the SVG is parsed, so the SVG keeps them wherever it is drawn.
    public init?(fileURL url: URL, options: SVG.Options = .default, fonts: SVGFonts? = nil) {
        let fonts = SVGFonts.resolve(fonts)
        if let svg = SVGGCache.shared.svg(fileURL: url, options: options, fonts: fonts) {
            self = svg
        } else {
            do {
                let svg = try DOM.SVG.parse(fileURL: url)
                self.init(dom: svg, options: options, fonts: fonts)
                SVGGCache.shared.setSVG(self, for: url, options: options, fonts: fonts)
            } catch {
                XMLParser.logParsingError(for: error, filename: url.lastPathComponent, parsing: nil)
                return nil
            }
        }
    }

    init?(fileURL url: URL, options: SVG.Options, defaultViewport: CGSize?, fonts: SVGFonts? = nil) {
        let viewport = defaultViewport.map {
            XMLParser.Viewport(width: $0.width, height: $0.height)
        }
        do {
            let svg = try DOM.SVG.parse(fileURL: url, defaultViewport: viewport)
            self.init(dom: svg, options: options, fonts: fonts)
        } catch {
            XMLParser.logParsingError(for: error, filename: url.lastPathComponent, parsing: nil)
            return nil
        }
    }

    public init?(
        named name: String,
        in bundle: Bundle = Bundle.main,
        options: SVG.Options = .default,
        fonts: SVGFonts? = nil
    ) {
        guard let url = bundle.url(forResource: name, withExtension: nil) else { return nil }
        self.init(fileURL: url, options: options, fonts: fonts)
    }

    public init?(xml: String, options: SVG.Options = .default, fonts: SVGFonts? = nil) {
        guard let data = xml.data(using: .utf8) else { return nil }
        self.init(data: data, options: options, fonts: fonts)
    }

    public init?(data: Data, options: SVG.Options = .default, fonts: SVGFonts? = nil) {
        guard let svg = try? SVG(parsing: data, options: options, fonts: fonts) else { return nil }
        self = svg
    }

    public struct Options: OptionSet, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        public static var hideUnsupportedFilters: Options { Options(rawValue: 1 << 0) }
        /// Draws elements that reference a `<filter>` without applying it, as SwiftDraw did before filters were rendered.
        /// Skips the offscreen filter layers, and takes precedence over `hideUnsupportedFilters`.
        public static var disableFilters: Options { Options(rawValue: 1 << 1) }
        /// Draws every filter with SwiftDraw's own implementation, as images, PDF, UIKit and AppKit do.
        ///
        /// Without it SwiftUI draws the filters its `GraphicsContext` draws the same: see
        /// `preferSwiftUIFilters`. Use it if one of those looks wrong; it takes precedence.
        public static var softwareFilters: Options { Options(rawValue: 1 << 2) }

        /// Draws every filter SwiftUI's `GraphicsContext` has an equivalent of with it, where the result may
        /// differ a little from SwiftDraw's own filters, which are true to SVG: SwiftUI's take far less
        /// work, most of all while the size of a view changes.
        ///
        /// Without it SwiftUI draws only the filters it draws as SwiftDraw does. Either way that applies to
        /// `SVGView` and `GraphicsContext.draw(_:in:)` on iOS 17, macOS 14, tvOS 17 and watchOS 10 or
        /// later; tiled and 9-sliced views always use SwiftDraw's. Generated SwiftUI code has no other
        /// filters, so always draws those SwiftUI has an equivalent of.
        ///
        /// A `Canvas` you draw into yourself should have the colour mode `.nonLinear`, or use
        /// `softwareFilters`: a linear canvas applies every colour matrix to linear values, those of filters
        /// in sRGB included.
        public static var preferSwiftUIFilters: Options { Options(rawValue: 1 << 3) }

        public static var `default`: Options { [] }
    }
}

public extension SVG {

    func sized(_ s: CGSize) -> SVG {
        guard size != s else { return self }

        let sx = s.width / size.width
        let sy = s.height / size.height

        var copy = self
        copy.transform = transform.concatenating(CGAffineTransform(scaleX: sx, y: sy))
        copy.size = s
        return copy
    }

    func scaled(_ factor: CGFloat) -> SVG {
        scaled(x: factor, y: factor)
    }

    func scaled(x: CGFloat, y: CGFloat) -> SVG {
        var copy = self

        copy.transform = transform.concatenating(CGAffineTransform(scaleX: x, y: y))
        copy.size = CGSize(
            width: size.width * x,
            height: size.height * y
        )
        return copy
    }

    func translated(tx: CGFloat, ty: CGFloat) -> SVG {
        var copy = self
        copy.transform = transform.concatenating(CGAffineTransform(translationX: tx, y: ty))
        return copy
    }

    func expanded(_ padding: CGFloat) -> SVG {
        expanded(top: padding, left: padding, bottom: padding, right: padding)
    }

    func expanded(
        top: CGFloat = 0,
        left: CGFloat = 0,
        bottom: CGFloat = 0,
        right: CGFloat = 0
    ) -> SVG {
        var copy = self
        copy.transform = transform.concatenating(CGAffineTransform(translationX: left, y: top))
        copy.size.width += left + right
        copy.size.height += top + bottom
        return copy
    }
}

extension SVG {

    init(parsing data: Data, options: Options, fonts: SVGFonts? = nil) throws {
        let svg = try DOM.SVG.parse(data: data)
        self.init(dom: svg, options: options, fonts: fonts)
    }

    init(dom: DOM.SVG, options: Options, fonts: SVGFonts? = nil) {
        self.size = CGSize(width: dom.width, height: dom.height)

        //To draw the image;
        // - XML is parsed into DOM.SVG
        // - DOM.SVG is converted into a LayerTree
        // - LayerTree is converted into a RenderTree
        // - RenderTree is drawn by a Renderer (to a CGContext)
        let layer = LayerTree.Builder(svg: dom, fonts: SVGFonts.resolve(fonts)).makeLayer()
        let generator = LayerTree.CommandGenerator(
            provider: CGProvider(),
            size: LayerTree.Size(dom.width, dom.height),
            options: options
        )
        self.tree = generator.renderTree(for: layer, colorConverter: .default)
    }
}

@available(*, unavailable, renamed: "SVG")
public enum Image {}

#else

public struct SVG: Sendable {
    public let size: CGSize

    init(dom: DOM.SVG, options: Options) {
        self.size = CGSize(width: CGFloat(dom.width), height: CGFloat(dom.height))
    }

    public struct Options: OptionSet {
        public let rawValue: Int
        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        public static var hideUnsupportedFilters: Options { Options(rawValue: 1 << 0) }
        /// Draws elements that reference a `<filter>` without applying it, as SwiftDraw did before filters were rendered.
        /// Skips the offscreen filter layers, and takes precedence over `hideUnsupportedFilters`.
        public static var disableFilters: Options { Options(rawValue: 1 << 1) }
        /// Draws every filter with SwiftDraw's own implementation: generated SwiftUI code, which otherwise
        /// draws the filters SwiftUI has an equivalent of, then draws without filters.
        public static var softwareFilters: Options { Options(rawValue: 1 << 2) }
        /// Draws every filter SwiftUI has an equivalent of with it, where the result may differ a little.
        public static var preferSwiftUIFilters: Options { Options(rawValue: 1 << 3) }

        public static var `default`: Options { [] }
    }
}

public extension SVG {

    func pngData(size: CGSize? = nil, scale: CGFloat = 1) -> Data? {
        return nil
    }

    func jpegData(size: CGSize? = nil, scale: CGFloat = 1, compressionQuality quality: CGFloat = 1) -> Data? {
        return nil
    }

    func pdfData(size: CGSize? = nil) -> Data? {
        return nil
    }

    static func pdfData(fileURL url: URL, size: CGSize? = nil) throws -> Data {
        throw DOM.Error.missing("not implemented")
    }

    func sized(_ s: CGSize) -> SVG { self }

    func scaled(_ factor: CGFloat) -> SVG { self }

    func scaled(x: CGFloat, y: CGFloat) -> SVG { self }

    func translated(tx: CGFloat, ty: CGFloat) -> SVG { self }

    func expanded(_ padding: CGFloat) -> SVG { self }

    func expanded(
        top: CGFloat = 0,
        left: CGFloat = 0,
        bottom: CGFloat = 0,
        right: CGFloat = 0
    ) -> SVG { self }
}
#endif

public extension SVG {

    mutating func size(_ s: CGSize) {
        self = sized(s)
    }

    mutating func scale(_ factor: CGFloat) {
        self = scaled(factor)
    }

    mutating func scale(x: CGFloat, y: CGFloat) {
        self = scaled(x: x, y: y)
    }

    mutating func translate(tx: CGFloat, ty: CGFloat) {
        self = translated(tx: tx, ty: ty)
    }

    mutating func expand(_ padding: CGFloat) {
        self = expanded(padding)
    }

    mutating func expand(
        top: CGFloat = 0,
        left: CGFloat = 0,
        bottom: CGFloat = 0,
        right: CGFloat = 0
    ) {
        self = expanded(top: top, left: left, bottom: bottom, right: right)
    }
}
