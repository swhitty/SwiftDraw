//
//  BezierPath+Stroke.swift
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

//  Offset curves, stroke outlines, and growing or shrinking a fill.
//
//  A curve's offset is approximated by cubics: the curve is split at its
//  inflections, and each piece's offset is the cubic from the offset end
//  points along the same tangents, its handles scaled by 1 − dκ as an arc's
//  are when its radius changes by d. Pieces whose approximation strays by
//  more than the accuracy are halved.
//
//  A stroke's outline runs along the left offsets, round the end cap, back
//  along the offsets on the other side and round the start cap; a closed
//  subpath gives two loops instead. Outer joins are mitred, rounded or
//  bevelled; inner joins pass through the vertex, which keeps every overlap
//  inside the stroke. Filled non-zero, the outline overlaps itself, so it
//  is normalized at the end.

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

package extension SegmentContainer where Self: ~Copyable {

    /// The area a stroke of `width` paints, as a path without crossings or
    /// overlaps. `accuracy` bounds how far the outline's curves stray from
    /// the true offsets, in path units.
    func stroked(
        width: Double,
        lineCap: BezierPath.LineCap = .butt,
        lineJoin: BezierPath.LineJoin = .miter,
        miterLimit: Double = 10,
        accuracy: Double = 0.01
    ) -> BezierPath {
        strokeOutline(width: width, lineCap: lineCap, lineJoin: lineJoin, miterLimit: miterLimit, accuracy: accuracy)
            .normalized(fillRule: .nonZero)
    }

    /// The outline of a stroke of `width` as drawn, before its overlaps are
    /// removed, as CoreGraphics' `copy(strokingWithWidth:…)` gives it:
    /// filled non-zero, it paints the stroke's area, but it may cross
    /// itself, and inner corners loop back through the path. Much cheaper
    /// than `stroked`, for drawing.
    func strokeOutline(
        width: Double,
        lineCap: BezierPath.LineCap = .butt,
        lineJoin: BezierPath.LineJoin = .miter,
        miterLimit: Double = 10,
        accuracy: Double = 0.01
    ) -> BezierPath {
        guard width > 0 else { return BezierPath() }
        var stroker = Stroker(
            halfWidth: width / 2,
            cap: lineCap,
            join: lineJoin,
            miterLimit: miterLimit,
            accuracy: accuracy
        )
        stroker.addSubpaths(of: self, closingAll: false)
        return stroker.outline
    }

    /// The filled area grown outwards by `distance`, or shrunk by a negative
    /// distance, with corners joined as `lineJoin` says. The result has no
    /// crossings or overlaps.
    func offset(
        by distance: Double,
        lineJoin: BezierPath.LineJoin = .round,
        miterLimit: Double = 10,
        fillRule: BezierPath.FillRule = .nonZero,
        accuracy: Double = 0.01
    ) -> BezierPath {
        let fill = normalized(fillRule: fillRule)
        guard distance != 0 else { return fill }
        // The band within `distance` of the outline, joined like the corners.
        var stroker = Stroker(
            halfWidth: abs(distance),
            cap: .butt,
            join: lineJoin,
            miterLimit: miterLimit,
            accuracy: accuracy
        )
        stroker.addSubpaths(of: fill, closingAll: true)
        let band = stroker.outline

        // The result is the fill with the band added or taken away. The
        // fill's outline lies deep inside the band, so the result's outline
        // is all band outline: the band's own outline, without overlaps,
        // less the loops the fill reaches. Each loop bounds the band on its
        // left; beside it on the right the result is filled just where the
        // fill is, which a test there tells, |distance| from the fill's
        // outline. Normalizing the band alone, the fill's curves add no
        // crossings.
        let loops = BooleanOperation.loops(band, BezierPath(), fillRule: .nonZero) { a, _ in a }
        var table = CurveTable()
        table.append(fill, operand: 0, closingOpenSubpaths: true)
        guard !table.entries.isEmpty else { return BezierPath() }
        let index = WindingIndex(table)
        var scale = 0.0
        for entry in table.entries { scale = max(scale, entry.curve.controlScale) }
        let reach = scale * 1e-7

        var result = BezierPath()
        for loop in loops {
            guard let beside = loop.pointOnRight(reach: reach) else { continue }
            let filled = index.windings(at: beside).0 != 0
            if distance > 0 {
                // Grown: keep the band's edge where the fill doesn't reach.
                if !filled { loop.append(to: &result) }
            } else if filled {
                // Shrunk: keep it where the fill goes on past the band,
                // turned so the fill lies on its left.
                loop.reversed.append(to: &result)
            }
        }
        return result
    }
}

package extension BezierPath {

    enum LineCap: Hashable, Sendable, BitwiseCopyable {
        case butt
        case round
        case square
    }

    enum LineJoin: Hashable, Sendable, BitwiseCopyable {
        case miter
        case round
        case bevel
    }
}

package extension BezierCurve {

    /// Cubics (or a line) within `accuracy` of this curve offset by
    /// `distance` along `normal(at:)`: to the left in a y-up coordinate
    /// system, to the right in a y-down one. Where the offset turns back on
    /// itself, as inside a bend tighter than `distance`, so do the cubics.
    func offset(by distance: Double, accuracy: Double = 0.01) -> [BezierCurve] {
        var result: [BezierCurve] = []
        appendOffset(by: distance, accuracy: accuracy, into: &result)
        return result
    }
}

extension BezierCurve {

    func appendOffset(by distance: Double, accuracy: Double, into result: inout [BezierCurve]) {
        if order == .line || isFlat {
            let normal = (to - from).normalized.perpendicular
            guard normal.lengthSquared > 0 else { return }
            result.append(BezierCurve(from: from + normal * distance, to: to + normal * distance))
            return
        }
        var previous = 0.0
        let splits = inflections
        for k in 0...splits.count {
            let t = k < splits.count ? splits[k] : 1
            guard t > previous + 1e-9 || k == splits.count else { continue }
            guard t > previous else { continue }
            let piece = split(from: previous, to: t)
            if !piece.isPoint {
                piece.appendOffsetPiece(distance, accuracy: max(accuracy, 1e-12), depth: 0, into: &result)
            }
            previous = t
        }
    }

    /// Whether every control point lies on the chord, within rounding.
    var isFlat: Bool {
        let chord = to - from
        let length = chord.length
        guard length > 0 else { return false }
        let tolerance = 1e-12 * max(length, controlScaleExtent)
        return abs(chord.cross(control1 - from)) <= tolerance * length
            && abs(chord.cross(control2 - from)) <= tolerance * length
            && (control1 - from).dot(chord) >= 0 && (to - control2).dot(chord) >= 0
    }

    /// Parameters in (0, 1) where the curve stops turning one way and turns
    /// the other, cusps included: roots of B′ × B″.
    var inflections: Roots {
        let a = control1 - from
        let b = control2 - control1 * 2 + from
        let c = to - control2 * 3 + control1 * 3 - from
        var roots = Polynomial.quadraticRoots(b.cross(c), a.cross(c), a.cross(b))
        roots.keepInterior()
        return roots
    }

    private func appendOffsetPiece(_ d: Double, accuracy: Double, depth: Int, into result: inout [BezierCurve]) {
        if controlScaleExtent <= accuracy {
            // Within the accuracy of a point, but perhaps turning sharply,
            // as at a near-cusp: the offset swings round it on an arc.
            appendOffsetArc(d, into: &result)
            return
        }
        let candidate = offsetCandidate(d)
        if depth >= 24 || offsetWithin(candidate, d, accuracy) {
            result.append(candidate)
            return
        }
        let (left, right) = split(at: 0.5)
        left.appendOffsetPiece(d, accuracy: accuracy, depth: depth + 1, into: &result)
        right.appendOffsetPiece(d, accuracy: accuracy, depth: depth + 1, into: &result)
    }

    /// The offset of a piece small enough to count as a point: the arc of
    /// radius |d| round it from one end's offset to the other's, turning
    /// the way the piece does.
    private func appendOffsetArc(_ d: Double, into result: inout [BezierCurve]) {
        let n0 = normal(at: 0)
        let n1 = normal(at: 1)
        let start = from + n0 * d
        let end = to + n1 * d
        var sweep = atan2(n0.cross(n1), n0.dot(n1))
        // Without inflections the piece turns one way only, by under a full
        // turn: past a half turn, atan2 gives the other way round.
        let bend = derivative(at: 0.5).cross(secondDerivative(at: 0.5))
        if sweep * bend < 0 && abs(sweep) > 1e-9 {
            sweep += sweep < 0 ? 2 * .pi : -2 * .pi
        }
        guard abs(sweep) > 1e-6 else {
            result.append(BezierCurve(from: start, to: end))
            return
        }
        let center = point(at: 0.5)
        let radius = abs(d)
        var angle = atan2(start.y - center.y, start.x - center.x)
        let steps = Int((abs(sweep) / (.pi / 2)).rounded(.up))
        let step = sweep / Double(steps)
        let handle = 4.0 / 3.0 * tan(step / 4) * radius
        var p0 = start
        for k in 1...steps {
            let next = angle + step
            let u0 = Point(x: cos(angle), y: sin(angle))
            let u1 = Point(x: cos(next), y: sin(next))
            let p3 = k == steps ? end : center + u1 * radius
            result.append(
                BezierCurve(
                    from: p0,
                    control1: p0 + u0.perpendicular * handle,
                    control2: p3 - u1.perpendicular * handle,
                    to: p3
                )
            )
            p0 = p3
            angle = next
        }
    }

    /// The cubic through the offset end points along the curve's own end
    /// tangents, its handles scaled by how the offset changes the radius.
    private func offsetCandidate(_ d: Double) -> BezierCurve {
        // The normals are the end tangents turned, found once for both.
        let scale = tangentScale
        let t0 = tangent(at: 0, scale: scale)
        let t1 = tangent(at: 1, scale: scale)
        let start = from + t0.perpendicular * d
        let end = to + t1.perpendicular * d
        // Curvature at the ends, B′ × B″ / |B′|³, from the end derivatives.
        let d0 = (control1 - from) * 3
        let d1 = (to - control2) * 3
        let dd0 = (control2 - control1 * 2 + from) * 6
        let dd1 = (to - control2 * 2 + control1) * 6
        @inline(__always) func curvature(_ d: Point, _ dd: Point) -> Double {
            let length = d.length
            return length > 0 ? d.cross(dd) / (length * length * length) : 0
        }
        let startScale = 1 - d * curvature(d0, dd0)
        let endScale = 1 - d * curvature(d1, dd1)
        let scaled = BezierCurve(
            from: start,
            control1: start + (control1 - from) * startScale,
            control2: end + (control2 - to) * endScale,
            to: end
        )
        // Better: handles along the same end tangents, sized so the cubic
        // passes through the true offset at its middle. With handles a·T0
        // and −b·T1, B(½) = (4·start + 4·end + 3a·T0 − 3b·T1) / 8.
        // The middle: B(½) = (P0 + 3·P1 + 3·P2 + P3) / 8, B′(½) = ¾·(P3 + P2 − P1 − P0).
        let middle = (from + (control1 + control2) * 3 + to) * 0.125
        let along = (to + control2 - control1 - from) * 0.75
        let normal =
            along.length > 1e-12 * scale ? along.normalized.perpendicular : tangent(at: 0.5, scale: scale).perpendicular
        let target = (middle + normal * d) * 8 - (start + end) * 4
        let det = t0.cross(t1)
        guard abs(det) > 1e-6 else { return scaled }
        // 3a·T0 − 3b·T1 = target: Cramer's rule.
        let a = target.cross(t1) / (3 * det)
        let b = -t0.cross(target) / (3 * det)
        // Handles running backwards, or far longer than the scaled ones,
        // mean the fit has gone wrong: keep the scaled cubic.
        let scaleA = (control1 - from).length * abs(startScale)
        let scaleB = (control2 - to).length * abs(endScale)
        guard a > 0, b > 0, a < 3 * scaleA + 1e-9, b < 3 * scaleB + 1e-9 else { return scaled }
        return BezierCurve(from: start, control1: start + t0 * a, control2: end - t1 * b, to: end)
    }

    /// Whether the candidate keeps within `accuracy` of the offset: its
    /// distance from the curve, less `|d|`, at a few points, each measured
    /// from the nearest point of the curve found by one Newton step.
    private func offsetWithin(_ candidate: BezierCurve, _ d: Double, _ accuracy: Double) -> Bool {
        // The scale below which `tangent(at:)` stops trusting B′.
        let scale = tangentScale
        // The curve in power form, a·t³ + b·t² + c·t + p0, so each point and
        // derivative is a few multiply-adds.
        let c = (control1 - from) * 3
        let b = (control2 - control1 * 2 + from) * 3
        let a = to - control2 * 3 + control1 * 3 - from
        @inline(__always) func at(_ t: Double) -> Point { ((a * t + b) * t + c) * t + from }
        @inline(__always) func slope(_ t: Double) -> Point { (a * (3 * t) + b * 2) * t + c }
        let samples: FixedArray<Double> = [0.15, 0.3, 0.45, 0.6, 0.75, 0.9]
        for k in samples.indices {
            let s = samples[k]
            let q = candidate.point(at: s)
            let derivative = slope(s)
            let speed = derivative.lengthSquared
            var t = s
            if speed > 0 {
                t = min(1, max(0, s + (q - at(s)).dot(derivative) / speed))
            }
            let base = at(t)
            let offset = q - base
            // On the wrong side of the curve counts in full. Which side is
            // the sign against B′ turned, as `normal(at:)` is unless B′ is
            // too small to trust.
            let along = slope(t)
            let normal = along.length > 1e-12 * scale ? along.perpendicular : tangent(at: t, scale: scale).perpendicular
            let side = offset.dot(normal) * d >= 0 ? 1.0 : -1.0
            if abs(side * offset.length - abs(d)) > accuracy { return false }
        }
        return true
    }
}

extension Roots {
    /// Drops roots at the ends.
    mutating func keepInterior() {
        var kept = Roots()
        for i in 0..<count where self[i] > 1e-9 && self[i] < 1 - 1e-9 {
            kept.appendIfUnit(self[i])
        }
        self = kept
    }
}

// MARK: - Stroker

struct Stroker: ~Copyable {
    let halfWidth: Double
    let cap: BezierPath.LineCap
    let join: BezierPath.LineJoin
    let miterLimit: Double
    let accuracy: Double
    var outline = BezierPath()
    /// Where the outline's pen is, while a loop is open.
    private var pen: Point?
    /// The offsets of one curve, kept to reuse their storage.
    private var offsetScratch: [BezierCurve] = []

    init(halfWidth: Double, cap: BezierPath.LineCap, join: BezierPath.LineJoin, miterLimit: Double, accuracy: Double) {
        self.halfWidth = halfWidth
        self.cap = cap
        self.join = join
        self.miterLimit = miterLimit
        self.accuracy = accuracy
    }

    /// Strokes each subpath; with `closingAll`, as if each ended with Z.
    mutating func addSubpaths(of path: borrowing some SegmentContainer & ~Copyable, closingAll: Bool) {
        let segments = path.segments
        var curves: [BezierCurve] = []
        var start = Point.zero
        var current = Point.zero
        var drew = false

        func finish(closed: Bool, into stroker: inout Stroker) {
            if closed || closingAll, current != start, drew {
                stroker.appendSplitAtCusps(BezierCurve(from: current, to: start), to: &curves)
            }
            if curves.isEmpty {
                if drew && !(closed || closingAll) { stroker.addDot(at: start) }
            } else if closed || closingAll {
                stroker.addClosed(curves)
            } else {
                stroker.addOpen(curves)
            }
            curves.removeAll(keepingCapacity: true)
            drew = false
        }

        for index in segments.indices {
            let segment = segments[index]
            switch segment {
            case let .move(to: p):
                finish(closed: false, into: &self)
                start = p
                current = p
            case .close:
                finish(closed: true, into: &self)
                current = start
            case let .line(to: p):
                appendSplitAtCusps(BezierCurve(from: current, to: p), to: &curves)
                current = p
                drew = true
            case let .quadCurve(to: p, control: c):
                appendSplitAtCusps(BezierCurve(from: current, control: c, to: p), to: &curves)
                current = p
                drew = true
            case let .curve(to: p, control1: c1, control2: c2):
                appendSplitAtCusps(BezierCurve(from: current, control1: c1, control2: c2, to: p), to: &curves)
                current = p
                drew = true
            }
        }
        finish(closed: false, into: &self)
    }

    /// Adds the curve without its zero-length parts, split where it stops
    /// and turns back (a cusp), so the turn gets a join.
    private func appendSplitAtCusps(_ curve: BezierCurve, to curves: inout [BezierCurve]) {
        guard !curve.isPoint else { return }
        if curve.order == .line {
            curves.append(curve)
            return
        }
        let scale = curve.controlScaleExtent
        var previous = 0.0
        let roots = curve.inflections
        for k in 0..<roots.count {
            let t = roots[k]
            guard curve.derivative(at: t).length <= 1e-7 * scale, t > previous else { continue }
            let piece = curve.split(from: previous, to: t)
            if !piece.isPoint { curves.append(piece) }
            previous = t
        }
        let last = previous == 0 ? curve : curve.split(from: previous, to: 1)
        if !last.isPoint { curves.append(last) }
    }

    // MARK: Drawing

    private mutating func moveTo(_ point: Point) {
        outline.move(to: point)
        pen = point
    }

    private mutating func lineTo(_ point: Point) {
        outline.line(to: point)
        pen = point
    }

    private mutating func curveTo(_ point: Point, control1: Point, control2: Point) {
        outline.curve(to: point, control1: control1, control2: control2)
        pen = point
    }

    private mutating func appendCurve(_ curve: BezierCurve) {
        outline.append(curve.segment)
        pen = curve.to
    }

    private mutating func closeLoop() {
        outline.close()
        pen = nil
    }

    // MARK: Subpaths

    private mutating func addOpen(_ curves: [BezierCurve]) {
        var started = false
        addSide(curves, reversed: false, closed: false, started: &started)
        addCap(at: curves[curves.count - 1].to, direction: curves[curves.count - 1].tangent(at: 1))
        addSide(curves, reversed: true, closed: false, started: &started)
        let first = curves[0].reversed()
        addCap(at: first.to, direction: first.tangent(at: 1))
        closeLoop()
    }

    private mutating func addClosed(_ curves: [BezierCurve]) {
        var started = false
        addSide(curves, reversed: false, closed: true, started: &started)
        closeLoop()
        started = false
        addSide(curves, reversed: true, closed: true, started: &started)
        closeLoop()
    }

    /// A zero-length subpath: a dot for round caps, a square for square ones.
    private mutating func addDot(at point: Point) {
        let r = halfWidth
        switch cap {
        case .butt:
            break
        case .round:
            moveTo(point + Point(x: r, y: 0))
            appendArc(center: point, from: Point(x: 1, y: 0), sweep: -2 * Double.pi)
            closeLoop()
        case .square:
            moveTo(point + Point(x: r, y: r))
            lineTo(point + Point(x: r, y: -r))
            lineTo(point + Point(x: -r, y: -r))
            lineTo(point + Point(x: -r, y: r))
            closeLoop()
        }
    }

    /// The offsets on the left of `curves`, joined, or with `reversed`, on
    /// the left of the run traced backwards; for a closed run, also the
    /// join from the last back to the first.
    private mutating func addSide(_ curves: [BezierCurve], reversed: Bool, closed: Bool, started: inout Bool) {
        let count = curves.count
        @inline(__always) func run(_ k: Int) -> BezierCurve {
            reversed ? curves[count - 1 - k].reversed() : curves[k]
        }
        // Taken out while the outline grows, and put back with its storage.
        var offsets = offsetScratch
        offsetScratch = []
        defer { offsetScratch = offsets }
        for index in 0..<count {
            let curve = run(index)
            offsets.removeAll(keepingCapacity: true)
            curve.appendOffset(by: halfWidth, accuracy: accuracy, into: &offsets)
            guard let first = offsets.first else { continue }
            if started {
                connect(to: first.from)
            } else {
                moveTo(first.from)
                started = true
            }
            for offset in offsets { appendCurve(offset) }
            if index < count - 1 {
                addJoin(at: curve.to, from: curve.tangent(at: 1), to: run(index + 1).tangent(at: 0))
            } else if closed {
                addJoin(at: curve.to, from: curve.tangent(at: 1), to: run(0).tangent(at: 0))
            }
        }
    }

    /// A line to `point`, unless already there.
    private mutating func connect(to point: Point) {
        if let last = pen, last.distance(to: point) <= 1e-12 * max(1, abs(point.x), abs(point.y)) { return }
        lineTo(point)
    }

    /// Joins the left offsets of a curve arriving at `vertex` along `incoming`
    /// and one leaving along `outgoing`.
    private mutating func addJoin(at vertex: Point, from incoming: Point, to outgoing: Point) {
        let h = halfWidth
        let na = incoming.perpendicular
        let nb = outgoing.perpendicular
        let end = vertex + nb * h
        let turn = incoming.cross(outgoing)
        let cosine = incoming.dot(outgoing)
        if abs(turn) <= 1e-9 && cosine > 0 {
            connect(to: end)
            return
        }
        if turn > 0 {
            // Turning left: the left side is the inside. Pass through the
            // vertex, so the overlap lies within the stroke.
            connect(to: vertex)
            connect(to: end)
            return
        }
        switch join {
        case .bevel:
            connect(to: end)
        case .miter:
            // The miter's length over the width is 1 / cos(α/2) for a turn of α.
            let half = (1 + cosine) / 2
            if half > 0, 1 / half.squareRoot() <= miterLimit {
                connect(to: vertex + (na + nb) * (h / (1 + na.dot(nb))))
            }
            connect(to: end)
        case .round:
            // Round the outside, clockwise from one normal to the other.
            let angle = atan2(abs(turn), cosine)
            appendArc(center: vertex, from: na, sweep: -angle)
            connect(to: end)
        }
    }

    /// Caps the end of a run arriving at `point` along `direction`, from its
    /// left offset round to its right.
    private mutating func addCap(at point: Point, direction: Point) {
        let h = halfWidth
        let normal = direction.perpendicular
        switch cap {
        case .butt:
            break
        case .square:
            connect(to: point + normal * h + direction * h)
            connect(to: point - normal * h + direction * h)
        case .round:
            appendArc(center: point, from: normal, sweep: -Double.pi)
        }
        connect(to: point - normal * h)
    }

    /// An arc of radius `halfWidth` from the direction `from` (a unit
    /// vector), turning by `sweep` radians (positive anticlockwise in y-up).
    ///
    /// Every arc round a centre is cut from the same four quarter-circle
    /// cubics, so arcs that overlap, as a round join and a round cap at one
    /// point do, coincide exactly rather than nearly, which would leave the
    /// outline crossing itself many times at tiny angles.
    private mutating func appendArc(center: Point, from: Point, sweep: Double) {
        let quarter = Double.pi / 2
        var angle = atan2(from.y, from.x)
        let end = angle + sweep
        let ascending = sweep > 0
        var remaining = abs(sweep)
        while remaining > 1e-12 {
            // The quarter holding the next stretch, and where in it to stop.
            let k = ascending ? (angle / quarter + 1e-12).rounded(.down) : (angle / quarter - 1e-12).rounded(.up) - 1
            let low = k * quarter
            let high = low + quarter
            let stop = ascending ? min(end, high) : max(end, low)
            let curve = quarterArc(center: center, quadrant: Int(k))
            let t0 = parameter(on: curve, center: center, angle: angle - low)
            let t1 = parameter(on: curve, center: center, angle: stop - low)
            let piece = curve.split(from: min(t0, t1), to: max(t0, t1))
            let directed = ascending ? piece : piece.reversed()
            connect(to: directed.from)
            curveTo(directed.to, control1: directed.control1, control2: directed.control2)
            remaining -= abs(stop - angle)
            angle = stop
        }
    }

    /// The cubic for the quarter circle from angle k·90° to (k + 1)·90°, its
    /// ends exactly on the axes.
    ///
    /// Made by the same code as ``BezierPath/Arc``'s pieces, so a round join
    /// or cap coincides exactly with a whole-quarter arc round its centre.
    private func quarterArc(center: Point, quadrant k: Int) -> BezierCurve {
        let quarter = Double.pi / 2
        let frame = ArcFrame(center: center, radii: Point(x: halfWidth, y: halfWidth), axis: Point(x: 1, y: 0))
        return frame.cubic(
            from: BezierPath.Arc.direction(Double(k) * quarter),
            to: BezierPath.Arc.direction(Double(k + 1) * quarter),
            handle: BezierPath.Arc.quarterHandle
        )
    }

    /// The parameter on a quarter arc where its direction from the centre is
    /// `angle` radians past the quarter's start.
    private func parameter(on curve: BezierCurve, center: Point, angle: Double) -> Double {
        if angle <= 1e-12 { return 0 }
        if angle >= Double.pi / 2 - 1e-12 { return 1 }
        let start = curve.from - center
        let target = Point(
            x: start.x * cos(angle) - start.y * sin(angle),
            y: start.x * sin(angle) + start.y * cos(angle)
        )
        // The arc's angle runs nearly in step with t: Newton on the side of
        // the target direction the arc point lies.
        var t = angle / (Double.pi / 2)
        for _ in 0..<6 {
            let g = target.cross(curve.point(at: t) - center)
            let dg = target.cross(curve.derivative(at: t))
            guard dg != 0 else { break }
            t = min(1, max(0, t - g / dg))
        }
        return t
    }
}
