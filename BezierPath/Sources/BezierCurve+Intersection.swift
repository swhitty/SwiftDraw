//
//  BezierCurve+Intersection.swift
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

//  Curve–curve intersections and cubic self-intersection.
//
//  - Line–line and line–curve are closed forms: the curve is measured as
//    signed distance from the line, and the roots of that cubic are the
//    crossings.
//  - Curve–curve splits both curves where x or y turns, so every piece lies
//    inside the box of its own end points. Pairs of pieces whose boxes
//    overlap are subdivided until both are flat, their chords are
//    intersected, and Newton's method on the original curves polishes the
//    result to full precision.
//  - Overlapping (coincident) curves would subdivide forever, so a budget
//    catches them; the ends of the shared stretch are reported instead.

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

/// Where two curves meet.
package struct CurveIntersection: Hashable, Sendable, BitwiseCopyable {
    /// Parameter on the curve whose method was called.
    package var t1: Double
    /// Parameter on the other curve.
    package var t2: Double
    package var point: Point

    package init(t1: Double, t2: Double, point: Point) {
        self.t1 = t1
        self.t2 = t2
        self.point = point
    }
}

package extension BezierCurve {

    /// Every point where this curve meets `other`, in order along this curve.
    ///
    /// Crossings and shared end points are found exactly, to full precision.
    /// Where the curves overlap along a stretch, the two ends of that stretch
    /// are reported. A point where the curves only touch without crossing is
    /// ill-conditioned: it is reported when it can be found, accurate to
    /// about the square root of the precision.
    func intersections(with other: BezierCurve) -> [CurveIntersection] {
        var hits = IntersectionHits()
        appendIntersections(with: other, into: &hits)
        return Array(copying: hits.span)
    }

    /// Where a cubic crosses itself: the two parameters `t1 < t2` that reach
    /// the same point, or `nil`. Lines and quadratics never do.
    var selfIntersection: CurveIntersection? {
        guard order == .cubic else { return nil }
        // Power basis B(t) = a·t³ + b·t² + c·t + d. B(s) = B(t) with s ≠ t
        // divides out (s - t), leaving a·(s² + st + t²) + b·(s + t) + c = 0.
        // With u = s + t and v = st that is a·(u² - v) + b·u + c = 0: two
        // equations, linear in v, and eliminating u² - v gives u directly.
        let a = to - control2 * 3 + control1 * 3 - from
        let b = (control2 - control1 * 2 + from) * 3
        let c = (control1 - from) * 3
        let scale = max4(a.length, b.length, c.length, 1e-300)
        let ab = a.cross(b)
        guard abs(ab) > 1e-12 * scale * scale else { return nil }
        let u = -a.cross(c) / ab
        // u² - v from whichever component of a is larger.
        let w = abs(a.x) >= abs(a.y) ? -(b.x * u + c.x) / a.x : -(b.y * u + c.y) / a.y
        let v = u * u - w
        let discriminant = u * u - 4 * v
        guard discriminant > 0 else { return nil }
        let root = discriminant.squareRoot()
        let t1 = (u - root) / 2
        let t2 = (u + root) / 2
        guard t1 >= 0, t2 <= 1, t2 - t1 > 1e-12 else { return nil }
        let p1 = point(at: t1)
        let p2 = point(at: t2)
        let tolerance = 1e-7 * max(1, controlScale)
        guard p1.distance(to: p2) <= tolerance else { return nil }
        return CurveIntersection(t1: t1, t2: t2, point: (p1 + p2) * 0.5)
    }
}

// MARK: - Internals

extension BezierCurve {

    /// Largest extent of the control points, used to scale tolerances.
    var controlScale: Double {
        let minX = min4(from.x, control1.x, control2.x, to.x)
        let maxX = max4(from.x, control1.x, control2.x, to.x)
        let minY = min4(from.y, control1.y, control2.y, to.y)
        let maxY = max4(from.y, control1.y, control2.y, to.y)
        return max4(maxX - minX, maxY - minY, max(abs(minX), abs(maxX)), max(abs(minY), abs(maxY)))
    }

    /// Adds where this curve meets `other` to `hits`, which should start
    /// empty, merged and sorted by `t1`. Allocation-free.
    func appendIntersections(with other: BezierCurve, into hits: inout IntersectionHits) {
        guard let scale = appendSimpleIntersections(with: other, into: &hits) else { return }
        let pieces = MonotonePieces(self)
        let otherPieces = MonotonePieces(other)
        appendCurveCurve(other, pieces.span, otherPieces.span, scale: scale, into: &hits)
    }

    /// Everything but the curve–curve search: box rejection, shared end
    /// points and the closed forms for lines. Returns the scale for the
    /// search when both curves are curves, or nil when done. Callers that
    /// meet a curve many times keep its monotone pieces and search with them.
    func appendSimpleIntersections(with other: BezierCurve, into hits: inout IntersectionHits) -> Double? {
        let scale = max(controlScale, other.controlScale)
        let tolerance = scale * 1e-10

        // Curves lie within their control points' boxes.
        guard
            min4(from.x, control1.x, control2.x, to.x) <= max4(
                other.from.x,
                other.control1.x,
                other.control2.x,
                other.to.x
            ) + tolerance,
            min4(other.from.x, other.control1.x, other.control2.x, other.to.x) <= max4(
                from.x,
                control1.x,
                control2.x,
                to.x
            ) + tolerance,
            min4(from.y, control1.y, control2.y, to.y) <= max4(
                other.from.y,
                other.control1.y,
                other.control2.y,
                other.to.y
            ) + tolerance,
            min4(other.from.y, other.control1.y, other.control2.y, other.to.y) <= max4(
                from.y,
                control1.y,
                control2.y,
                to.y
            ) + tolerance
        else { return nil }

        // End points that meet exactly: cheap, common at path joints, and
        // reported with exact parameters.
        if from.distance(to: other.from) <= tolerance {
            hits.insert(CurveIntersection(t1: 0, t2: 0, point: from), tolerance: tolerance)
        }
        if from.distance(to: other.to) <= tolerance {
            hits.insert(CurveIntersection(t1: 0, t2: 1, point: from), tolerance: tolerance)
        }
        if to.distance(to: other.from) <= tolerance {
            hits.insert(CurveIntersection(t1: 1, t2: 0, point: to), tolerance: tolerance)
        }
        if to.distance(to: other.to) <= tolerance {
            hits.insert(CurveIntersection(t1: 1, t2: 1, point: to), tolerance: tolerance)
        }

        switch (order, other.order) {
        case (.line, .line):
            appendLineLine(from, to, other.from, other.to, flipped: false, scale: scale, into: &hits)
        case (.line, _):
            other.appendCurveLine(from, to, flipped: true, scale: scale, into: &hits)
        case (_, .line):
            appendCurveLine(other.from, other.to, flipped: false, scale: scale, into: &hits)
        default:
            return scale
        }
        return nil
    }

    /// Two segments. Parallel segments meet only if collinear, and then along
    /// a stretch whose ends are reported.
    private func appendLineLine(
        _ a: Point,
        _ b: Point,
        _ c: Point,
        _ d: Point,
        flipped: Bool,
        scale: Double,
        into hits: inout IntersectionHits
    ) {
        let tolerance = scale * 1e-10
        let r = b - a
        let s = d - c
        let denominator = r.cross(s)
        let ac = c - a
        let rLength = r.length
        let sLength = s.length
        guard rLength > 0, sLength > 0 else { return }

        if abs(denominator) > 1e-12 * rLength * sLength {
            let t = ac.cross(s) / denominator
            let u = ac.cross(r) / denominator
            // Accept a little past the ends: the end point check above has
            // the exact answer for those.
            let slackT = tolerance / rLength
            let slackU = tolerance / sLength
            guard t >= -slackT, t <= 1 + slackT, u >= -slackU, u <= 1 + slackU else { return }
            let tc = clampUnit(t)
            let uc = clampUnit(u)
            hits.insert(CurveIntersection(t1: tc, t2: uc, point: a + r * tc), tolerance: tolerance)
            return
        }

        // Parallel: collinear only if c lies on the line through a and b.
        guard abs(ac.cross(r)) / rLength <= tolerance else { return }
        let r2 = r.lengthSquared
        let tc = ac.dot(r) / r2
        let td = (d - a).dot(r) / r2
        let low = max(0, min(tc, td))
        let high = min(1, max(tc, td))
        guard low <= high + tolerance / rLength else { return }
        for t in [low, high] {
            let p = a + r * t
            let u = clampUnit((p - c).dot(s) / s.lengthSquared)
            hits.insert(CurveIntersection(t1: t, t2: u, point: p), tolerance: tolerance)
        }
    }

    /// This curve against the segment `a`–`b`, as the roots of the curve's
    /// signed distance from the line. With `flipped`, the segment is the
    /// receiver, so parameters are reported the other way round.
    private func appendCurveLine(
        _ a: Point,
        _ b: Point,
        flipped: Bool,
        scale: Double,
        into hits: inout IntersectionHits
    ) {
        let tolerance = scale * 1e-10
        let direction = b - a
        let length = direction.length
        guard length > 0 else { return }
        let unit = direction / length

        let s0 = unit.cross(from - a)
        let s1 = unit.cross(control1 - a)
        let s2 = unit.cross(control2 - a)
        let s3 = unit.cross(to - a)

        // A curve lying along the line: report where the shared stretch ends.
        if max4(abs(s0), abs(s1), abs(s2), abs(s3)) <= tolerance {
            appendCollinearStretch(a, b, flipped: flipped, tolerance: tolerance, into: &hits)
            return
        }

        let roots = Polynomial.cubicRoots(
            -s0 + 3 * s1 - 3 * s2 + s3,
            3 * s0 - 6 * s1 + 3 * s2,
            3 * (s1 - s0),
            s0
        )
        let slack = tolerance / length
        for i in 0..<roots.count {
            let t = roots[i]
            let p = point(at: t)
            let u = (p - a).dot(unit) / length
            guard u >= -slack, u <= 1 + slack else { continue }
            let uc = clampUnit(u)
            let hit =
                flipped
                ? CurveIntersection(t1: uc, t2: t, point: p)
                : CurveIntersection(t1: t, t2: uc, point: p)
            hits.insert(hit, tolerance: tolerance)
        }
    }

    /// A curve whose control points all lie on the segment's line. Its ends
    /// and the segment's ends bound the shared stretch, if any.
    private func appendCollinearStretch(
        _ a: Point,
        _ b: Point,
        flipped: Bool,
        tolerance: Double,
        into hits: inout IntersectionHits
    ) {
        let direction = b - a
        let length2 = direction.lengthSquared
        // Each end of either, kept if it lies on the other.
        func add(_ t: Double, _ u: Double, _ point: Point) {
            let hit =
                flipped
                ? CurveIntersection(t1: u, t2: t, point: point)
                : CurveIntersection(t1: t, t2: u, point: point)
            hits.insert(hit, tolerance: tolerance)
        }
        func curveEnd(_ t: Double, _ p: Point) {
            let u = (p - a).dot(direction) / length2
            if u >= -1e-12, u <= 1 + 1e-12 { add(t, clampUnit(u), p) }
        }
        func lineEnd(_ u: Double, _ p: Point) {
            let projection = project(p)
            if projection.distance <= tolerance * 10 { add(projection.t, u, p) }
        }
        curveEnd(0, from)
        curveEnd(1, to)
        lineEnd(0, a)
        lineEnd(1, b)
    }

    /// Subdivides each pair of monotone pieces, adding crossings straight
    /// into `hits`, which holds only this pair's hits so far.
    func appendCurveCurve(
        _ other: BezierCurve,
        _ pieces: Span<CurvePiece>,
        _ otherPieces: Span<CurvePiece>,
        scale: Double,
        into hits: inout IntersectionHits
    ) {
        // A copy, either way round, overlaps all along: say so without
        // subdividing to the budget first.
        let same = from == other.from && control1 == other.control1 && control2 == other.control2 && to == other.to
        if same || (from == other.to && control1 == other.control2 && control2 == other.control1 && to == other.from) {
            var overlap = IntersectionHits()
            if appendOverlap(other, tolerance: scale * 1e-7, into: &overlap) {
                hits = overlap
                return
            }
        }
        let start = hits.count
        var search = CurveCurveSearch(a: self, b: other, scale: scale)
        // Monotone pieces are bounded by their ends: pair only those that
        // reach the other curve's box.
        let box = CurvePiece.bounds(pieces)
        let otherBox = CurvePiece.bounds(otherPieces)
        var reaching: UInt32 = 0
        for j in otherPieces.indices where otherPieces[j].overlaps(box, slack: search.slack) {
            reaching |= 1 << UInt32(j)
        }
        if reaching != 0 {
            for i in pieces.indices where pieces[i].overlaps(otherBox, slack: search.slack) {
                for j in otherPieces.indices where reaching & (1 << UInt32(j)) != 0 {
                    if CurvePiece.meetOnlyAtSharedEnd(pieces[i], otherPieces[j]) { continue }
                    search.subdivide(pieces[i], otherPieces[j], depth: 0, into: &hits)
                }
            }
        }

        if search.overflowed || search.sawParallelOverlap || hits.count - start > 9 {
            // More crossings than two cubics can have: they overlap. Report
            // the ends of the shared stretch instead; they include any
            // shared end points found before.
            var overlap = IntersectionHits()
            if appendOverlap(other, tolerance: scale * 1e-7, into: &overlap) {
                hits = overlap
            }
        }
    }

    /// If the curves coincide along a stretch, reports its ends and returns
    /// true. The ends are end points of one curve lying on the other.
    private func appendOverlap(_ other: BezierCurve, tolerance: Double, into hits: inout IntersectionHits) -> Bool {
        var ends = IntersectionHits()
        func ownEnd(_ t: Double, _ p: Point) {
            let projection = other.project(p)
            if projection.distance <= tolerance {
                ends.insert(CurveIntersection(t1: t, t2: projection.t, point: p), tolerance: tolerance)
            }
        }
        func otherEnd(_ u: Double, _ p: Point) {
            let projection = project(p)
            if projection.distance <= tolerance {
                ends.insert(CurveIntersection(t1: projection.t, t2: u, point: p), tolerance: tolerance)
            }
        }
        ownEnd(0, from)
        ownEnd(1, to)
        otherEnd(0, other.from)
        otherEnd(1, other.to)
        guard ends.count >= 2 else { return false }
        let first = ends[0]
        let last = ends[ends.count - 1]
        // Check that the curves really coincide between the ends.
        for k in 1...3 {
            let t = first.t1 + (last.t1 - first.t1) * Double(k) / 4
            if other.project(point(at: t)).distance > tolerance { return false }
        }
        hits.insert(first, tolerance: tolerance)
        hits.insert(last, tolerance: tolerance)
        return true
    }
}

@inline(__always)
private func clampUnit(_ t: Double) -> Double {
    t < 0 ? 0 : (t > 1 ? 1 : t)
}

// Plain comparisons: in the subdivision loop, Swift.min and max on Double
// were left as generic calls through Comparable.
@inline(__always) private func smaller(_ a: Double, _ b: Double) -> Double { a < b ? a : b }
@inline(__always) private func larger(_ a: Double, _ b: Double) -> Double { a > b ? a : b }

/// A curve split into at most five pieces, each monotone in x and y, so each
/// lies within the box of its own end points.
struct MonotonePieces {
    private var storage: FixedArray<CurvePiece>
    private(set) var count = 0

    init(_ curve: BezierCurve) {
        let whole = CurvePiece(curve.from, curve.control1, curve.control2, curve.to, 0, 1)
        storage = .init(count: 5, repeating: whole)
        var count = 0
        Self.forEach(curve) { piece in
            storage[count] = piece
            count += 1
        }
        self.count = count
    }

    /// Appends the curve's monotone pieces to `pieces`, in order.
    static func append(_ curve: BezierCurve, to pieces: inout [CurvePiece]) {
        forEach(curve) { pieces.append($0) }
    }

    /// Calls `body` with each monotone piece, in order.
    @inline(__always)
    private static func forEach(_ curve: BezierCurve, _ body: (CurvePiece) -> Void) {
        let turns = curve.turningParameters()
        var remaining = CurvePiece(curve.from, curve.control1, curve.control2, curve.to, 0, 1)
        var start = 0.0
        for i in 0..<turns.count {
            let t = turns[i]
            // Split the remainder at t, measured within it.
            let local = (t - start) / (1 - start)
            guard local > 1e-12, local < 1 - 1e-12 else { continue }
            let (left, right) = remaining.split(at: local)
            body(left)
            remaining = right
            start = t
        }
        body(remaining)
    }

    var span: Span<CurvePiece> {
        @_lifetime(borrow self)
        get { storage.span.extracting(0..<count) }
    }
}

/// Part of a curve, in cubic form, with the parameters it spans on the
/// original curve.
struct CurvePiece: BitwiseCopyable {
    var p0, p1, p2, p3: Point
    var t0, t1: Double

    init(_ p0: Point, _ p1: Point, _ p2: Point, _ p3: Point, _ t0: Double, _ t1: Double) {
        (self.p0, self.p1, self.p2, self.p3, self.t0, self.t1) = (p0, p1, p2, p3, t0, t1)
    }

    /// de Casteljau at local parameter `t`.
    @inline(__always)
    func split(at t: Double) -> (CurvePiece, CurvePiece) {
        let a = p0.interpolated(to: p1, at: t)
        let b = p1.interpolated(to: p2, at: t)
        let c = p2.interpolated(to: p3, at: t)
        let d = a.interpolated(to: b, at: t)
        let e = b.interpolated(to: c, at: t)
        let f = d.interpolated(to: e, at: t)
        let tm = t0 + (t1 - t0) * t
        return (CurvePiece(p0, a, d, f, t0, tm), CurvePiece(f, e, c, p3, tm, t1))
    }

    /// The most the control points stray from the chord.
    @inline(__always)
    func flatness() -> Double {
        let chord = p3 - p0
        let length = chord.length
        guard length > 0 else { return larger((p1 - p0).length, (p2 - p0).length) }
        return larger(abs(chord.cross(p1 - p0)), abs(chord.cross(p2 - p0))) / length
    }

    /// Monotone pieces lie within the box of their end points.
    @inline(__always)
    /// Whether two pieces sharing an end point meet only there: true when a
    /// line through it has one piece's other control points strictly behind
    /// and the other's strictly ahead. Curves joined smoothly, as around a
    /// circle, touch tangentially at the joint, where clipping is slow; the
    /// end points themselves are found exactly beforehand.
    static func meetOnlyAtSharedEnd(_ a: CurvePiece, _ b: CurvePiece) -> Bool {
        // Put the shared point at a.p3 and b.p0.
        var a = a
        var b = b
        if a.p3 == b.p0 {
        } else if a.p0 == b.p3 {
            swap(&a, &b)
        } else if a.p3 == b.p3 {
            b = b.reversedControls
        } else if a.p0 == b.p0 {
            a = a.reversedControls
        } else {
            return false
        }
        let joint = a.p3
        guard a.p0 != joint, b.p3 != joint else { return false }
        // Try the directions in which each arrives at or leaves the joint.
        return separated(a, b, joint, joint - a.p2)
            || separated(a, b, joint, joint - a.p1)
            || separated(a, b, joint, b.p1 - joint)
            || separated(a, b, joint, b.p2 - joint)
    }

    /// Whether `a`'s control points other than the joint lie strictly behind
    /// the line through it across `direction`, and `b`'s strictly ahead: then
    /// their hulls share only the joint.
    @inline(__always)
    private static func separated(_ a: CurvePiece, _ b: CurvePiece, _ joint: Point, _ direction: Point) -> Bool {
        guard direction.lengthSquared > 0 else { return false }
        @inline(__always) func behind(_ p: Point) -> Bool { p == joint || (p - joint).dot(direction) < 0 }
        @inline(__always) func ahead(_ p: Point) -> Bool { p == joint || (p - joint).dot(direction) > 0 }
        return behind(a.p0) && behind(a.p1) && behind(a.p2) && ahead(b.p1) && ahead(b.p2) && ahead(b.p3)
    }

    /// The same piece with its control points in reverse order (its
    /// parameter range is left as it was).
    var reversedControls: CurvePiece {
        var piece = self
        (piece.p0, piece.p1, piece.p2, piece.p3) = (p3, p2, p1, p0)
        return piece
    }

    /// The box around monotone pieces: around their ends.
    static func bounds(_ pieces: Span<CurvePiece>) -> CurveTable.Box {
        var box = CurveTable.Box(minX: .infinity, minY: .infinity, maxX: -.infinity, maxY: -.infinity)
        for k in pieces.indices {
            let piece = pieces[k]
            box.minX = smaller(box.minX, smaller(piece.p0.x, piece.p3.x))
            box.maxX = larger(box.maxX, larger(piece.p0.x, piece.p3.x))
            box.minY = smaller(box.minY, smaller(piece.p0.y, piece.p3.y))
            box.maxY = larger(box.maxY, larger(piece.p0.y, piece.p3.y))
        }
        return box
    }

    @inline(__always)
    func overlaps(_ box: CurveTable.Box, slack: Double) -> Bool {
        smaller(p0.x, p3.x) <= box.maxX + slack
            && box.minX <= larger(p0.x, p3.x) + slack
            && smaller(p0.y, p3.y) <= box.maxY + slack
            && box.minY <= larger(p0.y, p3.y) + slack
    }

    func boxOverlaps(_ other: CurvePiece, slack: Double) -> Bool {
        smaller(p0.x, p3.x) <= larger(other.p0.x, other.p3.x) + slack
            && smaller(other.p0.x, other.p3.x) <= larger(p0.x, p3.x) + slack
            && smaller(p0.y, p3.y) <= larger(other.p0.y, other.p3.y) + slack
            && smaller(other.p0.y, other.p3.y) <= larger(p0.y, p3.y) + slack
    }

    var size: Double {
        abs(p3.x - p0.x) + abs(p3.y - p0.y)
    }

    /// The part between local parameters `low` and `high`.
    @inline(__always)
    func subrange(_ low: Double, _ high: Double) -> CurvePiece {
        guard low > 0 || high < 1 else { return self }
        var piece = self
        if high < 1 { piece = piece.split(at: high).0 }
        if low > 0 { piece = piece.split(at: low / high).1 }
        return piece
    }

    /// The range of local parameters where this piece can lie within the
    /// band around `other`'s chord that contains all of `other`, or nil if
    /// it never does (Sederberg and Nishita's fat line).
    func clipInterval(against other: CurvePiece) -> (Double, Double)? {
        var direction = other.p3 - other.p0
        if direction.lengthSquared == 0 { direction = other.p2 - other.p0 }
        if direction.lengthSquared == 0 { direction = other.p1 - other.p0 }
        let length = direction.length
        guard length > 0 else { return (0, 1) }
        let normal = direction.perpendicular / length

        // Band holding the other cubic: tighter than its control polygon,
        // by the bounds for cubics with interior controls on one side or both.
        let d1 = normal.dot(other.p1 - other.p0)
        let d2 = normal.dot(other.p2 - other.p0)
        let factor = d1 * d2 > 0 ? 0.75 : 4.0 / 9.0
        // Widen by rounding error, so touching pieces still overlap.
        let epsilon = 1e-12 * (abs(d1) + abs(d2) + length)
        let low = factor * smaller(0, smaller(d1, d2)) - epsilon
        let high = factor * larger(0, larger(d1, d2)) + epsilon

        // This piece's distances from that chord, as a Bézier function of t:
        // control values at t = 0, 1/3, 2/3, 1. The convex hull of those
        // points bounds the function, and every hull edge is among the six
        // segments joining them, so their parts inside the band bound t.
        let e0 = normal.dot(p0 - other.p0)
        let e1 = normal.dot(p1 - other.p0)
        let e2 = normal.dot(p2 - other.p0)
        let e3 = normal.dot(p3 - other.p0)
        var range = (min: Double.infinity, max: -Double.infinity)
        let third = 1.0 / 3.0
        Self.include(0, e0, third, e1, low, high, &range)
        Self.include(0, e0, 2 * third, e2, low, high, &range)
        Self.include(0, e0, 1, e3, low, high, &range)
        Self.include(third, e1, 2 * third, e2, low, high, &range)
        Self.include(third, e1, 1, e3, low, high, &range)
        Self.include(2 * third, e2, 1, e3, low, high, &range)
        guard range.min <= range.max else { return nil }
        return (larger(0, range.min), smaller(1, range.max))
    }

    /// Widens `range` to the parameters where the segment from (ta, ea) to
    /// (tb, eb) lies between `low` and `high`.
    @inline(__always)
    private static func include(
        _ ta: Double,
        _ ea: Double,
        _ tb: Double,
        _ eb: Double,
        _ low: Double,
        _ high: Double,
        _ range: inout (min: Double, max: Double)
    ) {
        if ea == eb {
            guard ea >= low && ea <= high else { return }
            range.min = smaller(range.min, ta)
            range.max = larger(range.max, tb)
            return
        }
        // Where along the segment it enters and leaves the band.
        let inverse = 1 / (eb - ea)
        let a = (low - ea) * inverse
        let b = (high - ea) * inverse
        let s0 = larger(smaller(a, b), 0)
        let s1 = smaller(larger(a, b), 1)
        guard s0 <= s1 else { return }
        range.min = smaller(range.min, ta + (tb - ta) * s0)
        range.max = larger(range.max, ta + (tb - ta) * s1)
    }
}

/// Subdivision of two curves' monotone pieces down to flat pairs.
private struct CurveCurveSearch {
    let a: BezierCurve
    let b: BezierCurve
    let flatness: Double
    let slack: Double
    let tolerance: Double
    let acceptance: Double
    let touchMerge: Double
    var visits = 0
    var overflowed = false
    /// Flat pieces lying along each other: the curves may coincide.
    var sawParallelOverlap = false

    init(a: BezierCurve, b: BezierCurve, scale: Double) {
        self.a = a
        self.b = b
        flatness = scale * 1e-6
        slack = scale * 1e-10
        tolerance = scale * 1e-9
        acceptance = scale * 1e-7
        touchMerge = scale * 3e-4
    }

    mutating func subdivide(_ pa: CurvePiece, _ pb: CurvePiece, depth: Int, into found: inout IntersectionHits) {
        guard !overflowed, pa.boxOverlaps(pb, slack: slack) else { return }
        visits += 1
        if visits > 4_000 {
            overflowed = true
            return
        }

        let flatA = pa.flatness() <= flatness
        let flatB = pb.flatness() <= flatness
        if (flatA && flatB) || depth >= 60 {
            intersectChords(pa, pb, into: &found)
            return
        }

        // Fat-line clipping: keep only the part of each piece that lies in
        // the band the other one occupies. Near a crossing this shrinks both
        // pieces quadratically.
        guard let (lowA, highA) = pa.clipInterval(against: pb) else { return }
        let clippedA = pa.subrange(lowA, highA)
        guard let (lowB, highB) = pb.clipInterval(against: clippedA) else { return }
        let clippedB = pb.subrange(lowB, highB)

        if highA - lowA > 0.8 && highB - lowB > 0.8 {
            // Little progress, as with two crossings at once: halve the larger.
            if clippedB.size > clippedA.size {
                let (left, right) = clippedB.split(at: 0.5)
                subdivide(clippedA, left, depth: depth + 1, into: &found)
                subdivide(clippedA, right, depth: depth + 1, into: &found)
            } else {
                let (left, right) = clippedA.split(at: 0.5)
                subdivide(left, clippedB, depth: depth + 1, into: &found)
                subdivide(right, clippedB, depth: depth + 1, into: &found)
            }
        } else {
            subdivide(clippedA, clippedB, depth: depth + 1, into: &found)
        }
    }

    /// Intersects the chords of two flat pieces, then polishes on the curves.
    private mutating func intersectChords(_ pa: CurvePiece, _ pb: CurvePiece, into found: inout IntersectionHits) {
        let r = pa.p3 - pa.p0
        let s = pb.p3 - pb.p0
        let denominator = r.cross(s)
        let ac = pb.p0 - pa.p0
        let rLength = r.length
        let sLength = s.length
        var u: Double
        var v: Double
        if rLength <= flatness || sLength <= flatness {
            // Clipped down to (nearly) a point: let Newton decide from the middle.
            u = 0.5
            v = 0.5
        } else if abs(denominator) > 1e-12 * rLength * sLength {
            u = ac.cross(s) / denominator
            v = ac.cross(r) / denominator
            // Chords stray from the curves by up to the flatness, so allow
            // that much past their ends; Newton decides.
            let slackU = 2 * flatness / max(r.length, 1e-300)
            let slackV = 2 * flatness / max(s.length, 1e-300)
            guard u >= -slackU, u <= 1 + slackU, v >= -slackV, v <= 1 + slackV else { return }
        } else {
            // Parallel flat pieces. Lying along each other, the curves may
            // coincide; otherwise try the midpoints, for touching curves.
            if abs(r.cross(ac)) / rLength <= flatness { sawParallelOverlap = true }
            u = 0.5
            v = 0.5
        }
        let t = pa.t0 + (pa.t1 - pa.t0) * clampUnit(u)
        let w = pb.t0 + (pb.t1 - pb.t0) * clampUnit(v)
        guard let (hit, converged) = polish(t, w) else { return }
        // A crossing converges to full precision. Where the curves only
        // touch, Newton converges slowly and the point can be off along the
        // tangent by about the square root of the residual, so merge touches
        // more widely: with a shared end point, for one.
        found.insert(hit, tolerance: converged ? tolerance : touchMerge)
    }

    /// Newton's method on A(t) - B(s) = 0, kept within 0...1. Returns nil if
    /// the curves don't actually meet near the starting point.
    private func polish(_ t0: Double, _ s0: Double) -> (CurveIntersection, converged: Bool)? {
        var t = t0
        var s = s0
        var difference = a.point(at: t) - b.point(at: s)
        var bestT = t
        var bestS = s
        var best = difference.lengthSquared
        // Converged once the curves agree to near the precision of their
        // coordinates.
        let converged = tolerance * tolerance * 1e-4
        for _ in 0..<12 {
            if best <= converged { break }
            let da = a.derivative(at: t)
            let db = b.derivative(at: s)
            let determinant = da.cross(db)
            guard determinant != 0 else { break }
            let dt = -difference.cross(db) / determinant
            let ds = da.cross(difference) / determinant
            t = clampUnit(t + dt)
            s = clampUnit(s + ds)
            difference = a.point(at: t) - b.point(at: s)
            let error = difference.lengthSquared
            if error < best {
                best = error
                bestT = t
                bestS = s
            } else if error > best * 4 {
                break
            }
            if abs(dt) < 1e-16 && abs(ds) < 1e-16 { break }
        }
        // Crossings converge to full precision. Touching curves converge
        // slowly, so allow them more, but not a near miss.
        guard best <= acceptance * acceptance else { return nil }
        let pa = a.point(at: bestT)
        let pb = b.point(at: bestS)
        return (CurveIntersection(t1: bestT, t2: bestS, point: (pa + pb) * 0.5), best <= tolerance * tolerance)
    }
}

/// Intersections of one curve pair, held inline, sorted by `t1` and merged
/// when closer than a tolerance.
struct IntersectionHits {
    private var storage: FixedArray<CurveIntersection> = .init(
        count: 16,
        repeating: CurveIntersection(t1: 0, t2: 0, point: .zero)
    )
    private(set) var count = 0

    subscript(index: Int) -> CurveIntersection { storage[index] }

    var span: Span<CurveIntersection> {
        @_lifetime(borrow self)
        get { storage.span.extracting(0..<count) }
    }

    /// Empties the buffer without clearing its storage.
    mutating func removeAll() {
        count = 0
    }

    /// Adds `hit` unless one within `tolerance` of it is already present.
    /// End point parameters (exactly 0 or 1) win over nearby ones.
    mutating func insert(_ hit: CurveIntersection, tolerance: Double) {
        for i in 0..<count where storage[i].point.distance(to: hit.point) <= tolerance {
            let existing = storage[i]
            func isEnd(_ t: Double) -> Bool { t == 0 || t == 1 }
            var merged = existing
            if isEnd(hit.t1) && !isEnd(existing.t1) { merged.t1 = hit.t1 }
            if isEnd(hit.t2) && !isEnd(existing.t2) { merged.t2 = hit.t2 }
            storage[i] = merged
            return
        }
        // Beyond capacity only overlapping curves get here, and they are
        // reported by their ends instead.
        guard count < 16 else { return }
        var i = count
        while i > 0 && storage[i - 1].t1 > hit.t1 {
            storage[i] = storage[i - 1]
            i -= 1
        }
        storage[i] = hit
        count += 1
    }
}
