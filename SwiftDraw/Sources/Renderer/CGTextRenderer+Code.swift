//
//  Image+CGText.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 15/6/21.
//  Copyright 2021 Simon Whitty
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

public extension CGTextRenderer {

    typealias Size = (width: Int, height: Int)

    static func render(
        named name: String,
        in bundle: Bundle = Bundle.main,
        size: Size? = nil,
        options: SVG.Options,
        fonts: SVGFonts? = nil,
        api: CGTextRenderer.API,
        precision: Int
    ) throws -> String {
        guard let url = bundle.url(forResource: name, withExtension: nil) else {
            throw Error("File not found.")
        }
        return try render(fileURL: url, size: size, options: options, fonts: fonts, api: api, precision: precision)
    }

    static func render(
        fileURL: URL,
        size: Size? = nil,
        options: SVG.Options,
        fonts: SVGFonts? = nil,
        api: CGTextRenderer.API,
        precision: Int
    ) throws -> String {
        let svg = try DOM.SVG.parse(fileURL: fileURL)
        let size = makeSize(svg: svg, size: size)
        return cgCodeText(
            api: api,
            name: makeIdentifier(for: fileURL),
            svg: svg,
            size: size,
            options: options,
            fonts: fonts,
            precision: precision
        )
    }

    static func render(
        data: Data,
        options: SVG.Options,
        fonts: SVGFonts? = nil,
        api: CGTextRenderer.API,
        precision: Int
    ) throws -> String {
        let svg = try DOM.SVG.parse(data: data)
        let size = makeSize(svg: svg, size: nil)
        return cgCodeText(
            api: api,
            name: "Image",
            svg: svg,
            size: size,
            options: options,
            fonts: fonts,
            precision: precision
        )
    }

    static func renderPath(from svgPath: String) throws -> String {
        let domPath = try XMLParser().parsePath(from: svgPath)
        let layerPath = try LayerTree.Builder.createPath(from: domPath)
        let formatter = CoordinateFormatter(delimeter: .commaSpace, precision: .capped(max: 3))
        return renderPath(from: layerPath, formatter: formatter)
    }

    private static func makeSize(svg: DOM.SVG, size: Size?) -> LayerTree.Size {
        guard let size = size else {
            return LayerTree.Size(svg.width, svg.height)
        }
        return LayerTree.Size(LayerTree.Float(size.width), LayerTree.Float(size.height))
    }

    private static func cgCodeText(
        api: CGTextRenderer.API,
        name: String,
        svg: DOM.SVG,
        size: LayerTree.Size,
        options: SVG.Options,
        fonts: SVGFonts?,
        precision: Int
    ) -> String {
        let layer = LayerTree.Builder(svg: svg, fonts: SVGFonts.resolve(fonts)).makeLayer()
        let commandSize = LayerTree.Size(svg.width, svg.height)

        let formatter = CoordinateFormatter(
            delimeter: .commaSpace,
            precision: .capped(max: precision)
        )

        let generator = LayerTree.CommandGenerator(
            provider: CGTextProvider(formatter: formatter, premultipliesGradients: api == .swiftUI),
            size: commandSize,
            options: options
        )

        // Generated SwiftUI code applies the filters SwiftUI has an equivalent of with its GraphicsContext:
        // it has no other filters, so prefers them where SVGView would use SwiftDraw's own.
        let canvasFilters: CanvasFilterMode =
            api == .swiftUI && !options.contains(.softwareFilters) ? .preferred : .software
        let tree = generator.renderTree(for: layer, colorConverter: .default, canvasFilters: canvasFilters)

        let renderer = CGTextRenderer(
            api: api,
            name: name,
            size: size,
            commandSize: commandSize,
            formatter: formatter
        )
        if tree.hasCanvasFilters {
            renderer.performCanvas(tree)
        } else {
            // code is written once and read: state it sets twice is left out
            let optimizer = LayerTree.CommandOptimizer<CGTextTypes>(
                options: [.skipRedundantState, .skipInitialSaveState]
            )
            renderer.perform(optimizer.optimizeCommands(tree.commands))
        }

        return renderer.makeText()
    }

    private struct Error: LocalizedError {
        var errorDescription: String?

        init(_ message: String) {
            self.errorDescription = message
        }
    }
}

extension CGTextRenderer {

    /// The file's name as part of an identifier: `p5.js-logo.svg` is `P5JsLogo`.
    /// Anything but letters and digits separates words, so the result is always valid within a name.
    static func makeIdentifier(for fileURL: URL) -> String {
        let identifier = fileURL.deletingPathExtension().lastPathComponent
            .split(whereSeparator: { !($0.isLetter || $0.isNumber) })
            .map { $0.capitalized }
            .joined()
        return identifier.isEmpty ? "Image" : identifier
    }
}
