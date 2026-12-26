//
//  SVGView+CanvasFilters.swift
//  SwiftDraw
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

#if canImport(SwiftUI) && canImport(CoreGraphics)
import CoreGraphics
import SwiftUI

@available(iOS 15.0, macOS 12.0, tvOS 15.0, watchOS 8.0, *)
extension GraphicsContext {

    /// Draws svg in rect with the filters its tree marks for this context applied by it; false when it
    /// marks none or the context is turned so that it would not blur as they do, having drawn nothing.
    ///
    /// `GraphicsContext` filters a layer of its own (`drawLayer`), which CoreGraphics drawing cannot be
    /// nested around: the graphics state of `withCGContext` ends with its closure. So the transform, clip
    /// and opacity of each group around such a filter are given to the context, and the rest of the tree
    /// is drawn with CoreGraphics in runs of whole subtrees.
    ///
    /// - Parameter filters: keeps the results of the filters SwiftDraw draws within the runs.
    func drawCanvasFilters(of svg: SVG, in rect: CGRect, filters: CanvasFilters?) -> Bool {
        guard svg.hasCanvasFilters, svg.size.width > 0, svg.size.height > 0 else { return false }

        var context = self
        if rect != CGRect(origin: .zero, size: svg.size) {
            context.translateBy(x: rect.minX, y: rect.minY)
            context.scaleBy(x: rect.width / svg.size.width, y: rect.height / svg.size.height)
        }
        context.concatenate(svg.transform)
        // the filters were chosen for a canvas the SVG is only scaled and moved on
        let t = context.transform
        switch CanvasAxes(a: Double(t.a), b: Double(t.b), c: Double(t.c), d: Double(t.d)) {
        case .aligned: break
        case .similar where !svg.tree.hasStretchedCanvasFilters: break
        case .similar, .turned: return false
        }
        filters?.cache.prepare(for: svg, size: rect.size)
        let drawing = CanvasDrawing(tree: svg.tree, filters: filters)
        drawing.draw(svg.tree.nodes.indices, in: context)
        drawing.finish()
        return true
    }
}

// One draw of a tree: made for the draw, on its thread.
@available(iOS 15.0, macOS 12.0, tvOS 15.0, watchOS 8.0, *)
private final class CanvasDrawing {
    let tree: RenderTree<CGTypes>
    let filters: CanvasFilters?
    // the runs that deferred filter layers missing from the cache
    private var fills = [CGFilterLayerFill]()

    init(tree: RenderTree<CGTypes>, filters: CanvasFilters?) {
        self.tree = tree
        self.filters = filters
    }

    // Draws the nodes of range, which holds whole subtrees. Groups with a filter for the context, or around
    // one, are drawn by it; the subtrees between them are drawn together with CoreGraphics.
    func draw(_ range: Range<Int>, in context: GraphicsContext) {
        var run = range.lowerBound
        var index = range.lowerBound
        while index < range.upperBound {
            let subtree = tree.subtree(at: index)
            if case .group(let group, _) = tree.nodes[index], group.hasCanvasFilters {
                drawRun(run..<index, in: context)
                draw(group, contents: (index + 1)..<subtree.upperBound, in: context)
                run = subtree.upperBound
            }
            index = subtree.upperBound
        }
        drawRun(run..<range.upperBound, in: context)
    }

    // A group is composited with its opacity, within its clip, after its filter; a mask is never given
    // to the context.
    private func draw(_ group: RenderTree<CGTypes>.Group, contents: Range<Int>, in context: GraphicsContext) {
        // a copy: what the group sets ends with it
        var context = context
        for command in group.transform {
            Self.apply(command, to: &context)
        }
        if let clip = group.clip {
            context.clip(to: Path(clip.path), style: FillStyle(eoFill: clip.rule == .evenOdd))
        }
        if let opacity = group.opacity {
            context.opacity *= Double(opacity)
        }

        guard let filter = group.filter, let canvasFilters = group.canvasFilters else {
            if group.opacity == nil {
                draw(contents, in: context)
            } else {
                context.drawLayer { draw(contents, in: $0) }
            }
            return
        }

        // The contents are drawn into a layer, which the context filters and composites clipped to the
        // region. Filters apply from the last added to the first.
        let region = Path(
            CGRect(
                x: CGFloat(filter.region.x),
                y: CGFloat(filter.region.y),
                width: CGFloat(filter.region.width),
                height: CGFloat(filter.region.height)
            )
        )
        var clip = region
        if canvasFilters.contains(where: \.isBlur) {
            let bounds = CanvasFilter.clipBounds(of: filter.region)
            let (maxX, maxY) = (bounds.x + bounds.width, bounds.y + bounds.height)
            clip.addRect(CGRect(x: CGFloat(bounds.x), y: CGFloat(bounds.y), width: 0, height: 0))
            clip.addRect(CGRect(x: CGFloat(maxX), y: CGFloat(maxY), width: 0, height: 0))
        }
        context.clip(to: clip)
        // a blur that differs between directions blurs a layer stretched in one of them
        let stretch = canvasFilters.lazy.compactMap(\.stretch).first
        if let stretch {
            context.scaleBy(x: CGFloat(stretch.x), y: CGFloat(stretch.y))
        }
        for canvasFilter in canvasFilters.reversed() {
            context.addFilter(canvasFilter.graphicsFilter, options: canvasFilter.isLinear ? .linearColor : [])
        }
        context.drawLayer { layer in
            var layer = layer
            if let stretch {
                layer.scaleBy(x: 1 / CGFloat(stretch.x), y: 1 / CGFloat(stretch.y))
            }
            // the filter's input is clipped to the region as well as its result
            layer.clip(to: region)
            draw(contents, in: layer)
        }
    }

    // A run is drawn with the context's transform as its CTM: see `withTransformedCGContext`.
    private func drawRun(_ range: Range<Int>, in context: GraphicsContext) {
        guard !range.isEmpty else { return }
        let transform = context.transform

        let tree = tree
        let draw: @Sendable (CGContext, CGFilterLayerDraw?) -> Void = { cgContext, layers in
            // the context's default space, which CGPattern matrices are relative to
            let baseCTM = transform.inverted().concatenating(cgContext.ctm)
            CGRenderer(context: cgContext, baseCTM: baseCTM, filters: layers).perform(tree, in: range)
        }

        context.withTransformedCGContext { cgContext, _ in
            guard let filters else {
                draw(cgContext, nil)
                return
            }
            // a fill replays the run in a bitmap with the context's device space and clip, as they are now
            let fill =
                filters.defersMisses
                ? CGFilterLayerFill(context: cgContext, cache: filters.cache) { draw($0, $1) }
                : nil
            let layers = CGFilterLayerDraw(filters.cache, defersMisses: fill != nil)
            draw(cgContext, layers)
            if layers.didDefer, let fill {
                fills.append(fill)
            }
        }
    }

    func finish() {
        guard !fills.isEmpty, let filters else { return }
        filters.onDeferred(fills)
    }

    private static func apply(_ command: RendererCommand<CGTypes>, to context: inout GraphicsContext) {
        switch command {
        case .concatenate(let transform):
            context.concatenate(transform)
        case .translate(let tx, let ty):
            context.concatenate(CGAffineTransform(translationX: tx, y: ty))
        case .rotate(let angle):
            context.concatenate(CGAffineTransform(rotationAngle: angle))
        case .scale(let sx, let sy):
            context.concatenate(CGAffineTransform(scaleX: sx, y: sy))
        default:
            // a group's transform is nothing else
            break
        }
    }
}

@available(iOS 15.0, macOS 12.0, tvOS 15.0, watchOS 8.0, *)
extension CanvasFilter {

    var isLinear: Bool {
        switch self {
        case .blur(_, let isLinear), .colorMatrix(_, let isLinear), .stretchedBlur(_, _, let isLinear):
            return isLinear
        case .offset, .dropShadow, .innerShadow, .rasterize:
            return false
        }
    }

    // A blur's radius is its standard deviation, and like an offset is in the user space of the context.
    var graphicsFilter: GraphicsContext.Filter {
        switch self {
        case .blur(let stdDeviation, _):
            return .blur(radius: CGFloat(stdDeviation))
        case .stretchedBlur:
            return .blur(radius: CGFloat(stretch?.stdDeviation ?? 0))
        case .colorMatrix(let values, _):
            var matrix = ColorMatrix()
            (matrix.r1, matrix.r2, matrix.r3, matrix.r4, matrix.r5) = Self.row(values, 0)
            (matrix.g1, matrix.g2, matrix.g3, matrix.g4, matrix.g5) = Self.row(values, 1)
            (matrix.b1, matrix.b2, matrix.b3, matrix.b4, matrix.b5) = Self.row(values, 2)
            (matrix.a1, matrix.a2, matrix.a3, matrix.a4, matrix.a5) = Self.row(values, 3)
            return .colorMatrix(matrix)
        case .offset(let dx, let dy):
            return .projectionTransform(
                ProjectionTransform(CGAffineTransform(translationX: CGFloat(dx), y: CGFloat(dy)))
            )
        case .rasterize:
            // a blur too small to change a pixel still draws the layer into a bitmap
            return .blur(radius: CanvasFilter.rasterizeRadius)
        case .dropShadow(let color, let stdDeviation, let dx, let dy):
            return .shadow(
                color: Self.makeColor(color),
                radius: CGFloat(stdDeviation),
                x: CGFloat(dx),
                y: CGFloat(dy)
            )
        case .innerShadow(let color, let stdDeviation, let dx, let dy):
            // the shadow of everything but the layer, drawn over the layer and nowhere else
            return .shadow(
                color: Self.makeColor(color),
                radius: CGFloat(stdDeviation),
                x: CGFloat(dx),
                y: CGFloat(dy),
                blendMode: .sourceAtop,
                options: [.shadowAbove, .invertsAlpha]
            )
        }
    }

    private static func makeColor(_ color: LayerTree.Color) -> Color {
        switch color {
        case .none:
            return .clear
        case .rgba(let r, let g, let b, let a, let space):
            let space: Color.RGBColorSpace = space == .p3 ? .displayP3 : .sRGB
            return Color(space, red: Double(r), green: Double(g), blue: Double(b), opacity: Double(a))
        case .gray(let white, let a):
            return Color(.sRGB, white: Double(white), opacity: Double(a))
        }
    }

    private static func row(_ values: [LayerTree.Float], _ row: Int) -> (Float, Float, Float, Float, Float) {
        let start = row * 5
        guard values.count >= start + 5 else { return (0, 0, 0, 0, 0) }
        return (
            Float(values[start]),
            Float(values[start + 1]),
            Float(values[start + 2]),
            Float(values[start + 3]),
            Float(values[start + 4])
        )
    }
}

#endif
