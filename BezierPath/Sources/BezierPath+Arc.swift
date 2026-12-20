//
//  BezierPath+Arc.swift
//  swift-bezier-path
//
//  Created by Simon Whitty on 20/12/26.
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

// sin, cos, tan and atan2 come from the platform C library, not Foundation,
// so this file also builds for Embedded Swift.
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(WASILibc)
import WASILibc
#elseif canImport(Android)
import Android
#elseif canImport(ucrt)
import ucrt
#endif

package extension BezierPath {

    /// An arc of an ellipse, in centre form.
    ///
    /// Angles are in radians and measured on the ellipse before rotation,
    /// as SVG does: the point at angle θ is the centre plus
    /// `(radii.x · cos θ, radii.y · sin θ)` turned by `rotation`. A positive
    /// angle or sweep turns from +x towards +y, anticlockwise when y points
    /// up and clockwise on screen when y points down.
    ///
    /// The arc is drawn with ``cubicCount`` cubics that depend only on the
    /// sweep: one per quarter turn, and a sweep within 1% of a whole number
    /// of quarters takes that many. 90° is one cubic, as is 90.5°; 91° is two.
    /// The pieces are equal, and a piece that starts and ends on the axes is
    /// the same cubic the stroker uses for round joins and caps, so circles,
    /// rounded corners and semicircles round one centre coincide exactly.
    struct Arc: Equatable, Sendable, BitwiseCopyable {
        package var center: Point
        /// The radii along the ellipse's own axes: `x` along the direction at
        /// `rotation`, `y` across it. Negative radii act as their magnitude.
        package var radii: Point
        /// The angle of the ellipse's x axis, in radians.
        package var rotation: Double
        package var startAngle: Double
        package var sweep: Double

        package init(center: Point, radii: Point, rotation: Double = 0, startAngle: Double, sweep: Double) {
            self.center = center
            self.radii = radii
            self.rotation = rotation
            self.startAngle = startAngle
            self.sweep = sweep
        }

        package init(center: Point, radius: Double, startAngle: Double, sweep: Double) {
            self.init(center: center, radii: Point(x: radius, y: radius), startAngle: startAngle, sweep: sweep)
        }

        /// The arc SVG's `A` command draws from `from` to `to`, found as the
        /// SVG specification's appendix F.6 says: radii are made positive and,
        /// when too small to span the two points, scaled up until they do.
        /// `rotation` is in radians, and `largeArc` and `sweep` are SVG's flags,
        /// `sweep` choosing the positive direction.
        ///
        /// Returns `nil` when SVG draws no arc: when the points are equal
        /// (nothing is drawn), or a radius is zero or an input is not finite
        /// (a straight line is drawn). ``BezierPath/arc(to:radii:rotation:largeArc:sweep:)``
        /// handles both.
        package init?(from: Point, to: Point, radii: Point, rotation: Double = 0, largeArc: Bool, sweep: Bool) {
            guard from.isFinite, to.isFinite, radii.isFinite, rotation.isFinite, from != to else { return nil }
            var rx = abs(radii.x)
            var ry = abs(radii.y)
            guard rx > 0, ry > 0 else { return nil }
            let axis = Self.direction(rotation)
            // Half the chord, in the ellipse's frame, and over the radii.
            let half = (from - to) * 0.5
            let x = axis.x * half.x + axis.y * half.y
            let y = axis.x * half.y - axis.y * half.x
            var sx = x / rx
            var sy = y / ry
            let lambda = sx * sx + sy * sy
            guard lambda > 0, lambda.isFinite else { return nil }
            // The centre's offset from the chord's midpoint, in the frame.
            var offset = Point.zero
            if lambda >= 1 {
                let scale = lambda.squareRoot()
                rx *= scale
                ry *= scale
                sx /= scale
                sy /= scale
            } else {
                var coefficient = ((1 - lambda) / lambda).squareRoot()
                if largeArc == sweep { coefficient = -coefficient }
                offset = Point(x: coefficient * rx * sy, y: -coefficient * ry * sx)
            }
            // The ends as directions on the unit circle.
            let u0 = Point(x: sx - offset.x / rx, y: sy - offset.y / ry)
            let u1 = Point(x: -sx - offset.x / rx, y: -sy - offset.y / ry)
            var delta = atan2(u0.cross(u1), u0.dot(u1))
            if sweep, delta < 0 { delta += 2 * Double.pi }
            if !sweep, delta > 0 { delta -= 2 * Double.pi }
            guard delta != 0 else { return nil }
            let mid = Point(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
            let center = mid + Point(x: axis.x * offset.x - axis.y * offset.y, y: axis.y * offset.x + axis.x * offset.y)
            self.init(
                center: center,
                radii: Point(x: rx, y: ry),
                rotation: rotation,
                startAngle: atan2(u0.y, u0.x),
                sweep: delta
            )
        }

        /// The point at `angle` radians on the ellipse.
        package func point(atAngle angle: Double) -> Point {
            frame.map(Self.direction(angle))
        }

        package var start: Point { point(atAngle: startAngle) }

        package var end: Point { point(atAngle: startAngle + sweep) }

        /// The number of cubics the arc is drawn with: none for a zero or
        /// non-finite sweep, or one of more than 65,536 turns; otherwise one
        /// per quarter turn, with a sweep within 1% of a whole number of
        /// quarters rounded to it.
        package var cubicCount: Int {
            guard sweep != 0, sweep.isFinite else { return 0 }
            let quarters = abs(sweep) / (Double.pi / 2)
            guard quarters <= Self.maximumQuarters else { return 0 }
            return Swift.max(1, Int((quarters - Self.quarterTolerance).rounded(.up)))
        }

        /// The arc's cubics, from ``start`` to ``end``.
        package var curves: [BezierCurve] {
            var curves: [BezierCurve] = []
            curves.reserveCapacity(cubicCount)
            forEachCubic(endingAt: nil) { curves.append($0) }
            return curves
        }

        /// The handle length of a quarter-circle cubic of radius 1:
        /// 4/3·tan(π/8). The curve passes through the arc's midpoint and
        /// strays at most 2.7e-4 of the radius outside it.
        static let quarterHandle = 0.5522847498307936

        /// How far, in quarter turns, a sweep may pass a whole number of
        /// quarters and still be drawn with that many cubics.
        static let quarterTolerance = 0.01

        static let maximumQuarters = 4.0 * 65536

        var isFinite: Bool {
            center.isFinite && radii.isFinite && rotation.isFinite && startAngle.isFinite && sweep.isFinite
        }

        var frame: ArcFrame {
            ArcFrame(center: center, radii: Point(x: abs(radii.x), y: abs(radii.y)), axis: Self.direction(rotation))
        }

        /// Calls `body` with each cubic in turn. The last ends exactly on
        /// `last` when given, such as an SVG arc's end point.
        func forEachCubic(endingAt last: Point?, _ body: (BezierCurve) -> Void) {
            let n = cubicCount
            guard n > 0 else { return }
            let frame = self.frame
            let step = sweep / Double(n)
            let handle = Self.handle(for: step)
            var from = Self.direction(startAngle)
            var start = frame.map(from)
            for i in 1...n {
                let to = Self.direction(i == n ? startAngle + sweep : startAngle + step * Double(i))
                var curve = frame.cubic(from: from, to: to, handle: handle)
                if i == n, let last {
                    curve = BezierCurve(from: curve.from, control1: curve.control1, control2: curve.control2, to: last)
                }
                curve = BezierCurve(from: start, control1: curve.control1, control2: curve.control2, to: curve.to)
                body(curve)
                from = to
                start = curve.to
            }
        }

        /// Appends the cubics, assuming the path is already at ``start``.
        func appendCubics(endingAt last: Point?, into path: inout BezierPath) {
            forEachCubic(endingAt: last) { curve in
                path.curve(to: curve.to, control1: curve.control1, control2: curve.control2)
            }
        }

        /// The handle length, on a circle of radius 1, of a cubic spanning
        /// `angle` radians: 4/3·tan(angle/4), with whole quarter turns given
        /// the stroker's constant exactly.
        static func handle(for angle: Double) -> Double {
            if abs(abs(angle) - Double.pi / 2) <= 1e-9 {
                return angle < 0 ? -quarterHandle : quarterHandle
            }
            return 4.0 / 3.0 * tan(angle / 4)
        }

        /// The unit vector at `angle`, exactly on an axis when the angle is
        /// within about 1.6e-9 radians of a multiple of 90°.
        static func direction(_ angle: Double) -> Point {
            let quarters = angle / (Double.pi / 2)
            let k = quarters.rounded()
            if abs(quarters - k) <= 1e-9, abs(k) < 1e15 {
                switch Int(k) & 3 {
                case 0: return Point(x: 1, y: 0)
                case 1: return Point(x: 0, y: 1)
                case 2: return Point(x: -1, y: 0)
                default: return Point(x: 0, y: -1)
                }
            }
            return Point(x: cos(angle), y: sin(angle))
        }
    }

    /// How a rounded rectangle's corners curve.
    enum CornerStyle: Hashable, Sendable, BitwiseCopyable {
        /// A quarter ellipse, as CoreGraphics and SVG draw it. Its curvature
        /// jumps from zero to `1 / radius` where the side meets the corner.
        case circular
        /// The smoother corner of SwiftUI's `.continuous` style and iOS
        /// icons: its curvature builds up gradually along about 1.53 radii
        /// of each side, so the corner flows into the straight edge.
        case continuous
    }

    /// The radii of each corner of a rounded rectangle, named by the corner's
    /// coordinates so they read the same whichever way y points: `x` is the
    /// radius along the horizontal sides, `y` along the vertical ones.
    struct CornerRadii: Equatable, Sendable, BitwiseCopyable {
        package var minXMinY: Point
        package var maxXMinY: Point
        package var maxXMaxY: Point
        package var minXMaxY: Point

        package init(minXMinY: Point, maxXMinY: Point, maxXMaxY: Point, minXMaxY: Point) {
            self.minXMinY = minXMinY
            self.maxXMinY = maxXMinY
            self.maxXMaxY = maxXMaxY
            self.minXMaxY = minXMaxY
        }

        package init(_ radii: Point) {
            self.init(minXMinY: radii, maxXMinY: radii, maxXMaxY: radii, minXMaxY: radii)
        }

        package init(_ radius: Double) {
            self.init(Point(x: radius, y: radius))
        }
    }

    /// Appends `arc`: a line to its start, or a new subpath there when no
    /// subpath is open, then its cubics. The line is drawn even when it has
    /// no length, as in CoreGraphics and the HTML canvas, so the segments
    /// depend only on the calls made. Nothing is appended for an arc with a
    /// non-finite value.
    mutating func append(_ arc: Arc) {
        guard arc.isFinite else { return }
        reserveFreeCapacity(1 + arc.cubicCount)
        let start = arc.start
        if hasOpenSubpath {
            line(to: start)
        } else {
            move(to: start)
        }
        arc.appendCubics(endingAt: nil, into: &self)
    }

    /// Appends an arc of an ellipse in centre form, as ``append(_:)`` does.
    mutating func arc(center: Point, radii: Point, rotation: Double = 0, startAngle: Double, sweep: Double) {
        append(Arc(center: center, radii: radii, rotation: rotation, startAngle: startAngle, sweep: sweep))
    }

    /// Appends an arc of a circle in centre form, as ``append(_:)`` does.
    mutating func arc(center: Point, radius: Double, startAngle: Double, sweep: Double) {
        append(Arc(center: center, radius: radius, startAngle: startAngle, sweep: sweep))
    }

    /// Appends the arc SVG's `A` command draws from the current point to
    /// `to`, ending exactly on `to`. `rotation` is in radians.
    ///
    /// As SVG's appendix F.6 says, equal points draw nothing, a zero radius
    /// draws a straight line, and radii too small to span the points are
    /// scaled up. A non-finite radius or rotation also draws a line, and a
    /// non-finite `to` draws nothing. With no current point, the path moves
    /// to `to`.
    mutating func arc(to: Point, radii: Point, rotation: Double = 0, largeArc: Bool, sweep: Bool) {
        guard to.isFinite else { return }
        guard let from = currentPoint else {
            move(to: to)
            return
        }
        guard from != to else { return }
        if !hasOpenSubpath { move(to: from) }
        if let arc = Arc(from: from, to: to, radii: radii, rotation: rotation, largeArc: largeArc, sweep: sweep) {
            reserveFreeCapacity(arc.cubicCount)
            arc.appendCubics(endingAt: to, into: &self)
        } else {
            line(to: to)
        }
    }

    /// Appends a circular arc of `radius` tangent to the line from the
    /// current point to `tangent1End` and to the line from there to
    /// `tangent2End`, as CoreGraphics and the HTML canvas do: a line to the
    /// first tangent point, then the arc to the second.
    ///
    /// A zero radius, or points in a line, draw only a line to `tangent1End`.
    /// A negative radius acts as its magnitude. With no current point, the
    /// path moves to `tangent1End`.
    mutating func arc(tangent1End p1: Point, tangent2End p2: Point, radius: Double) {
        guard p1.isFinite, p2.isFinite, radius.isFinite else { return }
        guard let p0 = currentPoint else {
            move(to: p1)
            return
        }
        if !hasOpenSubpath { move(to: p0) }
        let r = abs(radius)
        let d0 = (p0 - p1).normalized
        let d2 = (p2 - p1).normalized
        let sine = d0.cross(d2)
        guard r > 0, d0 != .zero, d2 != .zero, abs(sine) > 1e-12 else {
            line(to: p1)
            return
        }
        // Half the angle between the legs at p1, and how far from p1 the arc
        // meets each leg: r / tan(half), written so a right angle is exact.
        let cosine = d0.dot(d2)
        let half = atan2(abs(sine), cosine) / 2
        let reach = r * (1 + cosine) / abs(sine)
        let t1 = p1 + d0 * reach
        let t2 = p1 + d2 * reach
        // The centre lies off the incoming leg, on the side the path turns.
        let left = sine < 0
        let normal = left ? d0.perpendicular * -1 : d0.perpendicular
        let center = t1 + normal * r
        let start = -normal
        let turn = Double.pi - 2 * half
        let arc = Arc(center: center, radius: r, startAngle: atan2(start.y, start.x), sweep: left ? turn : -turn)
        reserveFreeCapacity(1 + arc.cubicCount)
        line(to: t1)
        arc.appendCubics(endingAt: t2, into: &self)
    }

    /// Appends a closed ellipse filling `rect`: it starts at the middle of
    /// the right side (maximum x), turns towards increasing y, and is drawn
    /// with four cubics whose ends lie exactly on the sides' midpoints.
    mutating func ellipse(in rect: Rect) {
        let x0 = Swift.min(rect.min.x, rect.max.x)
        let x1 = Swift.max(rect.min.x, rect.max.x)
        let y0 = Swift.min(rect.min.y, rect.max.y)
        let y1 = Swift.max(rect.min.y, rect.max.y)
        guard x0.isFinite, x1.isFinite, y0.isFinite, y1.isFinite else { return }
        let cx = (x0 + x1) / 2
        let cy = (y0 + y1) / 2
        let hx = (x1 - x0) / 2 * Arc.quarterHandle
        let hy = (y1 - y0) / 2 * Arc.quarterHandle
        reserveFreeCapacity(6)
        move(to: Point(x: x1, y: cy))
        curve(to: Point(x: cx, y: y1), control1: Point(x: x1, y: cy + hy), control2: Point(x: cx + hx, y: y1))
        curve(to: Point(x: x0, y: cy), control1: Point(x: cx - hx, y: y1), control2: Point(x: x0, y: cy + hy))
        curve(to: Point(x: cx, y: y0), control1: Point(x: x0, y: cy - hy), control2: Point(x: cx - hx, y: y0))
        curve(to: Point(x: x1, y: cy), control1: Point(x: cx + hx, y: y0), control2: Point(x: x1, y: cy - hy))
        close()
    }

    /// Appends a closed circle starting at `center + (radius, 0)` and turning
    /// towards increasing y, with the same four cubics as a full turn of
    /// ``arc(center:radius:startAngle:sweep:)`` from angle 0.
    mutating func circle(center: Point, radius: Double) {
        let arc = Arc(center: center, radius: radius, startAngle: 0, sweep: 2 * Double.pi)
        guard arc.isFinite else { return }
        reserveFreeCapacity(6)
        move(to: arc.start)
        arc.appendCubics(endingAt: nil, into: &self)
        close()
    }

    /// Appends a closed rectangle with every corner rounded by `radius`, as
    /// ``roundedRect(_:cornerRadii:style:)`` does.
    mutating func roundedRect(_ rect: Rect, radius: Double, style: CornerStyle = .circular) {
        roundedRect(rect, cornerRadii: CornerRadii(radius), style: style)
    }

    /// Appends a closed rectangle with every corner rounded by the
    /// elliptical `radii`, as ``roundedRect(_:cornerRadii:style:)`` does.
    mutating func roundedRect(_ rect: Rect, radii: Point, style: CornerStyle = .circular) {
        roundedRect(rect, cornerRadii: CornerRadii(radii), style: style)
    }

    /// Appends a closed rounded rectangle. It starts on the right side
    /// (maximum x) and turns towards increasing y, with a line along each
    /// side and a curve at each rounded corner. A negative or NaN radius
    /// counts as zero, and a corner with a zero radius is square: its sides
    /// meet at the corner and it has no curve.
    ///
    /// `.circular` corners have the same segments as CoreGraphics'
    /// `addRoundedRect`: the path starts at the middle of the right side,
    /// each radius is clamped to half its side, as SVG and CoreGraphics do,
    /// and each corner is one quarter-ellipse cubic.
    ///
    /// `.continuous` corners match SwiftUI's `RoundedRectangle` and
    /// `UnevenRoundedRectangle` with that style, to its single-precision
    /// rounding. Each corner is three cubics reaching about 1.53 radii along
    /// each side. A radius larger than its side allows shrinks, keeping its
    /// corner's shape, to the larger of half the side and the side less its
    /// neighbour's radius; where two corners would then overlap, they share
    /// the side in proportion to their radii and are drawn a little tighter.
    /// The path starts halfway along the right side's straight part.
    mutating func roundedRect(_ rect: Rect, cornerRadii: CornerRadii, style: CornerStyle = .circular) {
        switch style {
        case .circular: circularRoundedRect(rect, cornerRadii: cornerRadii)
        case .continuous: continuousRoundedRect(rect, cornerRadii: cornerRadii)
        }
    }
}

extension BezierPath {

    private mutating func circularRoundedRect(_ rect: Rect, cornerRadii: CornerRadii) {
        let x0 = Swift.min(rect.min.x, rect.max.x)
        let x1 = Swift.max(rect.min.x, rect.max.x)
        let y0 = Swift.min(rect.min.y, rect.max.y)
        let y1 = Swift.max(rect.min.y, rect.max.y)
        guard x0.isFinite, x1.isFinite, y0.isFinite, y1.isFinite else { return }
        let halfWidth = (x1 - x0) / 2
        let halfHeight = (y1 - y0) / 2
        func clamp(_ r: Point) -> Point {
            let x = r.x > 0 ? Swift.min(r.x, halfWidth) : 0
            let y = r.y > 0 ? Swift.min(r.y, halfHeight) : 0
            return x > 0 && y > 0 ? Point(x: x, y: y) : .zero
        }
        let k = Arc.quarterHandle
        let a = clamp(cornerRadii.maxXMaxY)
        let b = clamp(cornerRadii.minXMaxY)
        let c = clamp(cornerRadii.minXMinY)
        let d = clamp(cornerRadii.maxXMinY)
        reserveFreeCapacity(10)
        move(to: Point(x: x1, y: (y0 + y1) / 2))
        line(to: Point(x: x1, y: y1 - a.y))
        if a != .zero {
            curve(
                to: Point(x: x1 - a.x, y: y1),
                control1: Point(x: x1, y: y1 - a.y + a.y * k),
                control2: Point(x: x1 - a.x + a.x * k, y: y1)
            )
        }
        line(to: Point(x: x0 + b.x, y: y1))
        if b != .zero {
            curve(
                to: Point(x: x0, y: y1 - b.y),
                control1: Point(x: x0 + b.x - b.x * k, y: y1),
                control2: Point(x: x0, y: y1 - b.y + b.y * k)
            )
        }
        line(to: Point(x: x0, y: y0 + c.y))
        if c != .zero {
            curve(
                to: Point(x: x0 + c.x, y: y0),
                control1: Point(x: x0, y: y0 + c.y - c.y * k),
                control2: Point(x: x0 + c.x - c.x * k, y: y0)
            )
        }
        line(to: Point(x: x1 - d.x, y: y0))
        if d != .zero {
            curve(
                to: Point(x: x1, y: y0 + d.y),
                control1: Point(x: x1 - d.x + d.x * k, y: y0),
                control2: Point(x: x1, y: y0 + d.y - d.y * k)
            )
        }
        close()
    }

    /// The corner of SwiftUI's continuous style, in units of the corner's
    /// radius: distances from the corner along the side the corner starts
    /// on (`along`) and along the side it ends on (`across`). The first and
    /// last cubics are mirror images; their outer three points depend on how
    /// far the corner may reach along that side.
    private enum ContinuousCorner {
        /// How far along each side the corner reaches when there is room.
        static let reach = 1.528665
        /// The ends of the middle cubic, and its controls.
        static let end = (along: 0.631494, across: 0.0749114)
        static let control = (along: 0.372824, across: 0.16906)

        /// The first cubic's start and controls, along the side, for a
        /// corner that may reach `s` radii along it: the full shape at
        /// `reach`, and tighter down to `s = 1`.
        static func outer(_ s: Double) -> (start: Double, control1: Double, control2: Double) {
            let s = Swift.min(Swift.max(s, 1), reach)
            let t = (s - 1) / (reach - 1)
            return (s, 0.96 + (1.08849 - 0.96) * t, 0.82 + (0.868407 - 0.82) * t)
        }
    }

    private mutating func continuousRoundedRect(_ rect: Rect, cornerRadii: CornerRadii) {
        let x0 = Swift.min(rect.min.x, rect.max.x)
        let x1 = Swift.max(rect.min.x, rect.max.x)
        let y0 = Swift.min(rect.min.y, rect.max.y)
        let y1 = Swift.max(rect.min.y, rect.max.y)
        guard x0.isFinite, x1.isFinite, y0.isFinite, y1.isFinite else { return }
        let width = x1 - x0
        let height = y1 - y0
        func valid(_ r: Point) -> Point {
            r.x > 0 && r.y > 0 && r.x.isFinite && r.y.isFinite ? r : .zero
        }
        // In the order drawn: maxX-maxY, minX-maxY, minX-minY, maxX-minY.
        // Corners a and b share the top side (maximum y), b and c the left,
        // c and d the bottom, d and a the right.
        let a0 = valid(cornerRadii.maxXMaxY)
        let b0 = valid(cornerRadii.minXMaxY)
        let c0 = valid(cornerRadii.minXMinY)
        let d0 = valid(cornerRadii.maxXMinY)
        // A radius may take the side less its neighbour's, or half the side
        // if that is more; the corner keeps its shape as it shrinks.
        func clamp(_ r: Point, xNeighbour: Point, yNeighbour: Point) -> Point {
            guard r != .zero else { return .zero }
            let maxX = Swift.max(width - xNeighbour.x, width / 2)
            let maxY = Swift.max(height - yNeighbour.y, height / 2)
            let scale = Swift.min(1, maxX / r.x, maxY / r.y)
            return r * scale
        }
        let a = clamp(a0, xNeighbour: b0, yNeighbour: d0)
        let b = clamp(b0, xNeighbour: a0, yNeighbour: c0)
        let c = clamp(c0, xNeighbour: d0, yNeighbour: b0)
        let d = clamp(d0, xNeighbour: c0, yNeighbour: a0)
        // How many radii each corner reaches along a side it shares with
        // `other`: the full reach if both fit, or the side split between
        // them in proportion to their radii.
        func reach(_ r: Double, _ other: Double, side: Double) -> Double {
            guard r > 0 else { return 0 }
            let full = ContinuousCorner.reach
            return full * (r + other) > side ? side / (r + other) : full
        }
        let aRight = reach(a.y, d.y, side: height), aTop = reach(a.x, b.x, side: width)
        let bTop = reach(b.x, a.x, side: width), bLeft = reach(b.y, c.y, side: height)
        let cLeft = reach(c.y, b.y, side: height), cBottom = reach(c.x, d.x, side: width)
        let dBottom = reach(d.x, c.x, side: width), dRight = reach(d.y, a.y, side: height)

        reserveFreeCapacity(18)
        let rightStart = y0 + d.y * dRight
        let rightEnd = y1 - a.y * aRight
        move(to: Point(x: x1, y: (rightStart + rightEnd) / 2))
        corner(
            at: Point(x: x1, y: y1),
            along: Point(x: 0, y: -1),
            across: Point(x: -1, y: 0),
            radii: (a.y, a.x),
            reach: (aRight, aTop)
        )
        corner(
            at: Point(x: x0, y: y1),
            along: Point(x: 1, y: 0),
            across: Point(x: 0, y: -1),
            radii: (b.x, b.y),
            reach: (bTop, bLeft)
        )
        corner(
            at: Point(x: x0, y: y0),
            along: Point(x: 0, y: 1),
            across: Point(x: 1, y: 0),
            radii: (c.y, c.x),
            reach: (cLeft, cBottom)
        )
        corner(
            at: Point(x: x1, y: y0),
            along: Point(x: -1, y: 0),
            across: Point(x: 0, y: 1),
            radii: (d.x, d.y),
            reach: (dBottom, dRight)
        )
        close()
    }

    /// A line along the incoming side to where the corner at `k` starts,
    /// then its three cubics. `along` points from `k` back up the incoming
    /// side and `across` from `k` along the outgoing one; `radii` and
    /// `reach` are the corner's radius and reach on each of those sides. A
    /// square corner is a line to `k`.
    private mutating func corner(
        at k: Point,
        along: Point,
        across: Point,
        radii: (along: Double, across: Double),
        reach: (along: Double, across: Double)
    ) {
        guard radii.along > 0, radii.across > 0 else {
            line(to: k)
            return
        }
        func p(_ u: Double, _ v: Double) -> Point {
            k + along * (u * radii.along) + across * (v * radii.across)
        }
        typealias C = ContinuousCorner
        let first = C.outer(reach.along)
        let last = C.outer(reach.across)
        line(to: p(first.start, 0))
        curve(to: p(C.end.along, C.end.across), control1: p(first.control1, 0), control2: p(first.control2, 0))
        curve(
            to: p(C.end.across, C.end.along),
            control1: p(C.control.along, C.control.across),
            control2: p(C.control.across, C.control.along)
        )
        curve(to: p(0, last.start), control1: p(0, last.control2), control2: p(0, last.control1))
    }
}

extension BezierPath {

    /// The end of the last segment, or for a closed subpath its start; `nil`
    /// for an empty path.
    var currentPoint: Point? {
        let segments = self.segments
        var i = segments.count - 1
        guard i >= 0 else { return nil }
        if let point = segments[i].endPoint { return point }
        // Closed: the start of the subpath it closes.
        i -= 1
        while i >= 0 {
            if case let .move(to: point) = segments[i] { return point }
            i -= 1
        }
        return nil
    }

    /// Makes room for `n` more segments in one allocation, at least doubling
    /// the capacity so that many small additions stay linear.
    mutating func reserveFreeCapacity(_ n: Int) {
        guard storage.freeCapacity < n else { return }
        storage.reserveCapacity(Swift.max(storage.count + n, 2 * storage.capacity))
    }

    /// Whether the path ends in a subpath that a line could continue.
    var hasOpenSubpath: Bool {
        let segments = self.segments
        guard segments.count > 0 else { return false }
        if case .close = segments[segments.count - 1] { return false }
        return true
    }
}

extension BezierPath.Segment {
    var endPoint: Point? {
        switch self {
        case let .move(to: p), let .line(to: p), let .quadCurve(to: p, control: _),
            let .curve(to: p, control1: _, control2: _):
            return p
        case .close:
            return nil
        }
    }
}

extension Point {
    var isFinite: Bool { x.isFinite && y.isFinite }
}

/// An ellipse's centre, radii and axis direction, mapping directions on the
/// unit circle onto it.
struct ArcFrame {
    let center: Point
    let radii: Point
    let axis: Point

    @inline(__always)
    func map(_ u: Point) -> Point {
        let x = radii.x * u.x
        let y = radii.y * u.y
        return center + Point(x: axis.x * x - axis.y * y, y: axis.y * x + axis.x * y)
    }

    /// The cubic from direction `u0` to `u1`, with control points `handle`
    /// along the tangents (negative for a clockwise piece), mapped onto the
    /// ellipse. Every arc piece, the stroker's included, is made here.
    @inline(__always)
    func cubic(from u0: Point, to u1: Point, handle: Double) -> BezierCurve {
        let c1 = Point(x: u0.x - u0.y * handle, y: u0.y + u0.x * handle)
        let c2 = Point(x: u1.x + u1.y * handle, y: u1.y - u1.x * handle)
        return BezierCurve(from: map(u0), control1: map(c1), control2: map(c2), to: map(u1))
    }
}
