//
//  BezierPath+Curves.swift
//  swift-bezier-path
//
//  Created by Simon Whitty on 19/12/26.
//  Copyright 2026 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/swift-bezier-path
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

/// A position on a path: a segment, by its index in `segments`, and a
/// parameter along that segment's curve.
package struct PathLocation: Hashable, Comparable, Sendable, BitwiseCopyable {
    package var segmentIndex: Int
    package var t: Double

    package init(segmentIndex: Int, t: Double) {
        self.segmentIndex = segmentIndex
        self.t = t
    }

    package static func < (lhs: PathLocation, rhs: PathLocation) -> Bool {
        lhs.segmentIndex != rhs.segmentIndex ? lhs.segmentIndex < rhs.segmentIndex : lhs.t < rhs.t
    }
}

/// The point on a path closest to a query point.
package struct PathProjection: Hashable, Sendable, BitwiseCopyable {
    package var point: Point
    package var location: PathLocation
    package var distance: Double
}

// MARK: - Walking curves

extension SegmentContainer where Self: ~Copyable {

    /// Calls `body` with each drawing segment's index and curve, in order.
    /// See `CurveWalker`, which hot loops use directly.
    @inline(__always)
    func forEachCurve(closingOpenSubpaths: Bool = false, _ body: (Int, BezierCurve) -> Void) {
        let segments = self.segments
        var walker = CurveWalker(closingOpenSubpaths: closingOpenSubpaths)
        while let (index, curve) = walker.next(segments) {
            body(index, curve)
        }
    }

    /// Every drawing segment as a curve.
    package var curves: UniqueArray<BezierCurve> {
        var curves = UniqueArray<BezierCurve>(capacity: segments.count)
        forEachCurve { _, curve in curves.append(curve) }
        return curves
    }

    /// Where the segment at `index` starts drawing from.
    func startPoint(ofSegment index: Int) -> Point {
        let segments = self.segments
        guard index > 0 else { return .zero }
        switch segments[index - 1] {
        case let .move(to: p), let .line(to: p), let .quadCurve(to: p, _), let .curve(to: p, _, _):
            return p
        case .close:
            return subpathStart(before: index - 1)
        }
    }

    /// The start of the subpath that the segment at `index` belongs to.
    func subpathStart(before index: Int) -> Point {
        let segments = self.segments
        var i = index
        while i >= 0 {
            if case let .move(to: p) = segments[i] { return p }
            i -= 1
        }
        return .zero
    }
}

extension BezierPath {

    /// Index given to the closing line implied for an open subpath.
    static let impliedCloseIndex = -1
}

/// Steps through a path's drawing segments as curves, tracking the current
/// point and subpath start. A plain struct rather than a closure, so loops
/// over it compile to straight code.
///
/// `Z` draws a line back to its subpath's start, skipped when it has zero
/// length. With `closingOpenSubpaths`, as filling does, every subpath that
/// ends away from its start also gets that line, with index
/// `BezierPath.impliedCloseIndex`.
struct CurveWalker {
    private var index = 0
    private var current = Point.zero
    private var start = Point.zero
    private var isOpen = false
    private let closingOpenSubpaths: Bool

    init(closingOpenSubpaths: Bool = false) {
        self.closingOpenSubpaths = closingOpenSubpaths
    }

    @inline(__always)
    mutating func next(_ segments: Span<BezierPath.Segment>) -> (Int, BezierCurve)? {
        while index < segments.count {
            let i = index
            switch segments[i] {
            case let .move(to: p):
                if closingOpenSubpaths && isOpen && current != start {
                    // Emit the implied close first; the move is handled next time.
                    isOpen = false
                    return (BezierPath.impliedCloseIndex, BezierCurve(from: current, to: start))
                }
                current = p
                start = p
                isOpen = false
                index += 1
            case let .line(to: p):
                let curve = BezierCurve(from: current, to: p)
                current = p
                isOpen = true
                index += 1
                return (i, curve)
            case let .quadCurve(to: p, control: c):
                let curve = BezierCurve(from: current, control: c, to: p)
                current = p
                isOpen = true
                index += 1
                return (i, curve)
            case let .curve(to: p, control1: c1, control2: c2):
                let curve = BezierCurve(from: current, control1: c1, control2: c2, to: p)
                current = p
                isOpen = true
                index += 1
                return (i, curve)
            case .close:
                let from = current
                current = start
                isOpen = false
                index += 1
                if from != start {
                    return (i, BezierCurve(from: from, to: start))
                }
            }
        }
        if closingOpenSubpaths && isOpen && current != start {
            isOpen = false
            return (BezierPath.impliedCloseIndex, BezierCurve(from: current, to: start))
        }
        return nil
    }
}

// MARK: - Locations

package extension SegmentContainer where Self: ~Copyable {

    /// The curve the segment at `index` draws, or `nil` for a move.
    /// A close draws a line back to its subpath's start, possibly of zero length.
    func curve(at index: Int) -> BezierCurve? {
        let segments = self.segments
        guard index >= 0 && index < segments.count else { return nil }
        let start = startPoint(ofSegment: index)
        switch segments[index] {
        case .move:
            return nil
        case let .line(to: p):
            return BezierCurve(from: start, to: p)
        case let .quadCurve(to: p, control: c):
            return BezierCurve(from: start, control: c, to: p)
        case let .curve(to: p, control1: c1, control2: c2):
            return BezierCurve(from: start, control1: c1, control2: c2, to: p)
        case .close:
            return BezierCurve(from: start, to: subpathStart(before: index))
        }
    }

    /// The point at `location`, which must name a drawing segment.
    func point(at location: PathLocation) -> Point {
        drawingCurve(at: location).point(at: location.t)
    }

    /// The unit direction of travel at `location`.
    func tangent(at location: PathLocation) -> Point {
        drawingCurve(at: location).tangent(at: location.t)
    }

    /// The unit normal at `location`: the tangent turned 90°, `(-y, x)`.
    func normal(at location: PathLocation) -> Point {
        drawingCurve(at: location).normal(at: location.t)
    }

    private func drawingCurve(at location: PathLocation) -> BezierCurve {
        guard let curve = curve(at: location.segmentIndex) else {
            preconditionFailure("location must name a drawing segment")
        }
        return curve
    }
}

// MARK: - Measuring

package extension SegmentContainer where Self: ~Copyable {

    /// Total arc length of every drawing segment.
    func length(accuracy: Double = 1e-8) -> Double {
        let segments = self.segments
        var walker = CurveWalker()
        var total = 0.0
        while let (_, curve) = walker.next(segments) {
            total += curve.length(accuracy: accuracy)
        }
        return total
    }

    /// The closest point on the path to `point`, or `nil` for a path that
    /// draws nothing.
    ///
    /// A first pass finds the nearest end point, an upper bound on the
    /// answer. The second skips every curve whose control points' box lies
    /// farther than the best distance so far (a curve stays inside that box),
    /// so only a few curves near the answer are solved.
    func project(_ point: Point) -> PathProjection? {
        let segments = self.segments
        var bound = Double.infinity
        var walker = CurveWalker()
        while let (_, curve) = walker.next(segments) {
            bound = min(bound, min((curve.to - point).lengthSquared, (curve.from - point).lengthSquared))
        }
        guard bound.isFinite else { return nil }

        var best: PathProjection?
        var bestSquared = bound * (1 + 1e-12)
        walker = CurveWalker()
        while let (index, curve) = walker.next(segments) {
            let minX = min4(curve.from.x, curve.control1.x, curve.control2.x, curve.to.x)
            let maxX = max4(curve.from.x, curve.control1.x, curve.control2.x, curve.to.x)
            let minY = min4(curve.from.y, curve.control1.y, curve.control2.y, curve.to.y)
            let maxY = max4(curve.from.y, curve.control1.y, curve.control2.y, curve.to.y)
            let dx = max3(minX - point.x, 0, point.x - maxX)
            let dy = max3(minY - point.y, 0, point.y - maxY)
            guard dx * dx + dy * dy <= bestSquared,
                let projection = curve.project(point, within: bestSquared)
            else { continue }
            let squared = projection.distance * projection.distance
            if best == nil || squared < bestSquared {
                bestSquared = squared
                best = PathProjection(
                    point: projection.point,
                    location: PathLocation(segmentIndex: index, t: projection.t),
                    distance: projection.distance
                )
            }
        }
        return best
    }
}

// MARK: - Transforming

package extension SegmentContainer where Self: ~Copyable {

    /// The path with every point transformed.
    func applying(_ transform: AffineTransform) -> BezierPath {
        var path = BezierPath(capacity: segments.count)
        let span = segments
        for i in span.indices {
            let segment = span[i]
            switch segment {
            case let .move(to: p):
                path.move(to: p.applying(transform))
            case let .line(to: p):
                path.line(to: p.applying(transform))
            case let .quadCurve(to: p, control: c):
                path.quadCurve(to: p.applying(transform), control: c.applying(transform))
            case let .curve(to: p, control1: c1, control2: c2):
                path.curve(
                    to: p.applying(transform),
                    control1: c1.applying(transform),
                    control2: c2.applying(transform)
                )
            case .close:
                path.close()
            }
        }
        return path
    }

    /// Each subpath as its own path, starting with a move. Moves that draw
    /// nothing are dropped.
    var subpaths: UniqueArray<BezierPath> {
        var result = UniqueArray<BezierPath>()
        var currentPath = BezierPath()
        var start = Point.zero
        var hasDrawing = false

        let span = segments
        for i in span.indices {
            let segment = span[i]
            switch segment {
            case let .move(to: p):
                if hasDrawing { result.append(currentPath) }
                currentPath = BezierPath()
                currentPath.move(to: p)
                start = p
                hasDrawing = false
            case .close:
                if !hasDrawing {
                    currentPath = BezierPath()
                    currentPath.move(to: start)
                }
                currentPath.close()
                result.append(currentPath)
                // Drawing after Z continues from the subpath's start.
                currentPath = BezierPath()
                currentPath.move(to: start)
                hasDrawing = false
            default:
                if currentPath.isEmpty { currentPath.move(to: start) }
                currentPath.append(segment)
                hasDrawing = true
            }
        }
        if hasDrawing { result.append(currentPath) }
        return result
    }

    /// The path with every curve replaced by straight lines that stay within
    /// `tolerance` of it.
    func flattened(tolerance: Double = 0.25) -> BezierPath {
        var path = BezierPath(capacity: segments.count)
        var current = Point.zero
        var start = Point.zero
        let span = segments
        for i in span.indices {
            let segment = span[i]
            switch segment {
            case let .move(to: p):
                path.move(to: p)
                current = p
                start = p
            case let .line(to: p):
                path.line(to: p)
                current = p
            case let .quadCurve(to: p, control: c):
                BezierPath.appendFlattened(
                    BezierCurve(from: current, control: c, to: p),
                    tolerance: tolerance,
                    to: &path
                )
                current = p
            case let .curve(to: p, control1: c1, control2: c2):
                BezierPath.appendFlattened(
                    BezierCurve(from: current, control1: c1, control2: c2, to: p),
                    tolerance: tolerance,
                    to: &path
                )
                current = p
            case .close:
                path.close()
                current = start
            }
        }
        return path
    }

    /// The path with every quadratic curve replaced by the cubic that draws
    /// exactly the same curve (degree elevation: each cubic control point
    /// lies ⅔ of the way from an end point to the quadratic's control).
    /// Every other segment is unchanged. For output that only takes cubics,
    /// such as SF Symbol templates drawn from TrueType glyphs, whose
    /// outlines are quadratic.
    func elevatingQuadCurves() -> BezierPath {
        var path = BezierPath(capacity: segments.count)
        var current = Point.zero
        var start = Point.zero
        let span = segments
        for i in span.indices {
            let segment = span[i]
            switch segment {
            case let .move(to: p):
                path.move(to: p)
                current = p
                start = p
            case let .line(to: p):
                path.line(to: p)
                current = p
            case let .quadCurve(to: p, control: c):
                let cubic = BezierCurve(from: current, control: c, to: p)
                path.curve(to: p, control1: cubic.control1, control2: cubic.control2)
                current = p
            case let .curve(to: p, control1: c1, control2: c2):
                path.curve(to: p, control1: c1, control2: c2)
                current = p
            case .close:
                path.close()
                current = start
            }
        }
        return path
    }
}

package extension BezierPath {

    /// The path traversed backwards: each subpath runs from its end to its
    /// start, and subpaths keep their order.
    ///
    /// Every subpath keeps its segment count, with the same kinds in
    /// reverse order, whatever its points. A closed subpath is reversed as
    /// an open one is, then closed: it starts at its last point, every
    /// segment runs back to where it began, the first one included, and Z
    /// draws the line from its start back to its last point, of zero length
    /// where the two coincide. So it no longer starts at its start, unless
    /// it ended there.
    func reversed() -> BezierPath {
        let segments = self.segments
        var path = BezierPath(capacity: count + 2)

        // End point of each segment; a close ends at its subpath's start.
        func end(_ i: Int, start: Point) -> Point {
            switch segments[i] {
            case let .move(to: p), let .line(to: p), let .quadCurve(to: p, _), let .curve(to: p, _, _): p
            case .close: start
            }
        }

        // Appends segments first..<last in reverse, each ending at its own start.
        func appendReversed(_ first: Int, _ last: Int, start: Point, into path: inout BezierPath) {
            var i = last - 1
            while i >= first {
                let previous = i > 0 ? end(i - 1, start: start) : Point.zero
                switch segments[i] {
                case .line:
                    path.line(to: previous)
                case let .quadCurve(_, control: c):
                    path.quadCurve(to: previous, control: c)
                case let .curve(_, control1: c1, control2: c2):
                    path.curve(to: previous, control1: c2, control2: c1)
                case .move, .close:
                    break
                }
                i -= 1
            }
        }

        var i = 0
        var start = Point.zero
        while i < segments.count {
            if case let .move(to: p) = segments[i] {
                start = p
                i += 1
                continue
            }
            // A run of drawing segments, ended by a close, a move or the end.
            let first = i
            while i < segments.count {
                if case .move = segments[i] { break }
                if case .close = segments[i] { break }
                i += 1
            }
            let last = i
            let lastPoint = last > first ? end(last - 1, start: start) : start

            // Reversed as an open run, from its last point; a closed one is
            // then closed, Z drawing the close's line the other way.
            if i < segments.count, case .close = segments[i] {
                path.move(to: lastPoint)
                appendReversed(first, last, start: start, into: &path)
                path.close()
                i += 1
            } else if last > first {
                path.move(to: lastPoint)
                appendReversed(first, last, start: start, into: &path)
            }
        }
        return path
    }

    fileprivate static func appendFlattened(_ curve: BezierCurve, tolerance: Double, to path: inout BezierPath) {
        let steps = curve.flatteningSteps(tolerance: tolerance)
        let step = 1 / Double(steps)
        for i in 1..<steps {
            path.line(to: curve.point(at: Double(i) * step))
        }
        path.line(to: curve.to)
    }
}
