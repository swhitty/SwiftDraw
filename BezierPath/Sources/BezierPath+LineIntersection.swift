//
//  BezierPath+LineIntersection.swift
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

extension SegmentContainer where Self: ~Copyable {

    /// Every point where the path crosses the line segment `line`, in path order.
    ///
    /// A crossing exactly at the join between two segments can be reported
    /// by both. Stretches where the path runs along the line are not reported.
    package func intersections(with line: (from: Point, to: Point)) -> UniqueArray<Point> {
        var points = UniqueArray<Point>()
        guard let intersector = LineIntersector(line) else { return points }
        var current = Point.zero
        var start = Point.zero

        let span = segments
        for i in span.indices {
            let segment = span[i]
            switch segment {
            case let .move(to: p):
                current = p
                start = p
            case let .line(to: p):
                intersector.appendLine(current, p, into: &points)
                current = p
            case let .quadCurve(to: p, control: c):
                let curve = BezierCurve(from: current, control: c, to: p)
                intersector.appendCubic(current, curve.control1, curve.control2, p, into: &points)
                current = p
            case let .curve(to: p, control1: c1, control2: c2):
                intersector.appendCubic(current, c1, c2, p, into: &points)
                current = p
            case .close:
                if current != start {
                    intersector.appendLine(current, start, into: &points)
                }
                current = start
            }
        }
        return points
    }
}

/// Intersects segments with one fixed line segment.
///
/// Each point is measured two ways against the line: `side` is its signed
/// distance across the line (scaled by the line's length), and `along` is its
/// position along it, 0 at `from` and 1 at `to`. Both are affine, so a cubic's
/// `side` is itself a cubic whose Bernstein coefficients are the sides of the
/// control points.
struct LineIntersector {
    private let origin: Point
    private let dx: Double
    private let dy: Double
    private let lengthSquared: Double

    /// `nil` when the line has zero length.
    init?(_ line: (from: Point, to: Point)) {
        origin = line.from
        dx = line.to.x - line.from.x
        dy = line.to.y - line.from.y
        lengthSquared = dx * dx + dy * dy
        guard lengthSquared > 0 else { return nil }
    }

    @inline(__always)
    private func side(_ p: Point) -> Double {
        (p.x - origin.x) * dy - (p.y - origin.y) * dx
    }

    @inline(__always)
    private func along(_ p: Point) -> Double {
        ((p.x - origin.x) * dx + (p.y - origin.y) * dy) / lengthSquared
    }

    @inline(__always)
    private func isWithinLine(_ u: Double) -> Bool {
        u >= -1e-9 && u <= 1 + 1e-9
    }

    func appendLine(_ a: Point, _ b: Point, into points: inout UniqueArray<Point>) {
        let sa = side(a)
        let sb = side(b)
        // Both ends strictly on one side, or collinear (overlap, not a crossing).
        if (sa > 0 && sb > 0) || (sa < 0 && sb < 0) || sa == sb {
            return
        }
        let t = sa / (sa - sb)
        let p = Point(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
        if isWithinLine(along(p)) {
            points.append(p)
        }
    }

    func appendCubic(_ p0: Point, _ p1: Point, _ p2: Point, _ p3: Point, into points: inout UniqueArray<Point>) {
        let s0 = side(p0)
        let s1 = side(p1)
        let s2 = side(p2)
        let s3 = side(p3)

        // The curve lies within its control points' hull: if they are all on
        // one side of the line, or all beyond one end of it, it can't cross.
        if (s0 > 0 && s1 > 0 && s2 > 0 && s3 > 0) || (s0 < 0 && s1 < 0 && s2 < 0 && s3 < 0) {
            return
        }
        let u0 = along(p0)
        let u1 = along(p1)
        let u2 = along(p2)
        let u3 = along(p3)
        if (u0 < 0 && u1 < 0 && u2 < 0 && u3 < 0) || (u0 > 1 && u1 > 1 && u2 > 1 && u3 > 1) {
            return
        }

        // Bernstein to power basis.
        let a = -s0 + 3 * s1 - 3 * s2 + s3
        let b = 3 * s0 - 6 * s1 + 3 * s2
        let c = -3 * s0 + 3 * s1
        let roots = Polynomial.cubicRoots(a, b, c, s0)

        for i in 0..<roots.count {
            let t = roots[i]
            let mt = 1 - t
            let w0 = mt * mt * mt
            let w1 = 3 * mt * mt * t
            let w2 = 3 * mt * t * t
            let w3 = t * t * t
            let u = w0 * u0 + w1 * u1 + w2 * u2 + w3 * u3
            if isWithinLine(u) {
                points.append(
                    Point(
                        x: w0 * p0.x + w1 * p1.x + w2 * p2.x + w3 * p3.x,
                        y: w0 * p0.y + w1 * p1.y + w2 * p2.y + w3 * p3.y
                    )
                )
            }
        }
    }
}
