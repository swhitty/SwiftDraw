//
//  BezierPath+Winding.swift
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

//  Winding numbers and containment.
//
//  A ray from the point towards +x counts each crossing of the outline,
//  +1 going up and -1 going down. Curves are split where y turns, and a
//  y-monotone piece counts if it spans the point's y under the half-open
//  rule (start ≤ y < end going up, end ≤ y < start going down) and crosses
//  to the right of the point. The rule makes pieces that meet exactly at the
//  ray's height count once between them, with no special cases.
//
//  Most curves need no root solving:
//  - a curve whose control points lie wholly above, below or to the left of
//    the point contributes nothing;
//  - a curve wholly to its right crosses the ray as often as it crosses the
//    line through it, so its contribution depends only on its end points.

package extension SegmentContainer where Self: ~Copyable {

    /// How many times the outline winds around `point`, counted positive
    /// for counter-clockwise turns in a y-up system (clockwise on screen,
    /// with y down). Open subpaths are closed with a straight line, as
    /// filling does.
    func windingNumber(at point: Point) -> Int {
        let segments = self.segments
        var winding = 0
        var current = Point.zero
        var start = Point.zero
        for index in segments.indices {
            switch segments[index] {
            case let .move(to: p):
                // Filling closes the subpath that just ended.
                winding += WindingRay.line(current, start, point)
                current = p
                start = p
            case let .line(to: p):
                winding += WindingRay.line(current, p, point)
                current = p
            case let .quadCurve(to: p, control: c):
                winding += WindingRay.curve(BezierCurve(from: current, control: c, to: p), point)
                current = p
            case let .curve(to: p, control1: c1, control2: c2):
                winding += WindingRay.curve(BezierCurve(from: current, control1: c1, control2: c2, to: p), point)
                current = p
            case .close:
                winding += WindingRay.line(current, start, point)
                current = start
            }
        }
        winding += WindingRay.line(current, start, point)
        return winding
    }

    /// Whether `point` lies inside the filled path. Points exactly on the
    /// outline may go either way.
    func contains(_ point: Point, fillRule: BezierPath.FillRule = .nonZero) -> Bool {
        fillRule.isInside(windingNumber(at: point))
    }

    /// Whether every point of `other`'s fill lies inside this path's fill.
    ///
    /// The outline of `other` must stay inside this path: it is split where
    /// the outlines meet and the middle of every piece is tested. And no
    /// part of this outline may lie inside `other`, as a hole of this path
    /// inside `other` would. Where the outlines run along each other, the
    /// result may go either way.
    func contains(
        _ other: borrowing some SegmentContainer & ~Copyable,
        fillRule: BezierPath.FillRule = .nonZero
    ) -> Bool {
        let crossings = intersections(with: other)

        // Points along `other`'s outline, between where it meets this one.
        var drewSomething = false
        var otherInside = true
        BezierPath.forEachPieceMiddle(of: other, splitAt: crossings.map { $0.location2 }) { middle in
            drewSomething = true
            if otherInside && !contains(middle, fillRule: fillRule) { otherInside = false }
        }
        guard drewSomething, otherInside else { return false }

        // Nor may this outline pass inside `other`.
        var selfOutside = true
        BezierPath.forEachPieceMiddle(of: self, splitAt: crossings.map { $0.location1 }) { middle in
            if selfOutside && other.contains(middle, fillRule: fillRule) { selfOutside = false }
        }
        return selfOutside
    }
}

package extension BezierPath {

    /// How a winding number decides what is inside.
    enum FillRule: Hashable, Sendable, BitwiseCopyable {
        /// Inside where the winding number isn't zero.
        case nonZero
        /// Inside where the winding number is odd.
        case evenOdd
        /// Inside where the winding number is above zero: only what
        /// counter-clockwise loops (in a y-up system) enclose.
        case positive
        /// Inside where the winding number is below zero.
        case negative

        @inline(__always)
        func isInside(_ winding: Int) -> Bool {
            switch self {
            case .nonZero: winding != 0
            case .evenOdd: winding & 1 != 0
            case .positive: winding > 0
            case .negative: winding < 0
            }
        }
    }
}

extension BezierPath {

    /// Calls `body` with the middle of each piece of the outline (open
    /// subpaths closed, as filled) after splitting at `locations`.
    static func forEachPieceMiddle(
        of path: borrowing some SegmentContainer & ~Copyable,
        splitAt locations: [PathLocation],
        _ body: (Point) -> Void
    ) {
        let splits = locations.filter { $0.t > 0 && $0.t < 1 }.sorted()
        var k = 0
        path.forEachCurve(closingOpenSubpaths: true) { index, curve in
            // Curves come in segment order, apart from implied closing lines
            // (index -1), which nothing splits.
            var previous = 0.0
            if index >= 0 {
                while k < splits.count && splits[k].segmentIndex < index { k += 1 }
                while k < splits.count && splits[k].segmentIndex == index {
                    let t = splits[k].t
                    if t > previous {
                        body(curve.point(at: (previous + t) / 2))
                        previous = t
                    }
                    k += 1
                }
            }
            body(curve.point(at: (previous + 1) / 2))
        }
    }
}

/// One curve's contribution to the winding number at a point.
enum WindingRay {

    /// 1 if `y` is above `level` (the half-open rule's step).
    @inline(__always)
    static func above(_ y: Double, _ level: Double) -> Int {
        y > level ? 1 : 0
    }

    @inline(__always)
    static func line(_ a: Point, _ b: Point, _ point: Point) -> Int {
        let step = above(b.y, point.y) - above(a.y, point.y)
        guard step != 0 else { return 0 }
        // Where the line reaches the ray's height.
        let x = a.x + (point.y - a.y) * (b.x - a.x) / (b.y - a.y)
        return x > point.x ? step : 0
    }

    @inline(__always)
    static func curve(_ curve: BezierCurve, _ point: Point) -> Int {
        let (y0, y1, y2, y3) = (curve.from.y, curve.control1.y, curve.control2.y, curve.to.y)
        let py = point.y
        // The curve lies within its control points. Under the half-open
        // rule a curve whose top is at the ray's height doesn't count.
        if py < min4(y0, y1, y2, y3) || py >= max4(y0, y1, y2, y3) { return 0 }
        let (x0, x1, x2, x3) = (curve.from.x, curve.control1.x, curve.control2.x, curve.to.x)
        if point.x >= max4(x0, x1, x2, x3) { return 0 }
        if curve.order == .line { return line(curve.from, curve.to, point) }
        if point.x < min4(x0, x1, x2, x3) {
            // Wholly to the right: the end points decide.
            return above(y3, py) - above(y0, py)
        }
        return straddling(curve, point)
    }

    /// One monotone piece of a curve: usually decided by its ends alone.
    @inline(__always)
    static func monotone(_ piece: CurvePiece, _ point: Point) -> Int {
        let py = point.y
        let step = above(piece.p3.y, py) - above(piece.p0.y, py)
        guard step != 0 else { return 0 }
        let px = point.x
        let (x0, x1, x2, x3) = (piece.p0.x, piece.p1.x, piece.p2.x, piece.p3.x)
        if px < min4(x0, x1, x2, x3) { return step }
        if px >= max4(x0, x1, x2, x3) { return 0 }
        return crossesRight(piece, point) ? step : 0
    }

    /// Whether a y-monotone piece meets the ray's height right of the point.
    /// Newton's method kept inside a shrinking bracket: the piece crosses
    /// the height once.
    fileprivate static func crossesRight(_ piece: CurvePiece, _ point: Point) -> Bool {
        let py = point.y
        let (y0, y1, y2, y3) = (piece.p0.y, piece.p1.y, piece.p2.y, piece.p3.y)
        // Power basis of y(t) − py.
        let a = -y0 + 3 * y1 - 3 * y2 + y3
        let b = 3 * y0 - 6 * y1 + 3 * y2
        let c = 3 * (y1 - y0)
        let d = y0 - py
        let rising = y3 > y0
        var lo = 0.0
        var hi = 1.0
        var t = d / (y0 - y3)
        if !(t > 0 && t < 1) { t = 0.5 }
        for _ in 0..<64 {
            let f = ((a * t + b) * t + c) * t + d
            if f == 0 { break }
            if (f > 0) == rising { hi = t } else { lo = t }
            let slope = (3 * a * t + 2 * b) * t + c
            var next = slope != 0 ? t - f / slope : (lo + hi) / 2
            if !(next > lo && next < hi) { next = (lo + hi) / 2 }
            if abs(next - t) <= 1e-15 || hi - lo <= 1e-15 {
                t = next
                break
            }
            t = next
        }
        let u = 1 - t
        let x =
            u * u * u * piece.p0.x + 3 * u * u * t * piece.p1.x + 3 * u * t * t * piece.p2.x + t * t * t * piece.p3.x
        return x > point.x
    }

    /// A curve whose box contains the point: split where y turns and count
    /// each monotone piece that crosses the ray's height right of the point.
    fileprivate static func straddling(_ curve: BezierCurve, _ point: Point) -> Int {
        let py = point.y
        let (y0, y1, y2, y3) = (curve.from.y, curve.control1.y, curve.control2.y, curve.to.y)

        // Power basis of y(t) - py.
        let a = -y0 + 3 * y1 - 3 * y2 + y3
        let b = 3 * y0 - 6 * y1 + 3 * y2
        let c = 3 * (y1 - y0)
        let d = y0 - py

        // Where y turns: roots of y'(t) = 3a·t² + 2b·t + c.
        let turns = Polynomial.quadraticRoots(3 * a, 2 * b, c)
        var bounds: (Double, Double, Double, Double) = (0, 1, 1, 1)
        var count = 1
        func add(_ t: Double) {
            guard t > 0, t < 1 else { return }
            switch count {
            case 1: bounds.1 = t
            case 2: bounds.2 = t
            default: bounds.3 = t
            }
            count += 1
        }
        for i in 0..<turns.count { add(turns[i]) }
        // Sort the (at most two) turning points.
        if count == 3 && bounds.2 < bounds.1 { (bounds.1, bounds.2) = (bounds.2, bounds.1) }

        func y(_ t: Double) -> Double {
            t == 0 ? y0 : (t == 1 ? y3 : ((a * t + b) * t + c) * t + y0)
        }

        var winding = 0
        var roots: Roots?
        var low = 0.0
        var lowY = y0
        for k in 1...count {
            let high = k == count ? 1.0 : (k == 1 ? bounds.1 : bounds.2)
            let highY = y(high)
            defer { low = high; lowY = highY }
            let step = above(highY, py) - above(lowY, py)
            guard step != 0 else { continue }

            // The piece crosses the ray's height once: find where.
            if roots == nil { roots = Polynomial.cubicRoots(a, b, c, d) }
            var t = -1.0
            if let roots {
                for i in 0..<roots.count where roots[i] >= low - 1e-9 && roots[i] <= high + 1e-9 {
                    t = roots[i]
                    break
                }
            }
            if t < 0 {
                // Rounding put the root just outside: bisect the monotone piece.
                var (lo, hi) = (low, high)
                let rising = highY > lowY
                for _ in 0..<64 {
                    let mid = (lo + hi) / 2
                    if (y(mid) > py) == rising { hi = mid } else { lo = mid }
                }
                t = (lo + hi) / 2
            }
            if curve.point(at: t).x > point.x { winding += step }
        }
        return winding
    }
}
