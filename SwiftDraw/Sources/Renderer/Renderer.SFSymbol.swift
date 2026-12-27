//
//  Renderer.SFSymbol.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 18/8/22.
//  Copyright 2022 Simon Whitty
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

import SwiftDrawBezierPath
import SwiftDrawDOM
public import Foundation

public struct SFSymbolRenderer {

    private let size: SizeCategory
    private let options: SVG.Options
    private let insets: CommandLine.Insets
    private let insetsUltralight: CommandLine.Insets
    private let insetsBlack: CommandLine.Insets
    private let formatter: CoordinateFormatter
    private let isLegacyInsets: Bool
    private let ultralightStrokeScale: StrokeWidthScale?
    private let blackStrokeScale: StrokeWidthScale?
    private let fonts: SVGFonts?

    public enum SizeCategory {
        case small
        case medium
        case large
    }

    public init(
        size: SizeCategory,
        options: SVG.Options,
        insets: CommandLine.Insets,
        insetsUltralight: CommandLine.Insets,
        insetsBlack: CommandLine.Insets,
        precision: Int,
        isLegacyInsets: Bool,
        ultralightStrokeScale: StrokeWidthScale? = nil,
        blackStrokeScale: StrokeWidthScale? = nil,
        fonts: SVGFonts? = nil
    ) {
        self.size = size
        self.options = options
        self.insets = insets
        self.insetsUltralight = insetsUltralight
        self.insetsBlack = insetsBlack
        self.formatter = CoordinateFormatter(
            delimeter: .comma,
            precision: .capped(max: precision)
        )
        self.isLegacyInsets = isLegacyInsets
        self.ultralightStrokeScale = ultralightStrokeScale
        self.blackStrokeScale = blackStrokeScale
        self.fonts = SVGFonts.resolve(fonts)
    }

    /// The template and the insets it was aligned with.
    public struct Result: Sendable {
        /// The SF Symbol template, as SVG.
        public var svg: String

        /// The insets the regular variant was aligned with, in the units of its source SVG.
        ///
        /// Every edge is set: an edge left as `auto` holds the value it was given. Passing them back
        /// to the renderer aligns the symbol exactly as before, so they can start an edit.
        public var insets: CommandLine.Insets

        /// The insets the ultralight variant was aligned with, every edge set.
        public var insetsUltralight: CommandLine.Insets

        /// The insets the black variant was aligned with, every edge set.
        public var insetsBlack: CommandLine.Insets
    }

    public func render(regular: URL, ultralight: URL?, black: URL?) throws -> String {
        try render(
            default: DOM.SVG.parse(fileURL: regular),
            ultralight: makeVariant(
                regular: { try DOM.SVG.parse(fileURL: regular) },
                explicit: ultralight.map { try DOM.SVG.parse(fileURL: $0) },
                scale: ultralightStrokeScale,
                variant: .ultralight
            ),
            black: makeVariant(
                regular: { try DOM.SVG.parse(fileURL: regular) },
                explicit: black.map { try DOM.SVG.parse(fileURL: $0) },
                scale: blackStrokeScale,
                variant: .black
            )
        )
    }

    /// Renders the SF Symbol template from SVG documents in memory.
    ///
    /// Unlike ``render(regular:ultralight:black:)``, the insets each variant was aligned with are returned
    /// rather than logged.
    /// - Parameters:
    ///   - regular: the SVG for the regular weight.
    ///   - ultralight: an SVG for the ultralight weight; otherwise derived from `regular`.
    ///   - black: an SVG for the black weight; otherwise derived from `regular`.
    public func render(regular: Data, ultralight: Data? = nil, black: Data? = nil) throws -> Result {
        try makeResult(
            default: DOM.SVG.parse(data: regular),
            ultralight: makeVariant(
                regular: { try DOM.SVG.parse(data: regular) },
                explicit: ultralight.map { try DOM.SVG.parse(data: $0) },
                scale: ultralightStrokeScale,
                variant: .ultralight
            ),
            black: makeVariant(
                regular: { try DOM.SVG.parse(data: regular) },
                explicit: black.map { try DOM.SVG.parse(data: $0) },
                scale: blackStrokeScale,
                variant: .black
            )
        )
    }

    /// The SVG for a variant: the explicit one, or the regular one with its strokes scaled.
    /// `regular` parses a fresh copy, as scaling changes the DOM in place.
    private func makeVariant(
        regular: () throws -> DOM.SVG,
        explicit: DOM.SVG?,
        scale: StrokeWidthScale?,
        variant: Variant
    ) throws -> DOM.SVG? {
        if let explicit {
            if scale != nil {
                LogSink.warning("explicit --\(variant.rawValue) overrides --\(variant.rawValue)-stroke-width.")
            }
            return explicit
        }
        guard let scale else { return nil }
        let dom = try regular()
        let count = StrokeWidthScaler.scale(dom, by: scale)
        if count == 0 {
            LogSink.warning("--\(variant.rawValue)-stroke-width has no effect: source SVG has no stroke-width values.")
        }
        return dom
    }

    /// Renders the template, logging the insets each variant was aligned with as the command line prints them.
    func render(default image: DOM.SVG, ultralight: DOM.SVG?, black: DOM.SVG?) throws -> String {
        let result = try makeResult(default: image, ultralight: ultralight, black: black)
        Self.printInsets(result.insets, variant: .regular)
        Self.printInsets(result.insetsUltralight, variant: .ultralight)
        Self.printInsets(result.insetsBlack, variant: .black)
        return result.svg
    }

    func makeResult(default image: DOM.SVG, ultralight: DOM.SVG?, black: DOM.SVG?) throws -> Result {
        let variants = Self.getVariantPaths(regular: image, ultralight: ultralight, black: black, fonts: fonts)
        guard let pathsRegular = variants.regular else {
            throw Error("No valid content found.")
        }
        var template = try SFSymbolTemplate.make()

        template.svg.styles = image.styles.map(makeSymbolStyleSheet)

        let boundsRegular = try makeBounds(
            svg: image,
            paths: pathsRegular,
            destination: template.regular.bounds,
            for: .regular
        )
        template.regular.appendPaths(pathsRegular, from: boundsRegular, isLegacy: isLegacyInsets)
        let insetsRegular = Self.makeInsets(from: boundsRegular, in: image)

        let insetsUltralight: CommandLine.Insets
        if let ultralight = ultralight,
            let paths = variants.ultralight
        {
            let bounds = try makeBounds(
                svg: ultralight,
                paths: paths,
                destination: template.ultralight.bounds,
                for: .ultralight
            )
            template.ultralight.appendPaths(paths, from: bounds, isLegacy: isLegacyInsets)
            insetsUltralight = Self.makeInsets(from: bounds, in: ultralight)
        } else {
            let bounds = try makeBounds(
                svg: image,
                paths: pathsRegular,
                destination: template.ultralight.bounds,
                for: .ultralight
            )
            template.ultralight.appendPaths(pathsRegular, from: bounds, isLegacy: isLegacyInsets)
            insetsUltralight = Self.makeInsets(from: bounds, in: image)
        }

        let insetsBlack: CommandLine.Insets
        if let black = black,
            let paths = variants.black
        {
            let bounds = try makeBounds(svg: black, paths: paths, destination: template.black.bounds, for: .black)
            template.black.appendPaths(paths, from: bounds, isLegacy: isLegacyInsets)
            insetsBlack = Self.makeInsets(from: bounds, in: black)
        } else {
            let bounds = try makeBounds(
                svg: image,
                paths: pathsRegular,
                destination: template.black.bounds,
                for: .black
            )
            template.black.appendPaths(pathsRegular, from: bounds, isLegacy: isLegacyInsets)
            insetsBlack = Self.makeInsets(from: bounds, in: image)
        }

        template.normalizeVariants()
        try template.validateVariants()
        template.setSize(size)

        let element = try XML.Formatter.SVG(formatter: formatter).makeElement(from: template.svg)
        let formatter = XML.Formatter(spaces: 4)
        return Result(
            svg: formatter.encodeRootElement(element),
            insets: insetsRegular,
            insetsUltralight: insetsUltralight,
            insetsBlack: insetsBlack
        )
    }

    /// The insets that select `bounds` from the edges of `svg`.
    static func makeInsets(from bounds: LayerTree.Rect, in svg: DOM.SVG) -> CommandLine.Insets {
        CommandLine.Insets(
            top: bounds.minY,
            left: bounds.minX,
            bottom: svg.height - bounds.maxY,
            right: svg.width - bounds.maxX
        )
    }

    func makeSymbolStyleSheet(from stylesheet: DOM.StyleSheet) -> DOM.StyleSheet {
        var copy = stylesheet
        for selector in stylesheet.attributes.keys {
            switch selector {
            case .class(let name):
                if SFSymbolRenderer.containsAcceptedName(name) {
                    copy.attributes[selector] = stylesheet.attributes[selector]
                }
            case .id, .element:
                ()
            }
        }
        return copy
    }

    static func containsAcceptedName(_ string: String?) -> Bool {
        guard let string = string else { return false }
        return string.contains("hierarchical-") || string.contains("monochrome-") || string.contains("multicolor-")
            || string.contains("SFSymbolsPreview")
    }
}

extension SFSymbolRenderer {

    enum Variant: String {
        case regular
        case ultralight
        case black
    }

    func getInsets(for variant: Variant) -> CommandLine.Insets {
        switch variant {
        case .regular:
            return insets
        case .ultralight:
            return insetsUltralight
        case .black:
            return insetsBlack
        }
    }

    /// Space left between the content and each margin by auto alignment, in template units.
    static let autoMarginPadding: LayerTree.Float = 10

    /// The rect of the source SVG that is aligned to the template: its top and bottom map to the cap height
    /// and baseline, its left and right to the margins. Insets are measured from the edges of the SVG in its
    /// own units; any edge left as `auto` is derived from the content.
    func makeBounds(
        svg: DOM.SVG,
        paths: [SymbolPath],
        destination: LayerTree.Rect,
        for variant: Variant
    ) throws -> LayerTree.Rect {
        let content = Self.makeAutoBounds(for: paths)
        guard !isLegacyInsets else {
            return try makeLegacyBounds(svg: svg, auto: content, for: variant)
        }

        let insets = getInsets(for: variant)
        let width = svg.width
        let height = svg.height

        // auto sizes the content to fit within the default margins and between the baseline and cap height
        let autoScale = Self.makeFiniteScale(
            min(destination.width / content.width, destination.height / content.height)
        )
        let autoHeight = destination.height / autoScale
        let top = insets.top ?? (content.midY - autoHeight / 2)
        let bottom = insets.bottom ?? (height - content.midY - autoHeight / 2)
        let boundsHeight = height - top - bottom
        guard boundsHeight > 0 else {
            throw Error("Invalid insets")
        }

        // the padding is in template units, so it is converted at the scale the content is drawn
        let padding = Self.autoMarginPadding * boundsHeight / destination.height
        let left = insets.left ?? (content.minX - padding)
        let right = insets.right ?? (width - content.maxX - padding)
        let boundsWidth = width - left - right
        guard boundsWidth > 0 else {
            throw Error("Invalid insets")
        }

        return LayerTree.Rect(x: left, y: top, width: boundsWidth, height: boundsHeight)
    }

    /// Alignment from SwiftDraw 0.22 and earlier, with the `--legacy` option.
    func makeLegacyBounds(svg: DOM.SVG, auto: LayerTree.Rect, for variant: Variant) throws -> LayerTree.Rect {
        let insets = getInsets(for: variant)
        let width = svg.width
        let height = svg.height
        let top = insets.top ?? auto.minY
        let left = insets.left ?? auto.minX
        let bottom = insets.bottom ?? (height - auto.maxY)
        let right = insets.right ?? (width - auto.maxX)

        guard !insets.isEmpty else {
            return auto
        }
        let bounds = LayerTree.Rect(
            x: left,
            y: top,
            width: width - (left + right),
            height: height - (top + bottom)
        )
        guard bounds.width > 0 && bounds.height > 0 else {
            throw Error("Invalid insets")
        }
        return bounds
    }

    static func makeFiniteScale(_ scale: LayerTree.Float) -> LayerTree.Float {
        scale.isFinite && scale > 0 ? scale : 1
    }

    /// How a shape's stroke is added to a symbol. Cases are in order of preference.
    enum StrokeMode: Hashable, CaseIterable {
        /// a fill and its expanded stroke are one path, and hidden holes in a stroke are removed
        case merged
        /// a fill and its expanded stroke are two paths, and hidden holes in a stroke are shrunk to a point
        case separate
        /// as `separate`, with each curve halved this many times before it is stroked. How many pieces a curve's
        /// outline is made of depends on the width of the stroke, but not once the curve itself is short enough
        case divided(halvings: Int)
        /// the stroke of a filled shape is left out
        case fillOnly

        static let allCases: [StrokeMode] =
            [.merged, .separate] + (1...3).map { .divided(halvings: $0) } + [.fillOnly]
    }

    /// Paths for each variant that has its own source. Merging a fill with its stroke or removing a hole can
    /// give a shape a different structure at each weight, such as when a heavier stroke closes a hole. The
    /// weights can't be interpolated then, so each shape uses the first mode that suits every variant.
    static func getVariantPaths(
        regular: DOM.SVG,
        ultralight: DOM.SVG?,
        black: DOM.SVG?,
        fonts: SVGFonts? = nil
    ) -> (regular: [SymbolPath]?, ultralight: [SymbolPath]?, black: [SymbolPath]?) {
        let sources = [regular, ultralight, black]
        guard sources.compactMap({ $0 }).count > 1 else {
            return (getPaths(for: regular, fonts: fonts), nil, nil)
        }

        // the shapes of each variant, in each mode
        let variants = sources.compactMap { $0 }.map { makeVariantShapes(for: $0, fonts: fonts) }
        let shapeCount = variants[0].count
        let isMatched = variants.allSatisfy { $0.count == shapeCount }

        var paths = [[SymbolPath]](repeating: [], count: variants.count)
        for index in 0..<(isMatched ? shapeCount : 0) {
            let shapes = reorientingTogether(variants.map { $0[index] })
            let mode = makeStrokeMode { mode, normalizes in
                isInterpolatable(shapes.map { $0[mode] ?? [] }, normalizes: normalizes)
            }
            warnIfUnstroked(shapes, mode: mode)
            for i in paths.indices {
                paths[i] += shapes[i][mode] ?? []
            }
        }
        if !isMatched {
            // the sources have different shapes, so they can only be matched as a whole
            let wholes = Dictionary(
                uniqueKeysWithValues: StrokeMode.allCases.map { mode in
                    (mode, reorientingTogether(variants.map { $0.flatMap { $0[mode] ?? [] } }))
                }
            )
            let mode = makeStrokeMode { mode, normalizes in
                isInterpolatable(wholes[mode]!, normalizes: normalizes)
            }
            warnIfUnstroked(variants.flatMap { $0 }, mode: mode)
            paths = wholes[mode]!
        }

        var remaining = paths[...]
        func next(_ source: DOM.SVG?) -> [SymbolPath]? {
            guard source != nil, let first = remaining.popFirst(), !first.isEmpty else { return nil }
            return first
        }
        return (next(regular), next(ultralight), next(black))
    }

    /// The first mode whose paths match in every variant as they are, else the first whose paths can be repaired.
    /// Repairing pairs points of different parts of the outline, so a weight between the variants can look wrong.
    private static func makeStrokeMode(
        where isInterpolatable: (_ mode: StrokeMode, _ normalizes: Bool) -> Bool
    ) -> StrokeMode {
        let modes = StrokeMode.allCases.filter { $0 != .fillOnly }
        return modes.first { isInterpolatable($0, false) }
            ?? modes.first { $0 != .merged && isInterpolatable($0, true) }
            ?? .fillOnly
    }

    /// A shape at each weight, with its even-odd fills reoriented together in each mode.
    private static func reorientingTogether(_ shapes: [[StrokeMode: [SymbolPath]]]) -> [[StrokeMode: [SymbolPath]]] {
        var shapes = shapes
        for mode in StrokeMode.allCases {
            let together = reorientingTogether(shapes.map { $0[mode] ?? [] })
            for i in shapes.indices where shapes[i][mode] != nil {
                shapes[i][mode] = together[i]
            }
        }
        return shapes
    }

    /// The paths of each weight, with even-odd fills turned for the nonzero rule at every weight together, so
    /// the same subpaths are reversed in each and the weights still interpolate. Reoriented one at a time, a
    /// hole that closes up at one weight leaves the dot inside it turned there and the hole turned elsewhere.
    /// Where no one choice keeps every weight's fill, each keeps the path it was reoriented to on its own.
    static func reorientingTogether(_ variants: [[SymbolPath]]) -> [[SymbolPath]] {
        guard variants.count > 1, let first = variants.first, variants.allSatisfy({ $0.count == first.count }) else {
            return variants
        }
        var variants = variants
        for index in first.indices {
            let fills = variants.compactMap { $0[index].evenOddFill }
            guard fills.count == variants.count else { continue }
            let result = LayerTree.Path.reorientation(of: fills, rule: .evenodd)
            guard result.isMatched else { continue }
            for v in variants.indices {
                variants[v][index].path = result.paths[v]
            }
        }
        return variants
    }

    private static func warnIfUnstroked(_ shapes: [[StrokeMode: [SymbolPath]]], mode: StrokeMode) {
        guard mode == .fillOnly, shapes.contains(where: { $0[.fillOnly] != $0[.separate] }) else { return }
        LogSink.warning("stroke of a filled shape can't be interpolated between weights, drawn unstroked.")
    }

    private static func makeVariantShapes(for svg: DOM.SVG, fonts: SVGFonts?) -> [[StrokeMode: [SymbolPath]]] {
        let modes = StrokeMode.allCases.map { mode in
            (mode, Dictionary(grouping: getPaths(for: svg, strokeMode: mode, fonts: fonts) ?? [], by: \.source))
        }
        // clipping can leave a shape with paths in one mode and none in another
        let sources = Set(modes.flatMap { $0.1.keys }).sorted { $0.lexicographicallyPrecedes($1) }
        return sources.map { source in
            Dictionary(uniqueKeysWithValues: modes.map { ($0, $1[source] ?? []) })
        }
    }

    /// Whether the paths have the same structure in every variant. `normalizes` allows the differences that
    /// `SFSymbolTemplate.normalizeVariants()` repairs. Outlines of a union must match without it, as its points
    /// could be paired wrongly.
    static func isInterpolatable(_ variants: [[SymbolPath]], normalizes: Bool) -> Bool {
        guard let first = variants.first, variants.allSatisfy({ $0.count == first.count }) else { return false }
        return first.indices.allSatisfy { index in
            var segments = variants.map { makeDOMPath(for: $0[index].path).segments }
            if normalizes {
                // a variant without its own source uses the regular paths
                var a = segments[0]
                var b = segments[1]
                var c = segments[segments.count - 1]
                SFSymbolTemplate.normalizeSegments(&a, &b, &c)
                segments = [a, b, c]
            }
            return Set(segments.map { $0.map(\.commandType) }).count == 1
        }
    }

    static func getPaths(for svg: DOM.SVG, strokeMode: StrokeMode = .merged, fonts: SVGFonts? = nil) -> [SymbolPath]? {
        let layer = LayerTree.Builder(svg: svg, fonts: fonts).makeLayer()
        let paths = getSymbolPaths(for: layer, strokeMode: strokeMode)
        return paths.isEmpty ? nil : paths
    }

    struct SymbolPath: Equatable {
        var `class`: String?
        var path: LayerTree.Path
        /// The position of the shape within each of the layers that contain it.
        var source: [Int] = []
        /// An even-odd fill as drawn, before `path` turned it for the nonzero rule, so the weights of a symbol
        /// can be turned together.
        var evenOddFill: LayerTree.Path?
    }

    static func getSymbolPaths(
        for layer: LayerTree.Layer,
        ctm: LayerTree.Transform.Matrix = .identity,
        strokeMode: StrokeMode = .merged,
        source: [Int] = []
    ) -> [SymbolPath] {

        let isSFSymbolLayer = containsAcceptedName(layer.class)
        guard isSFSymbolLayer || layer.opacity > 0 else { return [] }
        if layer.mask != nil && layer.maskIsClip {
            // a clip drawn as a mask (text, mixed clip-rules, nested clip-path): keep the content unclipped
            LogSink.warning("clip-path unsupported in SF Symbols, drawn unclipped.")
        } else if layer.mask != nil {
            LogSink.warning("mask unsupported in SF Symbols.")
            return []
        }

        let ctm = ctm.concatenated(layer.transform.toMatrix())
        var paths = [SymbolPath]()

        let symbolClass = isSFSymbolLayer ? layer.class : nil

        for (index, c) in makeUnorderedContents(of: layer).enumerated() {
            let source = source + [index]
            switch c {
            case let .shape(shape, stroke, fill):

                if isVisible(fill), isVisible(stroke) {
                    paths += makeFillAndStrokePaths(
                        for: shape,
                        fill: fill,
                        stroke: stroke,
                        class: symbolClass,
                        ctm: ctm,
                        strokeMode: strokeMode,
                        source: source
                    )
                } else if let fillPath = makeFillPath(for: shape, fill: fill, preserve: isSFSymbolLayer) {
                    paths.append(
                        makeSymbolFill(fillPath, rule: fill.rule, class: symbolClass, ctm: ctm, source: source)
                    )
                } else if isSFSymbolLayer || isVisible(stroke) {
                    paths.append(
                        makeStrokePath(
                            for: shape,
                            stroke: stroke,
                            class: symbolClass,
                            ctm: ctm,
                            strokeMode: strokeMode,
                            source: source
                        )
                    )
                }

            case let .text(text, point, attributes):
                if let path = makePath(for: text, at: point, with: attributes) {
                    paths.append(SymbolPath(class: symbolClass, path: path.applying(matrix: ctm), source: source))
                }
            case .glyphs(let run):
                if let path = makePath(for: run) {
                    paths.append(SymbolPath(class: symbolClass, path: path.applying(matrix: ctm), source: source))
                }
            case .layer(let l):
                paths.append(contentsOf: getSymbolPaths(for: l, ctm: ctm, strokeMode: strokeMode, source: source))
            default:
                ()
            }
        }

        if !layer.clip.isEmpty {
            paths = applyClip(
                to: paths,
                clipShapes: layer.clip,
                clipRule: layer.clipRule,
                clipUnits: layer.clipUnits,
                ctm: ctm
            )
        }

        return paths
    }

    /// A symbol is one silhouette whatever the `paint-order`. A shape painted in another order is a
    /// group of its fill-only and stroke-only halves and its markers: the halves are put back together
    /// and the group is laid out as in the default order, so it gives the same paths.
    static func makeUnorderedContents(of layer: LayerTree.Layer) -> [LayerTree.Layer.Contents] {
        layer.contents.flatMap { contents -> [LayerTree.Layer.Contents] in
            guard case let .layer(group) = contents, group.isPaintOrdered else { return [contents] }
            var merged: (shape: LayerTree.Shape, stroke: LayerTree.StrokeAttributes, fill: LayerTree.FillAttributes)?
            for case let .shape(shape, stroke, fill) in group.contents {
                if var m = merged {
                    if stroke.color != .color(.none) { m.stroke = stroke }
                    if fill.fill != .color(.none) { m.fill = fill }
                    merged = m
                } else {
                    merged = (shape, stroke, fill)
                }
            }
            var result = [LayerTree.Layer.Contents]()
            if let merged {
                result.append(.shape(merged.shape, merged.stroke, merged.fill))
            }
            let markers = group.contents.filter {
                if case .shape = $0 { return false } else { return true }
            }
            guard !markers.isEmpty else { return result }
            // in the default order a shape with markers is a layer of the shape then its markers
            let l = LayerTree.Layer()
            l.contents = result + markers
            return [.layer(l)]
        }
    }

    static func applyClip(
        to paths: [SymbolPath],
        clipShapes: [LayerTree.ClipShape],
        clipRule: LayerTree.FillRule?,
        clipUnits: LayerTree.ClipUnits,
        ctm: LayerTree.Transform.Matrix
    ) -> [SymbolPath] {
        var result = [SymbolPath]()
        result.reserveCapacity(paths.count)
        for symbolPath in paths {
            if let clipped = intersect(
                path: symbolPath.path,
                with: clipShapes,
                clipRule: clipRule,
                clipUnits: clipUnits,
                clipCTM: ctm
            ) {
                result.append(SymbolPath(class: symbolPath.class, path: clipped, source: symbolPath.source))
            }
        }
        return result
    }

    static func isVisible(_ fill: LayerTree.FillAttributes) -> Bool {
        fill.fill != .none && fill.opacity > 0
    }

    static func isVisible(_ stroke: LayerTree.StrokeAttributes) -> Bool {
        stroke.color != .none && stroke.width > 0 && stroke.opacity > 0
    }

    /// The silhouette of a shape that is both filled and stroked: a single path, or the fill then the
    /// expanded stroke when they can't be merged or the mode needs them apart.
    static func makeFillAndStrokePaths(
        for shape: LayerTree.Shape,
        fill: LayerTree.FillAttributes,
        stroke: LayerTree.StrokeAttributes,
        class symbolClass: String?,
        ctm: LayerTree.Transform.Matrix,
        strokeMode: StrokeMode,
        source: [Int]
    ) -> [SymbolPath] {
        if strokeMode == .merged, let merged = mergeOutlines(for: shape.path, rule: fill.rule, stroke: stroke) {
            return [SymbolPath(class: symbolClass, path: merged.applying(matrix: ctm), source: source)]
        }
        var paths = [makeSymbolFill(shape.path, rule: fill.rule, class: symbolClass, ctm: ctm, source: source)]
        if strokeMode != .fillOnly {
            paths.append(
                makeStrokePath(
                    for: shape,
                    stroke: stroke,
                    class: symbolClass,
                    ctm: ctm,
                    strokeMode: strokeMode,
                    source: source
                )
            )
        }
        return paths
    }

    static func makeSymbolFill(
        _ path: LayerTree.Path,
        rule: LayerTree.FillRule,
        ctm: LayerTree.Transform.Matrix
    ) -> LayerTree.Path {
        let path = path.applying(matrix: ctm)
        return rule == .evenodd ? path.makeNonZero() : path
    }

    static func makeSymbolFill(
        _ path: LayerTree.Path,
        rule: LayerTree.FillRule,
        class symbolClass: String?,
        ctm: LayerTree.Transform.Matrix,
        source: [Int]
    ) -> SymbolPath {
        let drawn = path.applying(matrix: ctm)
        guard rule == .evenodd else {
            return SymbolPath(class: symbolClass, path: drawn, source: source)
        }
        return SymbolPath(class: symbolClass, path: drawn.makeNonZero(), source: source, evenOddFill: drawn)
    }

    static func makeFillPath(
        for shape: LayerTree.Shape,
        fill: LayerTree.FillAttributes,
        preserve: Bool
    ) -> LayerTree.Path? {
        if preserve || isVisible(fill) {
            return shape.path
        }
        return nil
    }

    static func makeStrokePath(
        for shape: LayerTree.Shape,
        stroke: LayerTree.StrokeAttributes,
        class symbolClass: String?,
        ctm: LayerTree.Transform.Matrix,
        strokeMode: StrokeMode,
        source: [Int]
    ) -> SymbolPath {
        var path = shape.path
        if case .divided(let halvings) = strokeMode {
            for _ in 0..<halvings {
                path = path.halvingCurves()
            }
        }
        let outline = expandSolidOutlines(for: path, stroke: stroke, collapsesHoles: strokeMode != .merged)
        return SymbolPath(class: symbolClass, path: outline.applying(matrix: ctm), source: source)
    }

    static func makePath(
        for text: String,
        at point: LayerTree.Point,
        with attributes: LayerTree.TextAttributes
    ) -> LayerTree.Path? {
        #if canImport(CoreGraphics)
        let cgPath = CGProvider().createPath(from: text, at: point, with: attributes)
        return cgPath?.makePath()
        #else
        if let path = TrueTypeText.makePath(for: text, at: point, with: attributes) {
            return path
        }
        TrueTypeText.warnMissingFonts(for: attributes)
        return nil
        #endif
    }

    static func makePath(for run: LayerTree.GlyphRun) -> LayerTree.Path? {
        #if canImport(CoreText)
        CGProvider.createGlyphPath(from: run)?.makePath()
        #else
        if let path = TrueTypeText.makePath(for: run) {
            return path
        }
        TrueTypeText.warnMissingFonts(for: run.attributes)
        return nil
        #endif
    }

    static func makeAutoBounds(for paths: [SymbolPath]) -> LayerTree.Rect {
        var min = LayerTree.Point.maximum
        var max = LayerTree.Point.minimum
        for p in paths {
            let bounds = p.path.bounds
            min = min.minimum(combining: .init(bounds.minX, bounds.minY))
            max = max.maximum(combining: .init(bounds.maxX, bounds.maxY))
        }

        return LayerTree.Rect(
            x: min.x,
            y: min.y,
            width: max.x - min.x,
            height: max.y - min.y
        )
    }

    static func makeTransformation(
        from source: LayerTree.Rect,
        to destination: LayerTree.Rect
    ) -> LayerTree.Transform.Matrix {
        let scale = min(destination.width / source.width, destination.height / source.height)
        let scaleMidX = source.midX * scale
        let scaleMidY = source.midY * scale
        let tx = destination.midX - scaleMidX
        let ty = destination.midY - scaleMidY
        let t = LayerTree.Transform
            .translate(tx: tx, ty: ty)
        return LayerTree.Transform
            .scale(sx: scale, sy: scale)
            .toMatrix()
            .concatenated(t.toMatrix())
    }

    /// Scales `source` so its height matches `destination` and centres it within `destination`.
    static func makeAlignment(
        from source: LayerTree.Rect,
        to destination: LayerTree.Rect
    ) -> LayerTree.Transform.Matrix {
        let scale = makeFiniteScale(destination.height / source.height)
        return LayerTree.Transform
            .scale(sx: scale, sy: scale)
            .toMatrix()
            .concatenated(
                LayerTree.Transform
                    .translate(tx: destination.midX - source.midX * scale, ty: destination.midY - source.midY * scale)
                    .toMatrix()
            )
    }

    static func convertPaths(
        _ paths: [LayerTree.Path],
        from source: LayerTree.Rect,
        to destination: LayerTree.Rect
    ) -> [DOM.Path] {
        let matrix = makeTransformation(from: source, to: destination)
        return paths.map { $0.applying(matrix: matrix) }
            .map(makeDOMPath)
    }

    static func makeDOMPath(for path: LayerTree.Path) -> DOM.Path {
        let dom = DOM.Path(x: 0, y: 0)
        dom.segments = path.segments.map {
            switch $0 {
            case let .move(to: p):
                return .move(x: p.x, y: p.y, space: .absolute)
            case let .line(to: p):
                return .line(x: p.x, y: p.y, space: .absolute)
            case let .quadCurve(to: p, control: cp):
                return .quadratic(x1: cp.x, y1: cp.y, x: p.x, y: p.y, space: .absolute)
            case let .curve(to: p, control1: cp1, control2: cp2):
                return .cubic(x1: cp1.x, y1: cp1.y, x2: cp2.x, y2: cp2.y, x: p.x, y: p.y, space: .absolute)
            case .close:
                return .close
            }
        }
        return dom
    }

    static func printInsets(_ insets: CommandLine.Insets, variant: Variant) {
        let formatter = NumberFormatter()
        formatter.locale = .init(identifier: "en_US")
        formatter.maximumFractionDigits = 4
        func format(_ value: Double?) -> String {
            value.map { formatter.string(from: $0 as NSNumber)! } ?? "auto"
        }
        let top = format(insets.top)
        let left = format(insets.left)
        let bottom = format(insets.bottom)
        let right = format(insets.right)

        switch variant {
        case .regular:
            LogSink.info("Alignment: --insets \(top),\(left),\(bottom),\(right)")
        case .ultralight:
            LogSink.info("Alignment: --ultralight-insets \(top),\(left),\(bottom),\(right)")
        case .black:
            LogSink.info("Alignment: --black-insets \(top),\(left),\(bottom),\(right)")
        }
    }

    struct Error: LocalizedError {
        var errorDescription: String?

        init(_ message: String) {
            self.errorDescription = message
        }
    }
}

struct SFSymbolTemplate {

    let svg: DOM.SVG

    var typeReference: DOM.Path
    var ultralight: Variant
    var regular: Variant
    var black: Variant

    init(svg: DOM.SVG) throws {
        self.svg = svg
        self.typeReference = try svg.group(id: "Guides").path(id: "H-reference")
        self.ultralight = try Variant(svg: svg, kind: "Ultralight")
        self.regular = try Variant(svg: svg, kind: "Regular")
        self.black = try Variant(svg: svg, kind: "Black")
    }

    /// Normalizes path segments across all three weight variants so they are interpolatable.
    /// Handles two cases:
    /// 1. Different segment counts: inserts degenerate cubics to align paths
    /// 2. Same count but different types: promotes lines to degenerate cubics
    mutating func normalizeVariants() {
        let pathCount = min(
            ultralight.contents.paths.count,
            regular.contents.paths.count,
            black.contents.paths.count
        )
        for i in 0..<pathCount {
            Self.normalizeSegments(
                &ultralight.contents.paths[i].segments,
                &regular.contents.paths[i].segments,
                &black.contents.paths[i].segments
            )
        }
    }

    /// Verifies that all three weight variants share an identical path structure.
    ///
    /// SF Symbols stores only the ultralight, regular and black anchors and derives every
    /// other weight and scale by interpolating between them point by point. That mapping
    /// requires the three variants to agree on the number of paths and, per path, on the
    /// sequence of segment types. When they don't, the symbol compiles into an asset
    /// catalog without complaint and CoreUI raises an exception the first time it is drawn.
    ///
    /// `normalizeVariants()` repairs the cases it can; this reports what is left.
    func validateVariants() throws {
        let ultralightPaths = ultralight.contents.paths
        let regularPaths = regular.contents.paths
        let blackPaths = black.contents.paths

        guard ultralightPaths.count == regularPaths.count,
            regularPaths.count == blackPaths.count
        else {
            throw Self.makeVariantError(
                "path count is \(ultralightPaths.count)/\(regularPaths.count)/\(blackPaths.count) (ultralight/regular/black)"
            )
        }

        for index in regularPaths.indices {
            let ultralightTypes = ultralightPaths[index].segments.map(\.commandType)
            let regularTypes = regularPaths[index].segments.map(\.commandType)
            let blackTypes = blackPaths[index].segments.map(\.commandType)

            guard ultralightTypes.count == regularTypes.count,
                regularTypes.count == blackTypes.count
            else {
                throw Self.makeVariantError(
                    "path \(index) has \(ultralightTypes.count)/\(regularTypes.count)/\(blackTypes.count) segments (ultralight/regular/black)"
                )
            }

            guard ultralightTypes == regularTypes, regularTypes == blackTypes else {
                throw Self.makeVariantError("path \(index) has mismatched segment types")
            }
        }
    }

    static func makeVariantError(_ detail: String) -> SFSymbolRenderer.Error {
        SFSymbolRenderer.Error(
            "Variants are not interpolatable: \(detail). "
                + "All three variants must share an identical path structure — same number of paths, "
                + "and the same sequence of segment types within each path."
        )
    }

    static func normalizeSegments(
        _ a: inout [DOM.Path.Segment],
        _ b: inout [DOM.Path.Segment],
        _ c: inout [DOM.Path.Segment]
    ) {
        // Phase 1: Align segment counts by inserting degenerate segments
        alignSegmentCounts(&a, &b, &c)

        // Phase 2: Promote lines to cubics where types differ
        guard a.count == b.count && b.count == c.count else { return }
        promoteLinesToCubics(&a, &b, &c)
    }

    /// Walks through three segment arrays simultaneously, inserting degenerate cubic
    /// segments where one variant has an extra segment the others don't.
    private static func alignSegmentCounts(
        _ a: inout [DOM.Path.Segment],
        _ b: inout [DOM.Path.Segment],
        _ c: inout [DOM.Path.Segment]
    ) {
        var ia = 0, ib = 0, ic = 0
        var curA = (x: DOM.Coordinate(0), y: DOM.Coordinate(0))
        var curB = (x: DOM.Coordinate(0), y: DOM.Coordinate(0))
        var curC = (x: DOM.Coordinate(0), y: DOM.Coordinate(0))

        while ia < a.count && ib < b.count && ic < c.count {
            let ta = a[ia].commandType
            let tb = b[ib].commandType
            let tc = c[ic].commandType

            if ta == tb && tb == tc {
                curA = a[ia].endPoint ?? curA
                curB = b[ib].endPoint ?? curB
                curC = c[ic].endPoint ?? curC
                ia += 1; ib += 1; ic += 1
                continue
            }

            // Check if one variant has an extra segment. Try skipping each one
            // to see if it restores alignment with the other two.
            if tb == tc, ia + 1 < a.count, a[ia + 1].commandType == tb {
                // a has extra segment at ia; insert degenerate in b and c
                b.insert(degenerateCubic(at: curB), at: ib)
                c.insert(degenerateCubic(at: curC), at: ic)
                curA = a[ia].endPoint ?? curA
                ia += 1; ib += 1; ic += 1
                continue
            }
            if ta == tc, ib + 1 < b.count, b[ib + 1].commandType == ta {
                a.insert(degenerateCubic(at: curA), at: ia)
                c.insert(degenerateCubic(at: curC), at: ic)
                curB = b[ib].endPoint ?? curB
                ia += 1; ib += 1; ic += 1
                continue
            }
            if ta == tb, ic + 1 < c.count, c[ic + 1].commandType == ta {
                a.insert(degenerateCubic(at: curA), at: ia)
                b.insert(degenerateCubic(at: curB), at: ib)
                curC = c[ic].endPoint ?? curC
                ia += 1; ib += 1; ic += 1
                continue
            }

            // No simple alignment found, just advance all
            curA = a[ia].endPoint ?? curA
            curB = b[ib].endPoint ?? curB
            curC = c[ic].endPoint ?? curC
            ia += 1; ib += 1; ic += 1
        }
    }

    /// Promotes line segments to degenerate cubics where variants disagree on type.
    private static func promoteLinesToCubics(
        _ a: inout [DOM.Path.Segment],
        _ b: inout [DOM.Path.Segment],
        _ c: inout [DOM.Path.Segment]
    ) {
        var curA = (x: DOM.Coordinate(0), y: DOM.Coordinate(0))
        var curB = (x: DOM.Coordinate(0), y: DOM.Coordinate(0))
        var curC = (x: DOM.Coordinate(0), y: DOM.Coordinate(0))

        for i in 0..<a.count {
            let sa = a[i], sb = b[i], sc = c[i]

            if sa.commandType != sb.commandType || sb.commandType != sc.commandType {
                let hasCubic = sa.isCubic || sb.isCubic || sc.isCubic
                let allLineOrCubic = (sa.isLine || sa.isCubic) && (sb.isLine || sb.isCubic) && (sc.isLine || sc.isCubic)

                if hasCubic && allLineOrCubic {
                    if sa.isLine { a[i] = sa.promoteToCubic(from: curA) }
                    if sb.isLine { b[i] = sb.promoteToCubic(from: curB) }
                    if sc.isLine { c[i] = sc.promoteToCubic(from: curC) }
                }
            }

            curA = a[i].endPoint ?? curA
            curB = b[i].endPoint ?? curB
            curC = c[i].endPoint ?? curC
        }
    }

    private static func degenerateCubic(at point: (x: DOM.Coordinate, y: DOM.Coordinate)) -> DOM.Path.Segment {
        .cubic(x1: point.x, y1: point.y, x2: point.x, y2: point.y, x: point.x, y: point.y, space: .absolute)
    }

    mutating func setSize(_ size: SFSymbolRenderer.SizeCategory) {
        typeReference.attributes.transform = [.translate(tx: 0, ty: size.yOffset)]
        ultralight.setSize(size)
        regular.setSize(size)
        black.setSize(size)
    }

    struct Variant {
        var left: Guide
        var contents: Contents
        var right: Guide
        private var kind: String

        init(svg: DOM.SVG, kind: String) throws {
            let guides = try svg.group(id: "Guides")
            let symbols = try svg.group(id: "Symbols")
            self.kind = kind
            self.left = try Guide(guides.path(id: "left-margin-\(kind)-S"))
            self.contents = try Contents(symbols.group(id: "\(kind)-S"))
            self.right = try Guide(guides.path(id: "right-margin-\(kind)-S"))
        }

        var bounds: LayerTree.Rect {
            let minX = left.x
            let maxX = right.x
            return .init(x: minX, y: 76, width: maxX - minX, height: 70)
        }

        mutating func setSize(_ size: SFSymbolRenderer.SizeCategory) {
            left.setID("left-margin-\(kind)-\(size.name)")
            left.y += size.yOffset
            contents.setID("\(kind)-\(size.name)")
            contents.setTransform(.translate(tx: 0, ty: size.yOffset))
            right.setID("right-margin-\(kind)-\(size.name)")
            right.y += size.yOffset
        }
    }

    struct Guide {
        private let path: DOM.Path

        init(_ path: DOM.Path) {
            self.path = path
        }

        func setID(_ id: String) {
            path.id = id
        }

        var x: DOM.Float {
            get {
                guard case let .move(x, _, _) = path.segments[0] else {
                    fatalError()
                }
                return x
            }
            set {
                guard case let .move(_, y, space) = path.segments[0] else {
                    fatalError()
                }
                path.segments[0] = .move(x: newValue, y: y, space: space)
            }
        }

        var y: DOM.Float {
            get {
                guard case let .move(_, y, _) = path.segments[0] else {
                    fatalError()
                }
                return y
            }
            set {
                guard case let .move(x, _, space) = path.segments[0] else {
                    fatalError()
                }
                path.segments[0] = .move(x: x, y: newValue, space: space)
            }
        }
    }

    struct Contents {
        private let group: DOM.Group

        init(_ group: DOM.Group) {
            self.group = group
        }

        func setID(_ id: String) {
            group.id = id
        }

        var paths: [DOM.Path] {
            get {
                group.childElements as! [DOM.Path]
            }
            set {
                group.childElements = newValue
            }
        }

        func setTransform(_ transform: DOM.Transform) {
            group.attributes.transform = [transform]
        }
    }
}

extension SFSymbolRenderer.SizeCategory {

    var name: String {
        switch self {
        case .small:
            return "S"
        case .medium:
            return "M"
        case .large:
            return "L"
        }
    }

    var yOffset: DOM.Float {
        switch self {
        case .small:
            return 0
        case .medium:
            return 200
        case .large:
            return 400
        }
    }
}

extension SFSymbolTemplate {

    static func parse(_ text: String) throws -> Self {
        let element = try XML.SAXParser.parse(data: text.data(using: .utf8)!)
        let parser = XMLParser(options: [], filename: "template.svg")
        let svg = try parser.parseSVG(element)
        return try SFSymbolTemplate(svg: svg)
    }

    static func make() throws -> Self {
        let svg = """
            <?xml version="1.0" encoding="UTF-8" standalone="no"?>
            <svg width="800" height="600" version="1.1" xmlns="http://www.w3.org/2000/svg" xmlns:xlink="http://www.w3.org/1999/xlink">
                <g id="Notes" font-family="'LucidaGrande', 'Lucida Grande', sans-serif" font-weight="500" font-size="13px">
                      <rect x="0" y="0" width="800" height="600" fill="white"/>
                    <g font-weight="500" font-size="13px">
                        <text x="18px" y="176px">Small</text>
                        <text x="18px" y="376px">Medium</text>
                        <text x="18px" y="576px">Large</text>
                    </g>
                    <g font-weight="300" font-size="9px">
                        <text x="250px" y="30px">Ultralight</text>
                        <text x="450px" y="30px">Regular</text>
                     <text x="650px" y="30px">Black</text>
                     <text id="template-version" fill="#505050" x="785.0" y="575.0" text-anchor="end">Template v.3.0</text>
                     <a href="https://github.com/swhitty/SwiftDraw">
                        <text fill="#505050" x="785.0" y="590.0" text-anchor="end">https://github.com/swhitty/SwiftDraw</text>
                     </a>
                    </g>
                </g>

                <g id="Guides" stroke="rgb(39,170,225)" stroke-width="0.5px">
                    <path id="Capline-S" d="M18,76 l800,0" />
                    <path id="H-reference"
                        d="M85,145.755 L87.685,145.755 L113.369,79.287 L114.052002,79.287
                           L114.052002,76 L112.148,76 L85,145.755 Z
                           M95.693,121.536 L130.996,121.536 L130.263,119.313 L96.474,119.313 L95.693,121.536 Z
                           M139.14999,145.755 L141.787,145.755 L114.638,76 L113.466,76 L113.466,79.287 L139.14999,145.755 Z" stroke="none" />
                    <path id="Baseline-S" d="M18,146 l800,0" />

                    <path id="left-margin-Ultralight-S" d="M221,56 l0,110" />
                    <path id="right-margin-Ultralight-S" d="M309,56 l0,110" />

                    <path id="left-margin-Regular-S" d="M421,56 l0,110" />
                    <path id="right-margin-Regular-S" d="M509,56 l0,110" />

                    <path id="left-margin-Black-S" d="M621,56 l0,110" />
                    <path id="right-margin-Black-S" d="M709,56 l0,110" />

                    <path id="Capline-M" d="M18,276 l800,0" />
                    <path id="Baseline-M" d="M18,346 l800,0" />

                    <path id="Capline-L" d="M18,476 l800,0" />
                    <path id="Baseline-L" d="M18,546 l800,0" />
                </g>

                <g id="Symbols">
                    <g id="Ultralight-S">
                        <!-- Insert Contents -->
                    </g>
                    <g id="Regular-S">
                        <!-- Insert Contents -->
                    </g>
                    <g id="Black-S">
                        <!-- Insert Contents -->
                    </g>
                </g>
            </svg>
            """
        return try .parse(svg)
    }
}

private extension ContainerElement {

    func group(id: String) throws -> DOM.Group {
        try child(id: id, of: DOM.Group.self)
    }

    func path(id: String) throws -> DOM.Path {
        try child(id: id, of: DOM.Path.self)
    }

    private func child<T>(id: String, of type: T.Type) throws -> T {
        for e in childElements {
            if e.id == id, let match = e as? T {
                return match
            }
        }
        throw ContainerError.missingElement(String(describing: T.self))
    }
}

private extension SFSymbolTemplate.Variant {

    mutating func appendPaths(
        _ paths: [SFSymbolRenderer.SymbolPath],
        from source: LayerTree.Rect,
        isLegacy: Bool = false
    ) {
        let matrix =
            isLegacy
            ? SFSymbolRenderer.makeTransformation(from: source, to: bounds)
            : SFSymbolRenderer.makeAlignment(from: source, to: bounds)
        contents.paths =
            paths
            .map {
                let transformed = $0.path.applying(matrix: matrix)
                let dom = SFSymbolRenderer.makeDOMPath(for: transformed)
                dom.class = $0.class
                return dom
            }

        let midX = bounds.midX
        if isLegacy {
            // preserve behaviour from earlier SwiftDraw versions with --legacy option
            let newWidth = ((source.width * matrix.a) / 2) + 10
            left.x = min(left.x, midX - newWidth)
            right.x = max(right.x, midX + newWidth)
        } else {
            let newWidth = ((source.width * matrix.a) / 2)
            left.x = midX - newWidth
            right.x = midX + newWidth
        }
    }
}

private enum ContainerError: Error {
    case missingElement(String)
}

private extension DOM.Path {
    var x: DOM.Float {
        get {
            guard case let .move(x, _, _) = segments[0] else {
                fatalError()
            }
            return x
        }
        set {
            guard case let .move(_, y, space) = segments[0] else {
                fatalError()
            }
            segments[0] = .move(x: newValue, y: y, space: space)
        }
    }
}

extension DOM.Path.Segment {

    enum CommandType: Equatable {
        case move, line, cubic, close, other
    }

    var commandType: CommandType {
        switch self {
        case .move: return .move
        case .line, .horizontal, .vertical: return .line
        case .cubic, .cubicSmooth: return .cubic
        case .close: return .close
        default: return .other
        }
    }

    var isLine: Bool { commandType == .line }
    var isCubic: Bool { commandType == .cubic }

    var endPoint: (x: DOM.Coordinate, y: DOM.Coordinate)? {
        switch self {
        case .move(let x, let y, _), .line(let x, let y, _):
            return (x, y)
        case .cubic(_, _, _, _, let x, let y, _):
            return (x, y)
        case .horizontal(let x, _):
            return (x, 0)  // y stays same, caller tracks
        case .vertical(let y, _):
            return (0, y)  // x stays same, caller tracks
        default:
            return nil
        }
    }

    /// Promotes a line segment to a degenerate cubic curve.
    /// The control points are placed at the start and end to create a straight line.
    func promoteToCubic(from current: (x: DOM.Coordinate, y: DOM.Coordinate)) -> DOM.Path.Segment {
        guard let end = endPoint else { return self }
        return .cubic(x1: current.x, y1: current.y, x2: end.x, y2: end.y, x: end.x, y: end.y, space: .absolute)
    }
}
