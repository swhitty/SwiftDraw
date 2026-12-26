//
//  CanvasFilter.swift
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

import SwiftDrawDOM

/// A filter that SwiftUI's `GraphicsContext` applies itself, in the user space of its filter layer.
enum CanvasFilter: Hashable, Sendable {
    // the same standard deviation in both directions
    case blur(stdDeviation: LayerTree.Float, isLinear: Bool)
    // A standard deviation for each direction, which a GraphicsContext has no blur for: it blurs a layer
    // stretched by `stretch`, in which the contents are drawn shrunk by as much.
    case stretchedBlur(stdDeviationX: LayerTree.Float, stdDeviationY: LayerTree.Float, isLinear: Bool)
    // 4x5 row-major, applied to non-premultiplied values
    case colorMatrix([LayerTree.Float], isLinear: Bool)
    case offset(dx: LayerTree.Float, dy: LayerTree.Float)
    // the alpha blurred, coloured and offset, drawn below what it is the shadow of
    case dropShadow(color: LayerTree.Color, stdDeviation: LayerTree.Float, dx: LayerTree.Float, dy: LayerTree.Float)
    // what the alpha, offset and blurred, leaves uncovered within it, coloured and drawn above
    case innerShadow(color: LayerTree.Color, stdDeviation: LayerTree.Float, dx: LayerTree.Float, dy: LayerTree.Float)
    // The layer drawn into a bitmap. A GraphicsContext applies a colour matrix to the colours a layer was
    // drawn with, the stops of a gradient among them, until the layer is a bitmap: interpolating between
    // stops the matrix has changed is not the matrix of each pixel.
    case rasterize
}

/// Which filters a SwiftUI `GraphicsContext` draws in place of SwiftDraw's own.
enum CanvasFilterMode: Hashable, Sendable {
    /// none: `SVG.Options.softwareFilters`
    case software
    /// those it draws as SwiftDraw does
    case exact
    /// every filter it has an equivalent of, where the two may differ: `SVG.Options.preferSwiftUIFilters`
    case preferred

    init(_ options: SVG.Options) {
        if options.contains(.softwareFilters) {
            self = .software
        } else if options.contains(.preferSwiftUIFilters) {
            self = .preferred
        } else {
            self = .exact
        }
    }
}

/// How the axes of a filter lie on those of the canvas, which a `GraphicsContext` blurs along.
enum CanvasAxes: Hashable, Sendable {
    /// scaled and moved: every filter is drawn as it is in the filter's own space
    case aligned
    /// rotated or mirrored too, and scaled by the same in every direction: a blur that is the same in
    /// every direction still is
    case similar
    /// skewed, or rotated and scaled by more in one direction: no blur is the shape it is in user space
    case turned

    init(a: Double, b: Double, c: Double, d: Double) {
        let size = Swift.max(abs(a), abs(b), abs(c), abs(d))
        let tolerance = 1e-6 * size
        if abs(b) <= tolerance, abs(c) <= tolerance {
            self = .aligned
        } else if abs(a * c + b * d) <= tolerance * size, abs(a * a + b * b - c * c - d * d) <= tolerance * size {
            self = .similar
        } else {
            self = .turned
        }
    }
}

extension [CanvasFilter] {
    /// Whether a `GraphicsContext` draws the filters as SwiftDraw does (or nearly, when its filters are
    /// preferred) in a space that lies on the canvas so.
    func canDraw(along axes: CanvasAxes, mode: CanvasFilterMode) -> Bool {
        switch axes {
        case .aligned:
            return true
        case .similar:
            return !contains { $0.stretch != nil }
        case .turned:
            return mode == .preferred && !contains { $0.stretch != nil } || !contains(where: \.blurs)
        }
    }
}

extension CanvasFilter {
    // whether the filter blurs, in the directions of the canvas
    var blurs: Bool {
        switch self {
        case .blur, .stretchedBlur:
            return true
        case .dropShadow(_, let stdDeviation, _, _), .innerShadow(_, let stdDeviation, _, _):
            return stdDeviation > 0
        case .colorMatrix, .offset, .rasterize:
            return false
        }
    }

    // the radius of the blur that draws a layer into a bitmap without changing a pixel of it
    static let rasterizeRadius = 0.000001

    /// How a layer is stretched for a blur that differs between directions, and the standard deviation
    /// of the blur within it: a `GraphicsContext` blurs in the space of its layer.
    ///
    /// The smaller deviation is the blur and the other direction is stretched to its own, by 32 times at
    /// most: a direction that is not blurred at all is blurred by a thirty-second of the other.
    var stretch: (x: LayerTree.Float, y: LayerTree.Float, stdDeviation: LayerTree.Float)? {
        guard case .stretchedBlur(let deviationX, let deviationY, _) = self else { return nil }
        let larger = Swift.max(deviationX, deviationY)
        let stdDeviation = Swift.max(Swift.min(deviationX, deviationY), larger / 32)
        guard stdDeviation > 0, stdDeviation.isFinite else { return nil }
        return (Swift.max(1, deviationX / stdDeviation), Swift.max(1, deviationY / stdDeviation), stdDeviation)
    }

    /// Whether the filter blurs the layer or a shadow of it.
    ///
    /// On iOS 26 and macOS 26 a `GraphicsContext` leaves a layer sharp where it meets the bounds of the
    /// clip it is drawn within, as if the layer went on beyond them; the systems before and after blur it
    /// as transparent there. The clip to the filter region is such a clip, so for these filters its bounds
    /// are widened by `clipBounds(of:)`.
    var isBlur: Bool {
        switch self {
        case .blur, .stretchedBlur, .dropShadow, .innerShadow:
            return true
        case .colorMatrix, .offset, .rasterize:
            return false
        }
    }

    /// The bounds an empty rect at two opposite corners gives the clip to `region`: nothing more is
    /// clipped in, and the bounds are away from the layer on every side.
    static func clipBounds(of region: LayerTree.Rect) -> LayerTree.Rect {
        LayerTree.Rect(
            x: region.x - region.width,
            y: region.y - region.height,
            width: region.width * 3,
            height: region.height * 3
        )
    }
}

extension LayerTree.FilterLayer {

    /// The filter as filters of a SwiftUI `GraphicsContext`, in the order they apply; nil when it has a
    /// primitive without an equivalent, which only `FilterBitmap` can evaluate.
    ///
    /// A filter maps when it is a chain from SourceGraphic, each step taking the result of the one before
    /// over the whole filter region, of colour matrices and component transfers that are linear, drop
    /// shadows, and one blur equal in both directions or one offset.
    ///
    /// `FilterBitmap` clips the result of every primitive to the filter region and clamps it to 0...1; a
    /// `GraphicsContext` does so once, after the last filter. So only one primitive may move pixels (what a
    /// first moved out of the region, a second would move back in), a colour matrix that follows another
    /// is applied to a bitmap of the first, and a matrix that can take alpha out of 0...1 does not map.
    /// A drop shadow is the exception: the strip of it that the offset moves in from outside the region,
    /// which `FilterBitmap` leaves empty, is drawn.
    var canvasFilters: [CanvasFilter]? {
        canvasFilters(.exact)
    }

    /// The filters a `GraphicsContext` is to draw the filter with; nil when SwiftDraw draws it.
    ///
    /// `.exact` maps what a `GraphicsContext` draws as `FilterBitmap` does. `.preferred` also maps what it
    /// draws a little differently, having no step that clips or clamps between its filters: more than one
    /// primitive that moves pixels, a colour matrix that takes colours out of 0...1, a drop shadow merged
    /// in linearRGB below a translucent source, and a blur that differs between directions.
    func canvasFilters(_ mode: CanvasFilterMode) -> [CanvasFilter]? {
        switch mode {
        case .software: return nil
        case .exact: return makeChainFilters(isExact: true) ?? makeShadowFilters(isExact: true)
        case .preferred: return makeChainFilters(isExact: false) ?? makeShadowFilters(isExact: false)
        }
    }

    private func makeChainFilters(isExact: Bool) -> [CanvasFilter]? {
        guard !primitives.isEmpty else { return nil }
        var filters = [CanvasFilter]()
        // whether the filters so far leave a bitmap of clamped pixels, as a blur does
        var isBitmap = false
        // the blurs, offsets and shadows so far, which move pixels
        var moves = 0
        var isStretched = false
        var index = 0
        while index < primitives.count {
            let input: Input = index == 0 ? .sourceGraphic : .primitive(index - 1)
            if let shadow = makeDropShadow(at: index, input: input, isExact: isExact) {
                // a shadow is cast by what the filters before it moved, which is not clipped to the region first
                guard moves == 0 || !isExact else { return nil }
                filters.append(shadow)
                moves += 1
                index += 5
                continue
            }
            let primitive = primitives[index]
            guard primitive.inputs == [input], primitive.subregion == region else { return nil }
            let isLinear = primitive.colorInterpolation == .linearRGB

            switch primitive.effect {
            case .gaussianBlur(let deviationX, let deviationY):
                guard deviationX >= 0, deviationY >= 0 else { return nil }
                if deviationX == deviationY {
                    if deviationX > 0 {
                        guard moves == 0 || !isExact else { return nil }
                        moves += 1
                        filters.append(.blur(stdDeviation: deviationX, isLinear: isLinear))
                        isBitmap = true
                    }
                } else {
                    guard !isExact else { return nil }
                    moves += 1
                    isStretched = true
                    filters.append(
                        .stretchedBlur(stdDeviationX: deviationX, stdDeviationY: deviationY, isLinear: isLinear)
                    )
                    isBitmap = true
                }
            case .colorMatrix(let values):
                guard values.count == 20, Self.keepsAlpha(values),
                    !isExact || Self.keepsColors(values, isLinear: isLinear)
                else { return nil }
                if !isBitmap {
                    filters.append(.rasterize)
                }
                filters.append(.colorMatrix(values, isLinear: isLinear))
                // its colours are not clamped until they are a bitmap
                isBitmap = false
            case .componentTransfer(let transfer):
                guard let values = Self.makeColorMatrix(transfer), Self.keepsAlpha(values),
                    !isExact || Self.keepsColors(values, isLinear: isLinear)
                else { return nil }
                if !isBitmap {
                    filters.append(.rasterize)
                }
                filters.append(.colorMatrix(values, isLinear: isLinear))
                isBitmap = false
            case .offset(let dx, let dy):
                if dx != 0 || dy != 0 {
                    guard moves == 0 || !isExact else { return nil }
                    moves += 1
                    filters.append(.offset(dx: dx, dy: dy))
                }
            case .flood, .composite, .merge, .blend, .morphology, .turbulence, .convolveMatrix, .image:
                return nil
            }
            index += 1
        }
        // the layer is stretched for one blur: another filter that moves pixels would be stretched too
        guard !isStretched || moves == 1 else { return nil }
        return filters
    }

    // Whether a GraphicsContext gives the colours FilterBitmap does. It clamps them after the last filter
    // only, so those of translucent pixels brightened past 1 stay brighter than the clamped ones
    // FilterBitmap composites: the colours must stay within 0...1, for colours and an alpha that are. And
    // in linearRGB it adds a constant multiplied by the alpha once too often, so there must be none.
    private static func keepsColors(_ matrix: [LayerTree.Float], isLinear: Bool) -> Bool {
        (0..<3).allSatisfy { row in
            if isLinear, matrix[row * 5 + 4] != 0 {
                return false
            }
            let coefficients = matrix[(row * 5)..<(row * 5 + 4)]
            let intercept = matrix[row * 5 + 4]
            let low = coefficients.reduce(intercept) { $0 + Swift.min(0, $1) }
            let high = coefficients.reduce(intercept) { $0 + Swift.max(0, $1) }
            // not a number fails both
            return low >= -1e-6 && high <= 1 + 1e-6
        }
    }

    // Whether the alpha a matrix gives stays within 0...1, and 0 for transparent black. A GraphicsContext
    // multiplies colours by an alpha it has not clamped, so one above 1 brightens them. And a matrix that
    // gives transparent black an alpha fills the whole filter region, where a GraphicsContext filter only
    // reaches the pixels of its layer.
    private static func keepsAlpha(_ matrix: [LayerTree.Float]) -> Bool {
        let row = matrix[15..<20]
        // not a number fails both
        return row.allSatisfy { $0 >= 0 } && row.last == 0 && row.reduce(0, +) <= 1 + 1e-6
    }

    // feDropShadow and drop-shadow(), as LayerTree.FilterResolver.makeDropShadow resolves them: the input
    // blurred, offset, filled with the flood colour and merged below the input.
    private func makeDropShadow(at index: Int, input: Input, isExact: Bool) -> CanvasFilter? {
        guard index + 5 <= primitives.count else { return nil }
        let steps = primitives[index..<(index + 5)]
        guard steps.allSatisfy({ $0.subregion == region }),
            case .gaussianBlur(let deviationX, let deviationY) = primitives[index].effect,
            deviationX == deviationY, deviationX >= 0,
            primitives[index].inputs == [input],
            case .offset(let dx, let dy) = primitives[index + 1].effect,
            primitives[index + 1].inputs == [.primitive(index)],
            case .flood(let color) = primitives[index + 2].effect,
            case .composite(.in) = primitives[index + 3].effect,
            primitives[index + 3].inputs == [.primitive(index + 2), .primitive(index + 1)],
            case .merge = primitives[index + 4].effect,
            primitives[index + 4].inputs == [.primitive(index + 3), input],
            // The shadow is merged below its input in the colour space of the filter, and by a
            // GraphicsContext in sRGB: the same wherever the input is opaque or transparent.
            !isExact || primitives[index + 4].colorInterpolation == .sRGB || sourceIsOpaque
        else { return nil }
        return .dropShadow(color: color, stdDeviation: deviationX, dx: dx, dy: dy)
    }

    // What a primitive draws, of a filter that draws shadows of its source.
    private enum ShadowValue {
        // nothing: a transparent flood
        case empty
        // a flood of one colour
        case flood(LayerTree.Color)
        // the alpha of the source in black, offset and blurred
        case silhouette(dx: LayerTree.Float, dy: LayerTree.Float, stdDeviation: LayerTree.Float)
        // a silhouette given a colour
        case tinted(LayerTree.Color, dx: LayerTree.Float, dy: LayerTree.Float, stdDeviation: LayerTree.Float)
        // the alpha of the source less a silhouette: what an inner shadow is cut from
        case inside(dx: LayerTree.Float, dy: LayerTree.Float, stdDeviation: LayerTree.Float)
        // layers one over another, the lowest first
        case stack([ShadowLayer])
    }

    private enum ShadowLayer: Equatable {
        case source
        case shadow(CanvasFilter)
    }

    /// The filters of a filter that draws shadows of its source below and within it, as design tools write
    /// them: the alpha of the source offset, blurred and given a colour, then merged below the source (a
    /// drop shadow), or cut from the alpha of the source and merged above it (an inner shadow).
    ///
    /// Such filters take the alpha of the source as all or nothing (an alpha multiplied by 127), and merge
    /// in the colour space of the filter. A `GraphicsContext` casts a shadow of the alpha as it is and merges
    /// in sRGB, so they map for an opaque source, with one shadow below it at most: a second would be cast
    /// by the first too. A shadow below an opaque source is the same in either space; one within it is
    /// blended with it, so maps when merged in sRGB, or when preferred. As for `feDropShadow`, no shadow is
    /// clipped to the filter region between its offset and its blur, whichever is first: one blurred by
    /// more than the region leaves around the source differs near the edge of the region.
    private func makeShadowFilters(isExact: Bool) -> [CanvasFilter]? {
        guard sourceIsOpaque, !primitives.isEmpty else { return nil }
        var values = [ShadowValue]()
        // whether layers are merged in linearRGB, where a GraphicsContext merges in sRGB
        var mergesLinear = false

        func value(of input: Input) -> ShadowValue? {
            switch input {
            case .sourceGraphic: return .stack([.source])
            case .sourceAlpha: return .silhouette(dx: 0, dy: 0, stdDeviation: 0)
            case .transparent: return .empty
            case .primitive(let index): return values.indices.contains(index) ? values[index] : nil
            }
        }

        func layers(of input: Input) -> [ShadowLayer]? {
            switch value(of: input) {
            case .empty: return []
            case .stack(let layers): return layers
            case .silhouette(let dx, let dy, let stdDeviation):
                // black as it is
                let black = LayerTree.Color.rgba(r: 0, g: 0, b: 0, a: 1, space: .srgb)
                return [.shadow(.dropShadow(color: black, stdDeviation: stdDeviation, dx: dx, dy: dy))]
            case .tinted(let color, let dx, let dy, let stdDeviation):
                return [.shadow(.dropShadow(color: color, stdDeviation: stdDeviation, dx: dx, dy: dy))]
            case .flood, .inside, nil: return nil
            }
        }

        for primitive in primitives {
            // the union of the subregions of its inputs can be the region less a rounding error
            guard Self.isSame(primitive.subregion, region) else { return nil }
            let isSRGB = primitive.colorInterpolation == .sRGB
            let inputs = primitive.inputs
            let result: ShadowValue

            switch primitive.effect {
            case .flood(let color):
                result = Self.alpha(of: color) > 0 ? .flood(color) : .empty
            case .offset(let x, let y):
                // before its blur or after it
                guard inputs.count == 1 else { return nil }
                switch value(of: inputs[0]) {
                case .silhouette(let dx, let dy, let stdDeviation):
                    result = .silhouette(dx: dx + x, dy: dy + y, stdDeviation: stdDeviation)
                case .tinted(let color, let dx, let dy, let stdDeviation):
                    result = .tinted(color, dx: dx + x, dy: dy + y, stdDeviation: stdDeviation)
                default:
                    return nil
                }
            case .gaussianBlur(let deviationX, let deviationY):
                guard inputs.count == 1, deviationX == deviationY, deviationX >= 0 else { return nil }
                switch value(of: inputs[0]) {
                case .silhouette(let dx, let dy, 0):
                    result = .silhouette(dx: dx, dy: dy, stdDeviation: deviationX)
                case .tinted(let color, let dx, let dy, 0):
                    result = .tinted(color, dx: dx, dy: dy, stdDeviation: deviationX)
                default:
                    return nil
                }
            case .colorMatrix(let matrix):
                guard inputs.count == 1, matrix.count == 20, let input = value(of: inputs[0]) else { return nil }
                switch input {
                case .silhouette(let dx, let dy, let stdDeviation):
                    if Self.isAlphaOnly(matrix), dx == 0, dy == 0, stdDeviation == 0 {
                        // the alpha as all or nothing: as it is for an opaque source
                        result = input
                    } else if let color = Self.makeColor(matrix), isSRGB || Self.isBlack(color) {
                        result = .stack([
                            .shadow(.dropShadow(color: color, stdDeviation: stdDeviation, dx: dx, dy: dy))
                        ])
                    } else {
                        return nil
                    }
                case .inside(let dx, let dy, let stdDeviation):
                    guard let color = Self.makeColor(matrix), isSRGB || Self.isBlack(color) else { return nil }
                    result = .stack([.shadow(.innerShadow(color: color, stdDeviation: stdDeviation, dx: dx, dy: dy))])
                case .stack(let layers):
                    // the alpha of the source itself
                    guard layers == [.source], Self.isAlphaOnly(matrix) else { return nil }
                    result = .silhouette(dx: 0, dy: 0, stdDeviation: 0)
                case .empty, .flood, .tinted:
                    return nil
                }
            case .composite(.in):
                // a colour within a silhouette, or within the source, which is opaque
                guard inputs.count == 2, case .flood(let color) = value(of: inputs[0]) else { return nil }
                switch value(of: inputs[1]) {
                case .silhouette(let dx, let dy, let stdDeviation):
                    result = .tinted(color, dx: dx, dy: dy, stdDeviation: stdDeviation)
                case .stack([.source]):
                    result = .tinted(color, dx: 0, dy: 0, stdDeviation: 0)
                default:
                    return nil
                }
            case .composite(.out):
                // a silhouette less the alpha of the source: what an opaque source covers anyway
                guard inputs.count == 2, let silhouette = value(of: inputs[0]), case .silhouette = silhouette,
                    case .silhouette(0, 0, 0) = value(of: inputs[1])
                else { return nil }
                result = silhouette
            case .composite(.arithmetic(k1: 0, k2: -1, k3: 1, k4: 0)):
                // the alpha of the source less a silhouette of it
                guard inputs.count == 2,
                    case .silhouette(let dx, let dy, let stdDeviation) = value(of: inputs[0]),
                    case .silhouette(0, 0, 0) = value(of: inputs[1])
                else { return nil }
                result = .inside(dx: dx, dy: dy, stdDeviation: stdDeviation)
            case .composite(.over), .blend(.normal):
                guard inputs.count == 2, let top = layers(of: inputs[0]), let bottom = layers(of: inputs[1])
                else { return nil }
                mergesLinear = mergesLinear || !isSRGB
                result = .stack(bottom + top)
            case .merge:
                mergesLinear = mergesLinear || !isSRGB
                var stack = [ShadowLayer]()
                for input in inputs {
                    guard let layers = layers(of: input) else { return nil }
                    stack += layers
                }
                result = .stack(stack)
            default:
                return nil
            }
            values.append(result)
        }

        guard case .stack(let stack) = values.last, let source = stack.firstIndex(of: .source),
            stack.lastIndex(of: .source) == source, source <= 1
        else { return nil }
        var filters = [CanvasFilter]()
        // shadows within the source keep its alpha, for the shadow below it to be cast from
        for layer in stack[(source + 1)...] {
            // a shadow within the source is blended with it, so differs by the space it is merged in;
            // one below it shows only where the source, which is opaque, does not cover it
            guard case .shadow(let filter) = layer, case .innerShadow = filter, !mergesLinear || !isExact
            else { return nil }
            filters.append(filter)
        }
        for layer in stack[..<source] {
            guard case .shadow(let filter) = layer, case .dropShadow = filter else { return nil }
            filters.append(filter)
        }
        return filters.isEmpty ? nil : filters
    }

    private static func isSame(_ lhs: LayerTree.Rect, _ rhs: LayerTree.Rect) -> Bool {
        let tolerance = 1e-4 * Swift.max(1, abs(rhs.width), abs(rhs.height))
        return abs(lhs.x - rhs.x) <= tolerance && abs(lhs.y - rhs.y) <= tolerance
            && abs(lhs.width - rhs.width) <= tolerance && abs(lhs.height - rhs.height) <= tolerance
    }

    private static func alpha(of color: LayerTree.Color) -> LayerTree.Float {
        switch color {
        case .none: return 0
        case .rgba(_, _, _, let a, _), .gray(_, let a): return a
        }
    }

    // black is the same colour in linearRGB as in sRGB
    private static func isBlack(_ color: LayerTree.Color) -> Bool {
        switch color {
        case .none: return false
        case .rgba(let r, let g, let b, _, _): return r == 0 && g == 0 && b == 0
        case .gray(let white, _): return white == 0
        }
    }

    // a matrix that keeps nothing but alpha, multiplied: black where its input is opaque
    private static func isAlphaOnly(_ matrix: [LayerTree.Float]) -> Bool {
        matrix[0..<15].allSatisfy { $0 == 0 } && matrix[15..<18].allSatisfy { $0 == 0 } && matrix[18] >= 1
            && matrix[19] == 0
    }

    // a matrix that gives one colour to everything, and keeps or lowers alpha
    private static func makeColor(_ matrix: [LayerTree.Float]) -> LayerTree.Color? {
        let coefficients = [matrix[0..<4], matrix[5..<9], matrix[10..<14], matrix[15..<18]].joined()
        guard coefficients.allSatisfy({ $0 == 0 }), matrix[19] == 0, matrix[18] > 0, matrix[18] <= 1,
            [matrix[4], matrix[9], matrix[14]].allSatisfy({ $0 >= 0 && $0 <= 1 })
        else { return nil }
        return .rgba(r: matrix[4], g: matrix[9], b: matrix[14], a: matrix[18], space: .srgb)
    }

    // a component transfer whose functions are all straight lines, as the colour matrix that draws the same
    private static func makeColorMatrix(_ transfer: DOM.Filter.ComponentTransfer) -> [LayerTree.Float]? {
        var matrix = [LayerTree.Float](repeating: 0, count: 20)
        for (row, function) in [transfer.r, transfer.g, transfer.b, transfer.a].enumerated() {
            let slope: LayerTree.Float
            let intercept: LayerTree.Float
            switch function {
            case .identity:
                (slope, intercept) = (1, 0)
            case .linear(let functionSlope, let functionIntercept):
                (slope, intercept) = (LayerTree.Float(functionSlope), LayerTree.Float(functionIntercept))
            case .table(let values):
                switch values.count {
                case 0:
                    (slope, intercept) = (1, 0)
                case 2:
                    (slope, intercept) = (LayerTree.Float(values[1] - values[0]), LayerTree.Float(values[0]))
                default:
                    return nil
                }
            case .discrete(let values):
                guard values.isEmpty else { return nil }
                (slope, intercept) = (1, 0)
            case .gamma:
                return nil
            }
            matrix[row * 5 + row] = slope
            matrix[row * 5 + 4] = intercept
        }
        return matrix
    }
}

extension RendererCommand {

    // whether the command can change a pixel, where the others set the state it is drawn with
    var isDrawing: Bool {
        switch self {
        case .stroke, .fill, .draw, .drawLinearGradient, .drawRadialGradient, .pushFilterLayer, .filterImage:
            return true
        default:
            return false
        }
    }
}
