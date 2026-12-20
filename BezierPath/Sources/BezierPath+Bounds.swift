//
//  BezierPath+Bounds.swift
//  swift-bezier-path
//
//  Created by Simon Whitty on 15/8/22.
//  Copyright 2022 Simon Whitty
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

    /// The smallest rectangle containing every point the path draws.
    ///
    /// Control points only count where the curve actually reaches toward
    /// them, and moves that draw nothing are ignored. A path that draws
    /// nothing has zero-sized bounds at the origin.
    package var bounds: Rect {
        var box = Box()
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
                box.include(current)
                box.include(p)
                current = p
            case let .quadCurve(to: p, control: c):
                box.include(current)
                box.include(p)
                let curve = BezierCurve(from: current, control: c, to: p)
                box.includeCurve(from: current, curve.control1, curve.control2, to: p)
                current = p
            case let .curve(to: p, control1: c1, control2: c2):
                box.include(current)
                box.include(p)
                box.includeCurve(from: current, c1, c2, to: p)
                current = p
            case .close:
                // Both ends are already included.
                current = start
            }
        }
        return box.rect
    }
}

extension BezierPath {

    /// Exact bounds of a single cubic.
    static func cubicBounds(from p0: Point, _ p1: Point, _ p2: Point, to p3: Point) -> (min: Point, max: Point) {
        var box = Box()
        box.include(p0)
        box.include(p3)
        box.includeCurve(from: p0, p1, p2, to: p3)
        return (Point(x: box.minX, y: box.minY), Point(x: box.maxX, y: box.maxY))
    }
}

/// A running bounding box that never allocates.
private struct Box {
    var minX = Double.infinity
    var minY = Double.infinity
    var maxX = -Double.infinity
    var maxY = -Double.infinity

    var rect: Rect {
        guard minX <= maxX else {
            return Rect(min: .zero, max: .zero)
        }
        return Rect(min: Point(x: minX, y: minY), max: Point(x: maxX, y: maxY))
    }

    @inline(__always)
    mutating func include(_ p: Point) {
        minX = min(minX, p.x)
        maxX = max(maxX, p.x)
        minY = min(minY, p.y)
        maxY = max(maxY, p.y)
    }

    /// Expects the end points to be included already. A curve lies within
    /// the hull of its control points, so when both control points are inside
    /// the box the curve can't extend it. Otherwise only an axis whose control
    /// points stick out is solved, at the roots of that axis's derivative.
    @inline(__always)
    mutating func includeCurve(from p0: Point, _ p1: Point, _ p2: Point, to p3: Point) {
        if p1.x < minX || p1.x > maxX || p2.x < minX || p2.x > maxX {
            let (low, high) = Self.extremes(p0.x, p1.x, p2.x, p3.x)
            minX = min(minX, low)
            maxX = max(maxX, high)
        }
        if p1.y < minY || p1.y > maxY || p2.y < minY || p2.y > maxY {
            let (low, high) = Self.extremes(p0.y, p1.y, p2.y, p3.y)
            minY = min(minY, low)
            maxY = max(maxY, high)
        }
    }

    /// Lowest and highest values of one coordinate of a cubic within 0...1,
    /// from where its derivative is zero. The ends are handled by the caller.
    @inline(__always)
    static func extremes(_ p0: Double, _ p1: Double, _ p2: Double, _ p3: Double) -> (Double, Double) {
        // B'(t) / 3 = a·t² + b·t + c
        let a = -p0 + 3 * p1 - 3 * p2 + p3
        let b = 2 * (p0 - 2 * p1 + p2)
        let c = p1 - p0
        let roots = Polynomial.quadraticRoots(a, b, c)

        var low = Double.infinity
        var high = -Double.infinity
        for i in 0..<roots.count {
            let t = roots[i]
            let mt = 1 - t
            let value = mt * mt * mt * p0 + 3 * mt * mt * t * p1 + 3 * mt * t * t * p2 + t * t * t * p3
            low = min(low, value)
            high = max(high, value)
        }
        return (low, high)
    }
}
