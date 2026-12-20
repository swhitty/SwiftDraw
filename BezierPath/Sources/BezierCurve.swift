//
//  BezierCurve.swift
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

/// One drawing segment of a path with its start point made explicit.
///
/// Every curve is held in cubic form, so one set of maths serves all three
/// orders. Lines and quadratics have exact cubic forms (degree elevation), and
/// `order` records what the curve really is so results convert back to the
/// same kind of segment. A line's control points sit at ⅓ and ⅔ along it,
/// which keeps its parameter uniform: `point(at: 0.5)` is its midpoint.
package struct BezierCurve: Hashable, Sendable, BitwiseCopyable {

    package enum Order: UInt8, Hashable, Sendable, BitwiseCopyable {
        case line = 1
        case quadratic = 2
        case cubic = 3
    }

    package let order: Order
    package let from: Point
    package let control1: Point
    package let control2: Point
    package let to: Point

    @inlinable
    package init(from: Point, control1: Point, control2: Point, to: Point) {
        self.order = .cubic
        self.from = from
        self.control1 = control1
        self.control2 = control2
        self.to = to
    }

    @inlinable
    package init(from: Point, control: Point, to: Point) {
        self.order = .quadratic
        self.from = from
        self.control1 = from + (control - from) * (2.0 / 3.0)
        self.control2 = to + (control - to) * (2.0 / 3.0)
        self.to = to
    }

    @inlinable
    package init(from: Point, to: Point) {
        self.order = .line
        self.from = from
        self.control1 = from.interpolated(to: to, at: 1.0 / 3.0)
        self.control2 = from.interpolated(to: to, at: 2.0 / 3.0)
        self.to = to
    }

    /// Unchecked: the caller guarantees the points match `order`.
    @usableFromInline
    init(order: Order, from: Point, control1: Point, control2: Point, to: Point) {
        self.order = order
        self.from = from
        self.control1 = control1
        self.control2 = control2
        self.to = to
    }

    /// The control point of a quadratic, recovered from its cubic form.
    package var quadraticControl: Point {
        // Each cubic control gives the quadratic control; averaging halves the rounding.
        let a = from + (control1 - from) * 1.5
        let b = to + (control2 - to) * 1.5
        return (a + b) * 0.5
    }

    /// The segment that draws this curve from its start point.
    package var segment: BezierPath.Segment {
        switch order {
        case .line: .line(to: to)
        case .quadratic: .quadCurve(to: to, control: quadraticControl)
        case .cubic: .curve(to: to, control1: control1, control2: control2)
        }
    }

    /// True when every defining point is the same, so the curve draws nothing.
    package var isPoint: Bool {
        from == to && control1 == from && control2 == from
    }
}

// MARK: - Evaluation

package extension BezierCurve {

    @inlinable
    func point(at t: Double) -> Point {
        if t == 0 { return from }
        if t == 1 { return to }
        let mt = 1 - t
        let a = mt * mt * mt
        let b = 3 * mt * mt * t
        let c = 3 * mt * t * t
        let d = t * t * t
        return Point(
            x: a * from.x + b * control1.x + c * control2.x + d * to.x,
            y: a * from.y + b * control1.y + c * control2.y + d * to.y
        )
    }

    /// The first derivative, B′(t).
    @inlinable
    func derivative(at t: Double) -> Point {
        let mt = 1 - t
        let d0 = control1 - from
        let d1 = control2 - control1
        let d2 = to - control2
        return (d0 * (mt * mt) + d1 * (2 * mt * t) + d2 * (t * t)) * 3
    }

    /// The second derivative, B″(t).
    @inlinable
    func secondDerivative(at t: Double) -> Point {
        let a = control2 - control1 * 2 + from
        let b = to - control2 * 2 + control1
        return (a * (1 - t) + b * t) * 6
    }

    /// The unit direction of travel at `t`.
    ///
    /// Where the derivative vanishes, as at an end whose control point
    /// coincides with it, the direction comes from the next term that
    /// doesn't, so it is still the way the curve leaves or arrives.
    func tangent(at t: Double) -> Point {
        tangent(at: t, scale: tangentScale)
    }

    /// The size against which `tangent(at:)` judges B′ too small to trust.
    var tangentScale: Double {
        max4(from.distance(to: to), control1.distance(to: from), control2.distance(to: to), 1e-300)
    }

    /// As `tangent(at:)`, with `tangentScale` already worked out.
    func tangent(at t: Double, scale: Double) -> Point {
        let d = derivative(at: t)
        if d.length > 1e-12 * scale {
            return d.normalized
        }
        // Near t, B′(t + h) ≈ h·B″(t): leaving t the curve moves along B″,
        // and arriving at the end (h < 0) it moves along −B″.
        let dd = secondDerivative(at: t)
        if dd.length > 1e-12 * scale {
            return (t >= 1 ? -dd : dd).normalized
        }
        // B‴ is constant: the cusp of a cubic whose B′ and B″ both vanish.
        let ddd = (to - control2 * 3 + control1 * 3 - from)
        if ddd.length > 0 {
            return ddd.normalized
        }
        return (to - from).normalized
    }

    /// The unit normal at `t`: the tangent turned 90° (`(-y, x)`). In a y-down
    /// coordinate system, like SVG or a flipped CoreGraphics context, it points
    /// to the right of the direction of travel.
    func normal(at t: Double) -> Point {
        tangent(at: t).perpendicular
    }

    /// Signed curvature at `t`, 1/radius. Zero for a straight line.
    func curvature(at t: Double) -> Double {
        let d = derivative(at: t)
        let length = d.length
        guard length > 0 else { return 0 }
        return d.cross(secondDerivative(at: t)) / (length * length * length)
    }
}

// MARK: - Splitting

package extension BezierCurve {

    /// The two parts of the curve either side of `t`, of the same order.
    func split(at t: Double) -> (BezierCurve, BezierCurve) {
        let mid = point(at: t)
        switch order {
        case .line:
            return (BezierCurve(from: from, to: mid), BezierCurve(from: mid, to: to))
        case .quadratic:
            let q = quadraticControl
            let a = from.interpolated(to: q, at: t)
            let b = q.interpolated(to: to, at: t)
            return (BezierCurve(from: from, control: a, to: mid), BezierCurve(from: mid, control: b, to: to))
        case .cubic:
            let ab = from.interpolated(to: control1, at: t)
            let bc = control1.interpolated(to: control2, at: t)
            let cd = control2.interpolated(to: to, at: t)
            let abc = ab.interpolated(to: bc, at: t)
            let bcd = bc.interpolated(to: cd, at: t)
            return (
                BezierCurve(from: from, control1: ab, control2: abc, to: mid),
                BezierCurve(from: mid, control1: bcd, control2: cd, to: to)
            )
        }
    }

    /// The part of the curve from `t0` to `t1`, of the same order. When
    /// `t0 > t1` the result runs backwards.
    ///
    /// Uses the curve's blossom, so the piece is computed directly rather than
    /// by splitting twice, which would compound rounding.
    func split(from t0: Double, to t1: Double) -> BezierCurve {
        if t0 == 0 && t1 == 1 { return self }
        if t0 == 1 && t1 == 0 { return reversed() }
        let start = point(at: t0)
        let end = point(at: t1)
        switch order {
        case .line:
            return BezierCurve(from: start, to: end)
        case .quadratic:
            // Quadratic blossom f(t0, t1).
            let q = quadraticControl
            let a = from.interpolated(to: q, at: t0)
            let b = q.interpolated(to: to, at: t0)
            return BezierCurve(from: start, control: a.interpolated(to: b, at: t1), to: end)
        case .cubic:
            return BezierCurve(
                from: start,
                control1: blossom(t0, t0, t1),
                control2: blossom(t0, t1, t1),
                to: end
            )
        }
    }

    /// The part from `t0` to `t1`, `t0 < t1`, with its ends already known:
    /// only the control points are worked out.
    @inline(__always)
    func split(from t0: Double, to t1: Double, start: Point, end: Point) -> BezierCurve {
        switch order {
        case .line:
            return BezierCurve(from: start, to: end)
        case .quadratic:
            let q = quadraticControl
            let a = from.interpolated(to: q, at: t0)
            let b = q.interpolated(to: to, at: t0)
            return BezierCurve(from: start, control: a.interpolated(to: b, at: t1), to: end)
        case .cubic:
            // The blossoms f(t0, t0, t1) and f(t0, t1, t1), sharing their
            // first level at t0.
            let p01 = from.interpolated(to: control1, at: t0)
            let p12 = control1.interpolated(to: control2, at: t0)
            let p23 = control2.interpolated(to: to, at: t0)
            let c1 = p01.interpolated(to: p12, at: t0).interpolated(to: p12.interpolated(to: p23, at: t0), at: t1)
            let c2 = p01.interpolated(to: p12, at: t1).interpolated(to: p12.interpolated(to: p23, at: t1), at: t1)
            return BezierCurve(from: start, control1: c1, control2: c2, to: end)
        }
    }

    /// The curve traversed from end to start.
    func reversed() -> BezierCurve {
        BezierCurve(order: order, from: to, control1: control2, control2: control1, to: from)
    }

    /// The curve with every point transformed. Affine maps keep Bézier curves exact.
    func applying(_ transform: AffineTransform) -> BezierCurve {
        BezierCurve(
            order: order,
            from: from.applying(transform),
            control1: control1.applying(transform),
            control2: control2.applying(transform),
            to: to.applying(transform)
        )
    }

    /// The polar form of the cubic: de Casteljau with a different parameter
    /// at each level. `blossom(t, t, t)` is `point(at: t)`.
    private func blossom(_ a: Double, _ b: Double, _ c: Double) -> Point {
        let p01 = from.interpolated(to: control1, at: a)
        let p12 = control1.interpolated(to: control2, at: a)
        let p23 = control2.interpolated(to: to, at: a)
        let p012 = p01.interpolated(to: p12, at: b)
        let p123 = p12.interpolated(to: p23, at: b)
        return p012.interpolated(to: p123, at: c)
    }
}

// MARK: - Measuring

package extension BezierCurve {

    /// The smallest rectangle containing the curve.
    var bounds: Rect {
        let (min, max) = BezierPath.cubicBounds(from: from, control1, control2, to: to)
        return Rect(min: min, max: max)
    }

    /// Arc length, to within roughly `accuracy` times the length of the
    /// control polygon.
    func length(accuracy: Double = 1e-8) -> Double {
        if order == .line {
            return from.distance(to: to)
        }
        let polygon = from.distance(to: control1) + control1.distance(to: control2) + control2.distance(to: to)
        guard polygon > 0 else { return 0 }
        let speed = SpeedPolynomial(self)
        return speed.length(0, 1, tolerance: max(accuracy * polygon, 1e-300))
    }

    /// The parameter where the arc length from the start reaches `distance`,
    /// clamped to 0...1.
    func parameter(atLength distance: Double, accuracy: Double = 1e-8) -> Double {
        ArcLength(self, accuracy: accuracy).parameter(advancing: distance, from: 0)
    }
}

/// Arc length along one curve, for walking it by distance: the speed
/// polynomial and total worked out once.
struct ArcLength: Sendable {
    let curve: BezierCurve
    let speed: SpeedPolynomial
    let tolerance: Double
    let total: Double
    let stops: (Double, Double, Double)

    init(_ curve: BezierCurve, accuracy: Double = 1e-8) {
        self.init(curve, accuracy: accuracy, total: nil)
    }

    /// With `total` already measured, as `ArcTable` does.
    init(_ curve: BezierCurve, accuracy: Double, total known: Double?) {
        self.curve = curve
        speed = SpeedPolynomial(curve)
        stops = curve.order == .line ? (2, 2, 2) : speed.sortedStops
        let polygon =
            curve.from.distance(to: curve.control1) + curve.control1.distance(to: curve.control2)
            + curve.control2.distance(to: curve.to)
        tolerance = max(accuracy * polygon, 1e-300)
        if curve.order == .line {
            total = curve.from.distance(to: curve.to)
        } else if let known {
            total = known
        } else {
            total = polygon > 0 ? speed.length(0, 1, tolerance: tolerance, stops: stops) : 0
        }
    }

    /// The parameter `distance` further along than `t`, clamped to 1.
    func parameter(advancing distance: Double, from t: Double) -> Double {
        advance(distance, from: t).t
    }

    /// The parameter `distance` further along than `t`, clamped to 1, and
    /// the length from `t` to it as measured, within `tolerance` of
    /// `distance` unless clamped.
    func advance(_ distance: Double, from t: Double) -> (t: Double, length: Double) {
        guard distance > 0, total > 0 else { return (t, 0) }
        if curve.order == .line {
            let u = min(t + distance / total, 1)
            return (u, (u - t) * total)
        }
        // Newton on s(u) − distance, kept inside a shrinking bracket, each
        // step measuring only the stretch since the last.
        var low = t
        var high = 1.0
        let rate = speed.speed(t)
        var u = rate > 0 ? t + distance / rate : t + distance / total
        if !(u > low && u < high) { u = min(t + distance / total, 1) }
        var s = speed.length(t, u, tolerance: tolerance, stops: stops)
        for _ in 0..<60 {
            let error = s - distance
            if abs(error) <= tolerance { break }
            if error > 0 { high = u } else { low = u }
            if error < 0 && u >= 1 { return (1, s) }
            let rate = speed.speed(u)
            var next = rate > 0 ? u - error / rate : (low + high) / 2
            if !(next > low && next < high) { next = (low + high) / 2 }
            s += next > u ? correction(u, next) : -correction(next, u)
            u = next
        }
        return (u, s)
    }

    /// The length of the short stretch a Newton step moves: one Gauss rule
    /// is ample unless it is long or crosses a stop.
    private func correction(_ a: Double, _ b: Double) -> Double {
        let crossesStop = (stops.0 > a && stops.0 < b) || (stops.1 > a && stops.1 < b) || (stops.2 > a && stops.2 < b)
        if b - a < 0.05 && !crossesStop { return speed.gaussLength(a, b) }
        return speed.length(a, b, tolerance: tolerance, stops: stops)
    }
}

/// A curve's arc length integrated once, keeping the stretches adaptive
/// quadrature settled on, so that finding many points in order along it
/// costs a short Newton solve within one stretch each rather than a fresh
/// integration.
struct ArcTable {
    private(set) var arc: ArcLength
    /// Where each stretch ends, and the length up to there.
    private var ends: FixedArray<Double>
    private var lengths: FixedArray<Double>
    /// The speed where each stretch ends, and at the curve's start.
    private var speeds: FixedArray<Double>
    private var startSpeed = 0.0
    /// Likewise 1/v and v′/v³, from the speed v and its slope v′ in the
    /// parameter, as the first guess wants them, and 1/span for each
    /// stretch: worked out while building, off the lookups' critical path.
    private var inverseSpeeds: FixedArray<Double>
    private var bends: FixedArray<Double>
    private var inverseSpans: FixedArray<Double>
    private var startInverseSpeed = 0.0
    private var startBend = 0.0
    /// How many stretches, or -1 when there were too many to keep.
    private var count = 0
    /// The stretch the last lookup ended in.
    private var cursor = 0
    /// Where the last lookup ended, for the fallback.
    private var lastT = 0.0
    private var lastLength = 0.0
    private(set) var total: Double

    /// An empty table, for `measure(_:accuracy:)` to fill: one table
    /// measuring curve after curve is spared clearing its storage for each.
    init() {
        arc = ArcLength(BezierCurve(from: .zero, to: .zero), accuracy: 1e-8, total: 0)
        ends = FixedArray(count: 32, repeating: 0)
        lengths = FixedArray(count: 32, repeating: 0)
        speeds = FixedArray(count: 32, repeating: 0)
        inverseSpeeds = FixedArray(count: 32, repeating: 0)
        bends = FixedArray(count: 32, repeating: 0)
        inverseSpans = FixedArray(count: 32, repeating: 0)
        total = 0
    }

    init(_ curve: BezierCurve, accuracy: Double = 1e-8) {
        self.init()
        measure(curve, accuracy: accuracy)
    }

    /// Measures `curve`, replacing whatever the table held.
    mutating func measure(_ curve: BezierCurve, accuracy: Double = 1e-8) {
        // The total comes from the stretches, measured once.
        arc = ArcLength(curve, accuracy: accuracy, total: 0)
        total = 0
        count = 0
        cursor = 0
        lastT = 0
        lastLength = 0
        startSpeed = 0
        startInverseSpeed = 0
        startBend = 0
        if curve.order == .line {
            total = curve.from.distance(to: curve.to)
            return
        }
        guard arc.tolerance > 1e-300 else { return }
        var sum = 0.0
        var start = 0.0
        startSpeed = arc.speed.speed(0)
        (startInverseSpeed, startBend) = Self.inverse(startSpeed, slope: arc.speed.slope(0, speed: startSpeed))
        let stops = arc.stops
        for k in 0..<4 {
            let end = k == 0 ? stops.0 : k == 1 ? stops.1 : k == 2 ? stops.2 : 1
            guard end > start && end <= 1 else { continue }
            let whole = arc.speed.gaussLength(start, end)
            let nearStop = k < 3 || start > 0
            guard
                collect(
                    start,
                    end,
                    whole,
                    arc.tolerance,
                    depth: 0,
                    minDepth: nearStop ? SpeedPolynomial.stopDepth : 0,
                    sum: &sum
                )
            else {
                // Too many stretches to keep: measure afresh each time.
                count = -1
                arc = ArcLength(curve, accuracy: accuracy)
                total = arc.total
                return
            }
            start = end
        }
        total = sum
    }

    /// Adaptive quadrature as `SpeedPolynomial.adaptiveLength`, keeping
    /// each settled stretch; false if there are too many.
    private mutating func collect(
        _ a: Double,
        _ b: Double,
        _ whole: Double,
        _ tolerance: Double,
        depth: Int,
        minDepth: Int,
        sum: inout Double
    ) -> Bool {
        let m = (a + b) / 2
        let left = arc.speed.gaussLength(a, m)
        let right = arc.speed.gaussLength(m, b)
        if depth >= 24 || (depth >= minDepth && abs(left + right - whole) <= tolerance) {
            guard count + 2 <= 32 else { return false }
            sum += left
            ends[count] = m
            lengths[count] = sum
            let vm = arc.speed.speed(m)
            let vb = arc.speed.speed(b)
            speeds[count] = vm
            (inverseSpeeds[count], bends[count]) = Self.inverse(vm, slope: arc.speed.slope(m, speed: vm))
            inverseSpans[count] = left > 0 ? 1 / left : 0
            sum += right
            ends[count + 1] = b
            lengths[count + 1] = sum
            speeds[count + 1] = vb
            (inverseSpeeds[count + 1], bends[count + 1]) = Self.inverse(vb, slope: arc.speed.slope(b, speed: vb))
            inverseSpans[count + 1] = right > 0 ? 1 / right : 0
            count += 2
            return true
        }
        return collect(a, m, left, tolerance / 2, depth: depth + 1, minDepth: minDepth, sum: &sum)
            && collect(m, b, right, tolerance / 2, depth: depth + 1, minDepth: minDepth, sum: &sum)
    }

    /// 1/v and v′/v³ for speed v and slope v′; zeros where v is.
    @inline(__always)
    private static func inverse(_ speed: Double, slope: Double) -> (Double, Double) {
        guard speed > 0 else { return (0, 0) }
        let r = 1 / speed
        return (r, slope * r * r * r)
    }

    /// The parameter `target` along the curve from its start. Lookups must
    /// come in increasing order.
    mutating func parameter(atLength target: Double) -> Double {
        guard target > 0, total > 0 else { return 0 }
        guard target < total else { return 1 }
        if arc.curve.order == .line { return target / total }
        if count < 0 {
            // Carrying the length actually reached, not the one asked for,
            // keeps each lookup's error from adding to the next.
            let (t, length) = arc.advance(target - lastLength, from: lastT)
            lastT = t
            lastLength += length
            return t
        }
        while cursor < count - 1 && lengths[cursor] < target { cursor += 1 }
        let a = cursor == 0 ? 0 : ends[cursor - 1]
        let base = cursor == 0 ? 0 : lengths[cursor - 1]
        let b = ends[cursor]
        let span = lengths[cursor] - base
        let want = target - base
        guard span > 0, want > 0 else { return a }
        guard want < span else { return b }
        // Newton on the length from the stretch's start, which one Gauss
        // rule measures well inside a settled stretch, kept in a bracket.
        var low = a
        var high = b
        let va = cursor == 0 ? startSpeed : speeds[cursor - 1]
        let vb = speeds[cursor]
        let x = want * inverseSpans[cursor]
        var u = a + (b - a) * x
        let ra = cursor == 0 ? startInverseSpeed : inverseSpeeds[cursor - 1]
        let rb = inverseSpeeds[cursor]
        if ra > 0 && rb > 0 {
            // The first guess inverts the stretch as a quintic Hermite in
            // length, from the parameter's first and second derivatives in
            // length at either end, 1/v and −v′/v³, scaled to the span.
            let ma = span * ra
            let mb = span * rb
            let qa = -span * span * (cursor == 0 ? startBend : bends[cursor - 1])
            let qb = -span * span * bends[cursor]
            let x2 = x * x
            let x3 = x2 * x
            let x4 = x3 * x
            let x5 = x4 * x
            let h0 = 1 - 10 * x3 + 15 * x4 - 6 * x5
            let h1 = x - 6 * x3 + 8 * x4 - 3 * x5
            let h2 = 0.5 * (x2 - 3 * x3 + 3 * x4 - x5)
            let h3 = 0.5 * (x3 - 2 * x4 + x5)
            let h4 = -4 * x3 + 7 * x4 - 3 * x5
            let guess = a * h0 + ma * h1 + qa * h2 + qb * h3 + mb * h4 + b * (1 - h0)
            if guess > a && guess < b { u = guess }
        }
        for _ in 0..<30 {
            let error = arc.speed.gaussLength(a, u) - want
            if abs(error) <= arc.tolerance * 0.1 { break }
            if error > 0 { high = u } else { low = u }
            let rate = arc.speed.speed(u)
            var next = rate > 0 ? u - error / rate : (low + high) / 2
            if !(next > low && next < high) {
                next = (low + high) / 2
            } else {
                // A Newton step leaves an error of about ½·s″·step², and s″
                // is the speed's slope, which the speeds known across the
                // stretch bound well inside a settled one; with a margin of
                // four, skip measuring again when that is within tolerance:
                // 2·max(|v − va|/(u − a), |vb − v|/(b − u))·step², without
                // dividing.
                let step = next - u
                let allowed = arc.tolerance * 0.1
                let square = 2 * step * step
                if square * abs(rate - va) <= allowed * (u - a) && square * abs(vb - rate) <= allowed * (b - u) {
                    return next
                }
            }
            if next == u { break }
            u = next
        }
        return u
    }
}

/// |B′(t)|² as a quartic in t, so the speed at each quadrature node costs
/// four multiply-adds and a square root.
///
/// With B′(t)/3 = A·t² + 2B·t + C:
/// |B′|²/9 = A·A t⁴ + 4A·B t³ + (4B·B + 2A·C) t² + 4B·C t + C·C
struct SpeedPolynomial: Sendable {
    let c4, c3, c2, c1, c0: Double
    /// Whether the speed might come close to stopping inside the curve, as
    /// `stops` judges it: not when the hodograph's control vectors all lie
    /// within 90° of each other, nor when their triangle keeps clear of the
    /// origin, as B′ is a blend of them.
    let mayStop: Bool

    init(_ curve: BezierCurve) {
        let h0 = curve.control1 - curve.from
        let h1 = curve.control2 - curve.control1
        let h2 = curve.to - curve.control2
        mayStop = !(h0.dot(h1) >= 0 && h1.dot(h2) >= 0 && h0.dot(h2) >= 0) && Self.nearOrigin(h0, h1, h2)
        let a = curve.to - curve.control2 * 3 + curve.control1 * 3 - curve.from
        let b = curve.control2 - curve.control1 * 2 + curve.from
        let c = curve.control1 - curve.from
        c4 = a.dot(a)
        c3 = 4 * a.dot(b)
        c2 = 4 * b.dot(b) + 2 * a.dot(c)
        c1 = 4 * b.dot(c)
        c0 = c.dot(c)
    }

    /// Whether the triangle `h0 h1 h2`, which holds B′/3 everywhere on the
    /// curve, comes near enough the origin for `stops` to find one: within
    /// the root of 1e-4 times the largest of |B′/3|² at 0, ½ and 1, the
    /// scale `stops` measures against, with a little room for rounding.
    /// Cheaper than solving for the stops, which it rules out for many
    /// curves that loop or turn back.
    private static func nearOrigin(_ h0: Point, _ h1: Point, _ h2: Point) -> Bool {
        let mid = (h0 + h1 * 2 + h2) * 0.25
        let scale = max(max(h0.lengthSquared, h2.lengthSquared), max(mid.lengthSquared, 1e-300))
        let limit = 1.01e-4 * scale
        // The origin inside, or on an edge.
        let e0 = h0.cross(h1), e1 = h1.cross(h2), e2 = h2.cross(h0)
        if (e0 >= 0 && e1 >= 0 && e2 >= 0) || (e0 <= 0 && e1 <= 0 && e2 <= 0) { return true }
        return closest(h0, h1) <= limit || closest(h1, h2) <= limit || closest(h2, h0) <= limit
    }

    /// The squared distance from the origin to the segment from `p` to `q`.
    @inline(__always)
    private static func closest(_ p: Point, _ q: Point) -> Double {
        let d = q - p
        let length = d.lengthSquared
        guard length > 0 else { return p.lengthSquared }
        let t = min(max(-p.dot(d) / length, 0), 1)
        return (p + d * t).lengthSquared
    }

    /// The speed's rate of change at `t`, where it is `speed`.
    @inline(__always)
    func slope(_ t: Double, speed: Double) -> Double {
        guard speed > 0 else { return 0 }
        let derivative = ((4 * c4 * t + 3 * c3) * t + 2 * c2) * t + c1
        // speed = 3√q, so speed′ = 3q′/(2√q) = 9q′/(2·speed).
        return 4.5 * derivative / speed
    }

    @inline(__always)
    func speed(_ t: Double) -> Double {
        let value = (((c4 * t + c3) * t + c2) * t + c1) * t + c0
        // Not `max(0, value)`, which doesn't always inline.
        return value > 0 ? 3 * value.squareRoot() : 0
    }

    /// Arc length over `a...b`, integrated separately either side of any
    /// near-stop, where the speed has a kink that quadrature can mistake
    /// for converged.
    func length(_ a: Double, _ b: Double, tolerance: Double) -> Double {
        guard b > a else { return 0 }
        guard mayStop else { return adaptiveLength(a, b, gaussLength(a, b), tolerance, depth: 0) }
        return length(a, b, tolerance: tolerance, stops: sortedStops)
    }

    /// As `length(_:_:tolerance:)`, with the stops already found.
    func length(_ a: Double, _ b: Double, tolerance: Double, stops: (Double, Double, Double)) -> Double {
        guard b > a else { return 0 }
        var total = 0.0
        var start = a
        for k in 0..<3 {
            let end = k == 0 ? stops.0 : k == 1 ? stops.1 : stops.2
            guard end > a && end < b else { continue }
            total += adaptiveLength(start, end, gaussLength(start, end), tolerance, depth: 0, minDepth: Self.stopDepth)
            start = end
        }
        let afterStop = start > a
        return total
            + adaptiveLength(
                start,
                b,
                gaussLength(start, b),
                tolerance,
                depth: 0,
                minDepth: afterStop ? Self.stopDepth : 0
            )
    }

    /// The stops in order, padded with 2s: none at all when the speed
    /// can't stop.
    var sortedStops: (Double, Double, Double) {
        guard mayStop else { return (2, 2, 2) }
        let roots = stops
        var result: (Double, Double, Double) = (2, 2, 2)
        if roots.count > 0 { result.0 = roots[0] }
        if roots.count > 1 { result.1 = roots[1] }
        if roots.count > 2 { result.2 = roots[2] }
        if result.0 > result.1 { swap(&result.0, &result.1) }
        if result.1 > result.2 { swap(&result.1, &result.2) }
        if result.0 > result.1 { swap(&result.0, &result.1) }
        return result
    }

    /// Parameters where the speed comes close to stopping: minima of |B′|²
    /// far below its size elsewhere.
    var stops: Roots {
        let candidates = Polynomial.cubicRoots(4 * c4, 3 * c3, 2 * c2, c1)
        var result = Roots()
        // Two-argument `max`: the variadic one builds an array.
        let scale = max(max(value(0), value(1)), max(value(0.5), 1e-300))
        for k in 0..<candidates.count {
            let t = candidates[k]
            if t > 0 && t < 1 && value(t) <= 1e-4 * scale { result.appendIfUnit(t) }
        }
        return result
    }

    @inline(__always)
    private func value(_ t: Double) -> Double {
        (((c4 * t + c3) * t + c2) * t + c1) * t + c0
    }

    /// 8-point Gauss–Legendre quadrature of the speed over `a...b`.
    func gaussLength(_ a: Double, _ b: Double) -> Double {
        let half = (b - a) / 2
        let mid = (a + b) / 2
        var sum = 0.0
        for i in 0..<4 {
            let (x, w) = GaussLegendre8.node(i)
            sum += w * (speed(mid - half * x) + speed(mid + half * x))
        }
        return sum * half
    }

    /// How many times a stretch beside a stop is halved before its halves
    /// may be taken as agreeing: there the speed turns sharply, and one
    /// Gauss rule on the stretch can match its halves while both are off.
    static let stopDepth = 1

    func adaptiveLength(
        _ a: Double,
        _ b: Double,
        _ whole: Double,
        _ tolerance: Double,
        depth: Int,
        minDepth: Int = 0
    ) -> Double {
        let m = (a + b) / 2
        let left = gaussLength(a, m)
        let right = gaussLength(m, b)
        if depth >= 24 || (depth >= minDepth && abs(left + right - whole) <= tolerance) {
            return left + right
        }
        return adaptiveLength(a, m, left, tolerance / 2, depth: depth + 1, minDepth: minDepth)
            + adaptiveLength(m, b, right, tolerance / 2, depth: depth + 1, minDepth: minDepth)
    }
}

/// Nodes and weights of 8-point Gauss–Legendre quadrature on -1...1, one of
/// each symmetric pair.
enum GaussLegendre8 {
    static func node(_ i: Int) -> (x: Double, weight: Double) {
        switch i {
        case 0: (0.1834346424956498, 0.3626837833783620)
        case 1: (0.5255324099163290, 0.3137066458778873)
        case 2: (0.7966664774136267, 0.2223810344533745)
        default: (0.9602898564975363, 0.1012285362903763)
        }
    }
}

// MARK: - Nearest point

/// The point on a curve closest to a query point.
package struct Projection: Hashable, Sendable, BitwiseCopyable {
    package var point: Point
    package var t: Double
    package var distance: Double

    package init(point: Point, t: Double, distance: Double) {
        self.point = point
        self.t = t
        self.distance = distance
    }
}

package extension BezierCurve {

    /// The closest point on the curve to `point`.
    ///
    /// Samples the curve to find each dip in distance, then refines each dip
    /// with Newton's method on (B(t) − P)·B′(t) = 0. Both ends are always
    /// candidates.
    func project(_ point: Point) -> Projection {
        if order == .line {
            let d = to - from
            let lengthSquared = d.lengthSquared
            let t = lengthSquared > 0 ? min(1, max(0, (point - from).dot(d) / lengthSquared)) : 0
            let p = self.point(at: t)
            return Projection(point: p, t: t, distance: p.distance(to: point))
        }

        return project(point, within: .infinity) ?? Projection(point: from, t: 0, distance: from.distance(to: point))
    }

    /// The closest point, or nil when the curve certainly comes no closer
    /// than `limit` (a squared distance): then it skips the refinement.
    func project(_ point: Point, within limit: Double) -> Projection? {
        if order == .line {
            let projection = project(point)
            return projection.distance * projection.distance <= limit ? projection : nil
        }
        // Squared distances at 17 samples, ends included. Every sample that
        // is no farther than its neighbours brackets a local minimum.
        let samples = 16
        let step = 1 / Double(samples)
        var points = FixedArray<Point>(count: 17, repeating: .zero)
        var distances = FixedArray<Double>(count: 17, repeating: 0)
        for i in 0...samples {
            points[i] = self.point(at: Double(i) * step)
            distances[i] = (points[i] - point).lengthSquared
        }
        // The curve strays from the polyline through the samples by at
        // most step²/8 times its largest second derivative, so a bracket
        // whose polyline stays farther than that from `limit` is skipped.
        let d1 = control2 - control1 * 2 + from
        let d2 = to - control2 * 2 + control1
        let bend = 6 * max(d1.length, d2.length) * step * step / 8
        let reach = limit.squareRoot() + bend

        var best: Projection?
        for i in 0...samples {
            let before = i > 0 ? distances[i - 1] : Double.infinity
            let after = i < samples ? distances[i + 1] : Double.infinity
            guard distances[i] <= before && distances[i] <= after else { continue }
            if limit.isFinite {
                let near = min(
                    i > 0 ? Self.squaredDistance(point, points[i - 1], points[i]) : .infinity,
                    i < samples ? Self.squaredDistance(point, points[i], points[i + 1]) : .infinity
                )
                guard near <= reach * reach else { continue }
            }
            let low = max(0, Double(i - 1) * step)
            let high = min(1, Double(i + 1) * step)
            let refined = refineProjection(of: point, low: low, high: high)
            if refined.distance < (best?.distance ?? .infinity) { best = refined }
        }
        guard let best, best.distance * best.distance <= limit else { return nil }
        return best
    }

    /// The squared distance from `p` to the segment from `a` to `b`.
    @inline(__always)
    private static func squaredDistance(_ p: Point, _ a: Point, _ b: Point) -> Double {
        let d = b - a
        let lengthSquared = d.lengthSquared
        let t = lengthSquared > 0 ? min(1, max(0, (p - a).dot(d) / lengthSquared)) : 0
        return (a + d * t - p).lengthSquared
    }

    /// The nearest point within `low...high`, which holds one dip in distance.
    ///
    /// Golden-section search on the squared distance, which compares
    /// distances directly so it can't be trapped where B′ vanishes (a cusp
    /// makes (B − P)·B′ zero without being nearest). Newton steps on
    /// (B − P)·B′ then polish the result, each kept only if it gets closer.
    private func refineProjection(of point: Point, low: Double, high: Double) -> Projection {
        func squaredDistance(_ t: Double) -> Double { (self.point(at: t) - point).lengthSquared }

        let ratio = 0.6180339887498949
        var a = low
        var b = high
        var c = b - ratio * (b - a)
        var d = a + ratio * (b - a)
        var fc = squaredDistance(c)
        var fd = squaredDistance(d)
        for _ in 0..<40 {
            if fc <= fd {
                b = d
                d = c
                fd = fc
                c = b - ratio * (b - a)
                fc = squaredDistance(c)
            } else {
                a = c
                c = d
                fc = fd
                d = a + ratio * (b - a)
                fd = squaredDistance(d)
            }
        }
        var t = fc <= fd ? c : d
        var best = min(fc, fd)
        for candidate in [low, high] where squaredDistance(candidate) < best {
            t = candidate
            best = squaredDistance(candidate)
        }

        for _ in 0..<4 {
            let offset = self.point(at: t) - point
            let d1 = derivative(at: t)
            let slope = d1.dot(d1) + offset.dot(secondDerivative(at: t))
            guard slope > 0 else { break }
            let next = min(high, max(low, t - offset.dot(d1) / slope))
            let value = squaredDistance(next)
            guard value < best else { break }
            t = next
            best = value
        }
        let p = self.point(at: t)
        return Projection(point: p, t: t, distance: p.distance(to: point))
    }
}

// MARK: - Flattening

package extension BezierCurve {

    /// How many equal steps in t keep a polyline within `tolerance` of the
    /// curve, by Wang's formula: n = ⌈√(¾·M / tolerance)⌉ where M is the
    /// largest second difference of the control points. A line needs one.
    func flatteningSteps(tolerance: Double) -> Int {
        if order == .line { return 1 }
        let a = from - control1 * 2 + control2
        let b = control1 - control2 * 2 + to
        let m = max(a.length, b.length)
        guard m > 0, tolerance > 0 else { return 1 }
        let n = (0.75 * m / tolerance).squareRoot().rounded(.up)
        return n.isFinite ? max(1, min(Int(n), 1 << 16)) : 1
    }
}

// MARK: - Monotone pieces

extension BezierCurve {

    /// Parameters strictly inside 0...1 where x or y turns, in increasing
    /// order. Splitting there leaves pieces monotone in both axes.
    func turningParameters() -> SmallParameters {
        var result = SmallParameters()
        guard order != .line else { return result }
        appendTurns(from.x, control1.x, control2.x, to.x, into: &result)
        appendTurns(from.y, control1.y, control2.y, to.y, into: &result)
        result.sort()
        return result
    }

    private func appendTurns(_ p0: Double, _ p1: Double, _ p2: Double, _ p3: Double, into result: inout SmallParameters)
    {
        let roots = Polynomial.quadraticRoots(-p0 + 3 * p1 - 3 * p2 + p3, 2 * (p0 - 2 * p1 + p2), p1 - p0)
        for i in 0..<roots.count where roots[i] > 1e-12 && roots[i] < 1 - 1e-12 {
            result.append(roots[i])
        }
    }
}

/// Up to eight parameters held inline, for the few split points one curve
/// produces.
struct SmallParameters {
    private var storage: FixedArray<Double> = .init(count: 8, repeating: 0)
    private(set) var count = 0

    subscript(index: Int) -> Double {
        storage[index]
    }

    mutating func append(_ t: Double) {
        guard count < 8 else { return }
        storage[count] = t
        count += 1
    }

    /// Insertion sort: there are never more than eight.
    mutating func sort() {
        guard count > 1 else { return }
        for i in 1..<count {
            let value = storage[i]
            var j = i - 1
            while j >= 0 && storage[j] > value {
                storage[j + 1] = storage[j]
                j -= 1
            }
            storage[j + 1] = value
        }
    }
}

// MARK: - Line intersections

extension BezierCurve {

    func intersections(with line: (from: Point, to: Point)) -> UniqueArray<Point> {
        var points = UniqueArray<Point>()
        if let intersector = LineIntersector(line) {
            if order == .line {
                intersector.appendLine(from, to, into: &points)
            } else {
                intersector.appendCubic(from, control1, control2, to, into: &points)
            }
        }
        return points
    }
}
