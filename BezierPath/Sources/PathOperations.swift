//
//  PathOperations.swift
//  SwiftDrawBezierPath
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

/// A point of a `PathSegment`.
package struct PathPoint: Hashable, Sendable {
    package var x: Double
    package var y: Double

    package init(_ x: Double, _ y: Double) {
        self.x = x
        self.y = y
    }
}

/// The segments `PathOperations` takes and returns: the same as SwiftDraw's `LayerTree.Path`.
package enum PathSegment: Hashable, Sendable {
    case move(to: PathPoint)
    case line(to: PathPoint)
    case cubic(to: PathPoint, control1: PathPoint, control2: PathPoint)
    case close

    package var isMove: Bool {
        if case .move = self { true } else { false }
    }

    /// The point the segment ends at, or nil for `close`.
    package var point: PathPoint? {
        switch self {
        case let .move(to: p), let .line(to: p), let .cubic(to: p, control1: _, control2: _):
            return p
        case .close:
            return nil
        }
    }
}

/// Stroke outlines, boolean operations, hit testing, winding and arcs, done with `BezierPath` on every compiler and
/// platform SwiftDraw supports.
package enum PathOperations {

    package enum FillRule: Hashable, Sendable {
        case nonZero
        case evenOdd
    }

    package enum LineCap: Hashable, Sendable {
        case butt
        case round
        case square
    }

    package enum LineJoin: Hashable, Sendable {
        case miter
        case round
        case bevel
    }

    package struct StrokeStyle: Hashable, Sendable {
        package var width: Double
        package var cap: LineCap
        package var join: LineJoin
        package var miterLimit: Double

        package init(width: Double, cap: LineCap = .butt, join: LineJoin = .miter, miterLimit: Double = 10) {
            self.width = width
            self.cap = cap
            self.join = join
            self.miterLimit = miterLimit
        }
    }

    /// The outline of a stroke as drawn, before its overlaps are removed: filled non-zero it paints the
    /// stroke's area, but it may cross itself.
    ///
    /// `accuracy` bounds how far its curves stray from the true offsets: a curve is split until its offset is that
    /// close, so a heavier stroke can have more curves unless `accuracy` grows with it.
    package static func strokeOutline(
        of segments: [PathSegment],
        style: StrokeStyle,
        accuracy: Double = 0.01
    ) -> [PathSegment] {
        let outline = makePath(segments).strokeOutline(
            width: style.width,
            lineCap: style.cap.bezier,
            lineJoin: style.join.bezier,
            miterLimit: style.miterLimit,
            accuracy: accuracy
        )
        return makeSegments(outline)
    }

    /// The same filled area, outlined without crossings or overlaps.
    package static func normalized(_ segments: [PathSegment], fillRule: FillRule) -> [PathSegment] {
        removingSlivers(makeSegments(makePath(segments).normalized(fillRule: fillRule.bezier)))
    }

    /// The area filled by either path.
    package static func union(
        _ segments: [PathSegment],
        _ other: [PathSegment],
        fillRule: FillRule = .nonZero
    ) -> [PathSegment] {
        removingSlivers(makeSegments(makePath(segments).union(makePath(other), fillRule: fillRule.bezier)))
    }

    /// The area filled by both paths.
    package static func intersection(
        _ segments: [PathSegment],
        _ other: [PathSegment],
        fillRule: FillRule = .nonZero
    ) -> [PathSegment] {
        removingSlivers(makeSegments(makePath(segments).intersection(makePath(other), fillRule: fillRule.bezier)))
    }

    /// Whether each of `points` lies inside the filled path. Points exactly on the outline may go either way.
    package static func contains(
        _ points: [PathPoint],
        in segments: [PathSegment],
        fillRule: FillRule = .nonZero
    ) -> [Bool] {
        let path = makePath(segments)
        return points.map { path.contains(Point($0), fillRule: fillRule.bezier) }
    }

    /// The area the path encloses, each subpath closed with a line: positive where it winds clockwise with y
    /// down (counter-clockwise with y up), negative the other way, and the sum over all its subpaths.
    package static func signedArea(of segments: [PathSegment]) -> Double {
        var area = 0.0
        var start = Point.zero
        var current = Point.zero
        for segment in segments {
            switch segment {
            case let .move(to: p):
                area += BezierCurve(from: current, to: start).signedAreaContribution
                start = Point(p)
                current = start
            case let .line(to: p):
                area += BezierCurve(from: current, to: Point(p)).signedAreaContribution
                current = Point(p)
            case let .cubic(to: p, control1: c1, control2: c2):
                let curve = BezierCurve(from: current, control1: Point(c1), control2: Point(c2), to: Point(p))
                area += curve.signedAreaContribution
                current = Point(p)
            case .close:
                area += BezierCurve(from: current, to: start).signedAreaContribution
                current = start
            }
        }
        return area + BezierCurve(from: current, to: start).signedAreaContribution
    }

    /// The segments SVG's elliptical arc draws from `from` to `to`, without a move to `from`: one cubic for each
    /// quarter turn (within 1%), the last ending exactly on `to`. A zero or non-finite radius draws a line, and an
    /// arc to its own start draws nothing. `rotation` is in radians.
    package static func arc(
        from: PathPoint,
        to: PathPoint,
        radii: PathPoint,
        rotation: Double,
        largeArc: Bool,
        sweep: Bool
    ) -> [PathSegment] {
        var path = BezierPath(capacity: 8)
        path.move(to: Point(from))
        path.arc(to: Point(to), radii: Point(radii), rotation: rotation, largeArc: largeArc, sweep: sweep)
        return Array(makeSegments(path, keepingEveryLine: true).dropFirst())
    }

    /// A path turned so the nonzero rule fills what another rule fills, and how.
    package struct Reorientation: Hashable, Sendable {
        /// The path: the input with `reversedSubpaths` turned round, every other segment as it was, or the redrawn
        /// outline where `isNormalized`.
        package var segments: [PathSegment]
        /// Where the subpaths turned round lie in the input's segments; empty where `isNormalized`.
        package var reversedSubpaths: [Range<Int>]
        /// Whether subpaths cross, or one crosses itself, so the path had to be redrawn: its segments no longer
        /// match the input's.
        package var isNormalized: Bool
    }

    /// The path turned so the nonzero rule fills what `fillRule` fills, by reversing subpaths wherever that keeps
    /// the fill. A subpath starts at each move, and at a segment that draws after a close without a move. Where
    /// subpaths cross, or one crosses itself, the path is redrawn instead.
    package static func reorientation(
        of segments: [PathSegment],
        fillRule: FillRule = .evenOdd
    ) -> Reorientation {
        guard fillRule == .evenOdd else {
            return Reorientation(segments: segments, reversedSubpaths: [], isNormalized: false)
        }
        let path = makePath(segments)
        return makeReorientation(path.reorientation(fillRule: .evenOdd), of: path)
    }

    /// Paths drawn alike, such as the weights of one symbol, each turned so the nonzero rule fills what `fillRule`
    /// fills, with the same subpaths turned round in every one wherever that keeps every fill, so a hole that
    /// closes up at one weight is turned as it is at the others. `isMatched` is then true, and the results still
    /// match segment for segment as the paths did. Otherwise each path is turned on its own, as
    /// `reorientation(of:fillRule:)` turns it.
    package static func reorientation(
        ofWeights weights: [[PathSegment]],
        fillRule: FillRule = .evenOdd
    ) -> (results: [Reorientation], isMatched: Bool) {
        guard fillRule == .evenOdd else {
            return (weights.map { Reorientation(segments: $0, reversedSubpaths: [], isNormalized: false) }, true)
        }
        var paths = UniqueArray<BezierPath>(capacity: weights.count)
        for segments in weights {
            paths.append(makePath(segments))
        }
        let matched = BezierPath.reorientation(of: paths, fillRule: .evenOdd)
        var results: [Reorientation] = []
        results.reserveCapacity(weights.count)
        for i in paths.indices {
            results.append(makeReorientation(matched.results[i], of: paths[i]))
        }
        return (results, matched.isMatched)
    }

    /// `result` as segments, with the subpaths it reversed given as ranges of `path`'s segments.
    private static func makeReorientation(
        _ result: borrowing SwiftDrawBezierPath.Reorientation,
        of path: borrowing BezierPath
    ) -> Reorientation {
        guard !result.isNormalized else {
            return Reorientation(
                segments: removingSlivers(makeSegments(result.path)),
                reversedSubpaths: [],
                isNormalized: true
            )
        }
        let ranges = path.subpathIndex.map(\.segments)
        return Reorientation(
            segments: makeSegments(result.path, keepingEveryLine: true),
            reversedSubpaths: result.reversedSubpaths.map { ranges[$0] },
            isNormalized: false
        )
    }

    /// Where each subpath lies in `segments`, split as `BezierPath.subpathIndex` splits them, with the point each
    /// starts at.
    package static func subpathRanges(_ segments: [PathSegment]) -> [(range: Range<Int>, start: PathPoint)] {
        var result: [(range: Range<Int>, start: PathPoint)] = []
        var first: Int?
        var start = PathPoint(0, 0)
        var subpathStart = PathPoint(0, 0)
        for (index, segment) in segments.enumerated() {
            switch segment {
            case let .move(to: p):
                if let first { result.append((first..<index, subpathStart)) }
                first = index
                start = p
                subpathStart = p
            case .line, .cubic:
                if first == nil {
                    first = index
                    subpathStart = start
                }
            case .close:
                if first == nil {
                    first = index
                    subpathStart = start
                }
                result.append((first!..<(index + 1), subpathStart))
                first = nil
            }
        }
        if let first { result.append((first..<segments.count, subpathStart)) }
        return result
    }

    /// The contours that enclose more than `Float` noise. Where a vertex lies a few `Float` steps from
    /// another path's edge, boolean operations can leave a contour that runs along the edge and back.
    static func removingSlivers(_ segments: [PathSegment]) -> [PathSegment] {
        var result = [PathSegment]()
        result.reserveCapacity(segments.count)
        var start = 0
        for end in segments.indices where end == segments.count - 1 || isMove(segments[end + 1]) {
            let contour = segments[start...end]
            if !isSliver(contour) {
                result += contour
            }
            start = end + 1
        }
        return result
    }

    private static func isMove(_ segment: PathSegment) -> Bool {
        if case .move = segment { return true }
        return false
    }

    /// Whether the contour's area is negligible next to its size, its curves sampled at quarters.
    private static func isSliver(_ contour: ArraySlice<PathSegment>) -> Bool {
        var points = [PathPoint]()
        var current = PathPoint(0, 0)
        for segment in contour {
            switch segment {
            case let .move(to: p), let .line(to: p):
                points.append(p)
                current = p
            case let .cubic(to: p, control1: c1, control2: c2):
                for t in [0.25, 0.5, 0.75] {
                    let s = 1 - t
                    let a = s * s * s, b = 3 * s * s * t, c = 3 * s * t * t, d = t * t * t
                    points.append(
                        PathPoint(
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

    static func makePath(_ segments: [PathSegment]) -> BezierPath {
        var path = BezierPath(capacity: segments.count)
        for segment in segments {
            switch segment {
            case let .move(to: p):
                path.move(to: Point(p))
            case let .line(to: p):
                path.line(to: Point(p))
            case let .cubic(to: p, control1: c1, control2: c2):
                path.curve(to: Point(p), control1: Point(c1), control2: Point(c2))
            case .close:
                path.close()
            }
        }
        return path
    }

    /// The segments of `path`, its quadratic curves raised to cubics, without the lines that go nowhere that
    /// stroking and boolean operations leave behind unless `keepingEveryLine`.
    static func makeSegments(_ path: borrowing BezierPath, keepingEveryLine: Bool = false) -> [PathSegment] {
        var result = [PathSegment]()
        result.reserveCapacity(path.count)
        var start = Point.zero
        var current = Point.zero
        let segments = path.segments
        for index in segments.indices {
            switch segments[index] {
            case let .move(to: p):
                result.append(.move(to: PathPoint(p)))
                start = p
                current = p
            case let .line(to: p):
                guard keepingEveryLine || !p.isNear(current) else { continue }
                result.append(.line(to: PathPoint(p)))
                current = p
            case let .quadCurve(to: p, control: c):
                result.append(
                    .cubic(
                        to: PathPoint(p),
                        control1: PathPoint(current + (c - current) * (2 / 3)),
                        control2: PathPoint(p + (c - p) * (2 / 3))
                    )
                )
                current = p
            case let .curve(to: p, control1: c1, control2: c2):
                result.append(.cubic(to: PathPoint(p), control1: PathPoint(c1), control2: PathPoint(c2)))
                current = p
            case .close:
                result.append(.close)
                current = start
            }
        }
        return result
    }
}

private extension Point {
    init(_ point: PathPoint) {
        self.init(x: point.x, y: point.y)
    }

    /// Within a few `Float` steps: SwiftDraw's paths are `Float`, so points that should meet can be this far
    /// apart, and operations on them leave lines between them.
    func isNear(_ other: Point) -> Bool {
        let tolerance = 1e-6 * max(1, abs(x), abs(y))
        return abs(x - other.x) <= tolerance && abs(y - other.y) <= tolerance
    }
}

private extension PathPoint {
    init(_ point: Point) {
        self.init(point.x, point.y)
    }
}

private extension PathOperations.FillRule {
    var bezier: BezierPath.FillRule {
        switch self {
        case .nonZero: .nonZero
        case .evenOdd: .evenOdd
        }
    }
}

private extension PathOperations.LineCap {
    var bezier: BezierPath.LineCap {
        switch self {
        case .butt: .butt
        case .round: .round
        case .square: .square
        }
    }
}

private extension PathOperations.LineJoin {
    var bezier: BezierPath.LineJoin {
        switch self {
        case .miter: .miter
        case .round: .round
        case .bevel: .bevel
        }
    }
}
