//
//  LayerTree.Path+PathOperations.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 19/12/26.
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

import SwiftDrawBezierPath
import SwiftDrawDOM

// Stroke outlines, boolean operations, hit testing and winding, done by BezierPath.
extension LayerTree.Path {

    /// The outline of the stroke as drawn, which may cross itself: filled non-zero it paints the stroke's area.
    /// Its curves stray up to a hundredth of `width` from the true offsets, so its structure doesn't change
    /// with the width: the weights of an SF Symbol can be interpolated. The lines dropped from it are short next
    /// to `width` for the same reason, as corners that barely turn leave longer ones in a wider stroke.
    func strokeOutline(
        width: LayerTree.Float,
        cap: LayerTree.LineCap,
        join: LayerTree.LineJoin,
        miterLimit: LayerTree.Float
    ) -> LayerTree.Path {
        let outline = path.strokeOutline(
            width: width,
            lineCap: BezierPath.LineCap(cap),
            lineJoin: BezierPath.LineJoin(join),
            miterLimit: miterLimit,
            accuracy: width / 100
        )
        return LayerTree.Path(Self.tidied(outline, minimumLength: width * 1e-6))
    }

    func strokeOutline(_ stroke: LayerTree.StrokeAttributes) -> LayerTree.Path {
        strokeOutline(width: stroke.width, cap: stroke.cap, join: stroke.join, miterLimit: stroke.miterLimit)
    }

    /// The same path with each curve cut into two halves.
    func halvingCurves() -> LayerTree.Path {
        var result = [Segment]()
        var start = LayerTree.Point.zero
        var current = LayerTree.Point.zero
        for segment in Self.segments(of: path) {
            let curve: BezierCurve
            switch segment {
            case let .move(to: p):
                start = p
                current = p
                result.append(segment)
                continue
            case let .line(to: p):
                current = p
                result.append(segment)
                continue
            case let .quadCurve(to: p, control: c):
                curve = BezierCurve(from: current, control: c, to: p)
                current = p
            case let .curve(to: p, control1: c1, control2: c2):
                curve = BezierCurve(from: current, control1: c1, control2: c2, to: p)
                current = p
            case .close:
                current = start
                result.append(segment)
                continue
            }
            let (first, second) = curve.split(at: 0.5)
            result += [first.segment, second.segment]
        }
        return LayerTree.Path(result)
    }

    /// The same filled area, outlined without crossings or overlaps.
    func normalized(rule: LayerTree.FillRule) -> LayerTree.Path {
        LayerTree.Path(Self.removingSlivers(Self.tidied(path.normalized(fillRule: BezierPath.FillRule(rule)))))
    }

    /// The area filled by either path.
    func union(_ other: LayerTree.Path, rule: LayerTree.FillRule = .nonzero) -> LayerTree.Path {
        let union = path.union(other.path, fillRule: BezierPath.FillRule(rule))
        return LayerTree.Path(Self.removingSlivers(Self.tidied(union)))
    }

    /// The area filled by both paths.
    func intersection(_ other: LayerTree.Path, rule: LayerTree.FillRule = .nonzero) -> LayerTree.Path {
        let intersection = path.intersection(other.path, fillRule: BezierPath.FillRule(rule))
        return LayerTree.Path(Self.removingSlivers(Self.tidied(intersection)))
    }

    /// Whether each of `points` lies inside the filled path. Points exactly on the outline may go either way.
    func contains(_ points: [LayerTree.Point], rule: LayerTree.FillRule = .nonzero) -> [Bool] {
        points.map { path.contains($0, fillRule: BezierPath.FillRule(rule)) }
    }

    /// The way the path winds on screen (y down), by the sign of the area its curves enclose: their endpoints
    /// alone can enclose none, as in a circle of two half circles.
    var direction: Direction {
        path.signedArea < 0 ? .anticlockwise : .clockwise
    }
}

extension LayerTree.Path {

    /// This path turned so the nonzero rule fills what `rule` fills, by reversing subpaths where that keeps the
    /// fill, as `BezierPath.reorientation(fillRule:)` does. `reversedSubpaths` are ranges of `segments`. Where
    /// subpaths cross, or one crosses itself, the path is redrawn instead, and `isNormalized` is true.
    func reorientation(
        rule: LayerTree.FillRule
    ) -> (path: LayerTree.Path, reversedSubpaths: [Range<Int>], isNormalized: Bool) {
        guard rule == .evenodd else {
            return (LayerTree.Path(path.copy()), [], false)
        }
        return Self.makeReorientation(path.reorientation(fillRule: .evenOdd), of: path)
    }

    /// The same shape filled with the nonzero rule as this path is with the even-odd rule, made by turning
    /// subpaths round so every segment stays as it was. Where subpaths cross, the outline is redrawn instead, and
    /// may no longer match another weight's command for command.
    func makeNonZero() -> LayerTree.Path {
        let result = reorientation(rule: .evenodd)
        if result.isNormalized {
            LogSink.warning(
                "even-odd path has crossing subpaths: redrawn for the nonzero rule, so it may not interpolate."
            )
        }
        return result.path
    }

    /// Paths drawn alike, such as one shape at each weight of a symbol, turned so the nonzero rule fills what
    /// `rule` fills, with the same subpaths reversed in each wherever that keeps every fill, as
    /// `BezierPath.reorientation(of:fillRule:)` does. Where `isMatched` is false, each was turned on its own.
    static func reorientation(
        of paths: [LayerTree.Path],
        rule: LayerTree.FillRule
    ) -> (paths: [LayerTree.Path], isNormalized: [Bool], isMatched: Bool) {
        guard rule == .evenodd else {
            return (paths.map { LayerTree.Path($0.path.copy()) }, paths.map { _ in false }, true)
        }
        var weights = UniqueArray<BezierPath>(capacity: paths.count)
        for path in paths {
            weights.append(path.path.copy())
        }
        let matched = BezierPath.reorientation(of: weights, fillRule: .evenOdd)
        var results: [LayerTree.Path] = []
        var isNormalized: [Bool] = []
        for i in weights.indices {
            let result = makeReorientation(matched.results[i], of: weights[i])
            results.append(result.path)
            isNormalized.append(result.isNormalized)
        }
        return (results, isNormalized, matched.isMatched)
    }

    /// `result` as a path, with the subpaths it reversed given as ranges of `path`'s segments.
    private static func makeReorientation(
        _ result: borrowing Reorientation,
        of path: borrowing BezierPath
    ) -> (path: LayerTree.Path, reversedSubpaths: [Range<Int>], isNormalized: Bool) {
        guard !result.isNormalized else {
            return (LayerTree.Path(removingSlivers(tidied(result.path))), [], true)
        }
        let ranges = path.subpathIndex.map(\.segments)
        return (
            LayerTree.Path(result.path.elevatingQuadCurves()),
            result.reversedSubpaths.map { ranges[$0] },
            false
        )
    }
}

extension LayerTree.Path {

    /// `path` with its quadratic curves raised to cubics, and without the lines that go nowhere that stroking and
    /// boolean operations leave behind: those shorter than `minimumLength`, or than rounding noise without one.
    static func tidied(_ path: borrowing BezierPath, minimumLength: LayerTree.Float? = nil) -> BezierPath {
        var result = BezierPath(capacity: path.count)
        var start = LayerTree.Point.zero
        var current = LayerTree.Point.zero
        let segments = path.elevatingQuadCurves().segments
        for index in segments.indices {
            let segment = segments[index]
            switch segment {
            case let .move(to: p):
                start = p
                current = p
            case let .line(to: p):
                guard !p.isNear(current, tolerance: minimumLength) else { continue }
                current = p
            case let .quadCurve(to: p, control: _), let .curve(to: p, control1: _, control2: _):
                current = p
            case .close:
                current = start
            }
            result.append(segment)
        }
        return result
    }

    /// The contours that enclose more than rounding noise. Where a vertex lies a few `Float` steps from another
    /// path's edge, boolean operations can leave a contour that runs along the edge and back.
    static func removingSlivers(_ path: borrowing BezierPath) -> BezierPath {
        let segments = Array(copying: path.segments)
        var result = BezierPath(capacity: segments.count)
        var start = 0
        for end in segments.indices where end == segments.count - 1 || segments[end + 1].isMove {
            let contour = segments[start...end]
            if !isSliver(contour) {
                for segment in contour {
                    result.append(segment)
                }
            }
            start = end + 1
        }
        return result
    }

    /// Whether the contour's area is negligible next to its size, its curves sampled at quarters.
    private static func isSliver(_ contour: ArraySlice<Segment>) -> Bool {
        var points = [LayerTree.Point]()
        var current = LayerTree.Point.zero
        for segment in contour {
            switch segment {
            case let .move(to: p), let .line(to: p):
                points.append(p)
                current = p
            case let .quadCurve(to: p, control: c):
                let curve = BezierCurve(from: current, control: c, to: p)
                points += [0.25, 0.5, 0.75].map { curve.point(at: $0) }
                points.append(p)
                current = p
            case let .curve(to: p, control1: c1, control2: c2):
                for t in [0.25, 0.5, 0.75] {
                    let s = 1 - t
                    let a = s * s * s, b = 3 * s * s * t, c = 3 * s * t * t, d = t * t * t
                    points.append(
                        LayerTree.Point(
                            a * current.x + b * c1.x + c * c2.x + d * p.x,
                            a * current.y + b * c1.y + c * c2.y + d * p.y
                        )
                    )
                }
                points.append(p)
                current = p
            case .close:
                ()
            }
        }
        guard let first = points.first else { return true }
        var minX = first.x, maxX = first.x, minY = first.y, maxY = first.y
        var area = 0.0
        for (index, p) in points.enumerated() {
            let next = points[(index + 1) % points.count]
            area += p.x * next.y - next.x * p.y
            minX = min(minX, p.x)
            maxX = max(maxX, p.x)
            minY = min(minY, p.y)
            maxY = max(maxY, p.y)
        }
        let extent = max(maxX - minX, maxY - minY)
        return abs(area / 2) <= 1e-6 * extent * extent
    }
}

private extension LayerTree.Point {

    /// Within a few `Float` steps, where points that should meet can end up after stroking and boolean operations,
    /// leaving lines between them.
    func isNear(_ other: LayerTree.Point, tolerance: LayerTree.Float? = nil) -> Bool {
        let tolerance = tolerance ?? 1e-6 * max(1, abs(x), abs(y))
        return abs(x - other.x) <= tolerance && abs(y - other.y) <= tolerance
    }
}

extension BezierPath.FillRule {
    init(_ rule: LayerTree.FillRule) {
        switch rule {
        case .nonzero: self = .nonZero
        case .evenodd: self = .evenOdd
        }
    }
}

extension BezierPath.LineCap {
    init(_ cap: LayerTree.LineCap) {
        switch cap {
        case .butt: self = .butt
        case .round: self = .round
        case .square: self = .square
        }
    }
}

extension BezierPath.LineJoin {
    init(_ join: LayerTree.LineJoin) {
        switch join {
        case .miter: self = .miter
        case .round: self = .round
        case .bevel: self = .bevel
        }
    }
}
