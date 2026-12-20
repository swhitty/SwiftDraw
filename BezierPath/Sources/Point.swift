//
//  Point.swift
//  swift-bezier-path
//
//  Created by Simon Whitty on 6/8/22.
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

package struct Point: Hashable, Sendable, BitwiseCopyable {
    package var x: Double
    package var y: Double

    package init(x: Double, y: Double) {
        self.x = x
        self.y = y
    }
}

package extension Point {

    @inlinable static func + (lhs: Point, rhs: Point) -> Point { Point(x: lhs.x + rhs.x, y: lhs.y + rhs.y) }
    @inlinable static func - (lhs: Point, rhs: Point) -> Point { Point(x: lhs.x - rhs.x, y: lhs.y - rhs.y) }
    @inlinable static func * (lhs: Point, rhs: Double) -> Point { Point(x: lhs.x * rhs, y: lhs.y * rhs) }
    @inlinable static func * (lhs: Double, rhs: Point) -> Point { Point(x: lhs * rhs.x, y: lhs * rhs.y) }
    @inlinable static func / (lhs: Point, rhs: Double) -> Point { Point(x: lhs.x / rhs, y: lhs.y / rhs) }
    @inlinable static prefix func - (point: Point) -> Point { Point(x: -point.x, y: -point.y) }
    @inlinable static func += (lhs: inout Point, rhs: Point) { lhs = lhs + rhs }
    @inlinable static func -= (lhs: inout Point, rhs: Point) { lhs = lhs - rhs }

    /// Dot product, treating both points as vectors.
    @inlinable func dot(_ other: Point) -> Double { x * other.x + y * other.y }

    /// The z component of the cross product: positive when `other` turns
    /// counter-clockwise from `self` in a y-up system.
    @inlinable func cross(_ other: Point) -> Double { x * other.y - y * other.x }

    @inlinable var lengthSquared: Double { x * x + y * y }
    @inlinable var length: Double { lengthSquared.squareRoot() }

    @inlinable func distance(to other: Point) -> Double { (self - other).length }

    /// The vector scaled to length 1, or `.zero` for the zero vector.
    @inlinable var normalized: Point {
        let length = self.length
        return length > 0 ? self / length : Point(x: 0, y: 0)
    }

    /// The vector rotated by 90°: `(-y, x)`.
    @inlinable var perpendicular: Point { Point(x: -y, y: x) }

    /// The point a fraction `t` of the way from `self` to `other`.
    @inlinable func interpolated(to other: Point, at t: Double) -> Point {
        Point(x: x + (other.x - x) * t, y: y + (other.y - y) * t)
    }
}

extension Point {

    static let zero = Point(x: 0, y: 0)
    static let maximum = Point(x: .greatestFiniteMagnitude, y: .greatestFiniteMagnitude)
    static let minimum = Point(x: -.greatestFiniteMagnitude, y: -.greatestFiniteMagnitude)

    func minimum(combining other: Point) -> Point {
        Point(
            x: min(x, other.x),
            y: min(y, other.y)
        )
    }

    func maximum(combining other: Point) -> Point {
        Point(
            x: max(x, other.x),
            y: max(y, other.y)
        )
    }
}

// Swift's min and max of more than three values are variadic and build an
// array on every call, which shows up in tight loops. These don't.

@inline(__always)
func min4(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
    let ab = a < b ? a : b
    let cd = c < d ? c : d
    return ab < cd ? ab : cd
}

@inline(__always)
func max4(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
    let ab = a > b ? a : b
    let cd = c > d ? c : d
    return ab > cd ? ab : cd
}

@inline(__always)
func max3(_ a: Double, _ b: Double, _ c: Double) -> Double {
    let ab = a > b ? a : b
    return ab > c ? ab : c
}
