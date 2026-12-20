//
//  BezierPath+Intersection.swift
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

//  Intersections between paths, and of a path with itself.
//
//  Each drawing segment becomes a curve with its box. A uniform grid finds
//  the pairs whose boxes overlap, so the work grows with the number of
//  nearby pairs rather than with every pair.

/// Where two paths meet, or where a path meets itself.
package struct PathIntersection: Hashable, Sendable, BitwiseCopyable {
    /// Location on the path whose method was called. For self-intersections,
    /// the earlier of the two locations.
    package var location1: PathLocation
    /// Location on the other path; for self-intersections, the later one.
    package var location2: PathLocation
    package var point: Point

    package init(location1: PathLocation, location2: PathLocation, point: Point) {
        self.location1 = location1
        self.location2 = location2
        self.point = point
    }
}

package extension SegmentContainer where Self: ~Copyable {

    /// Every point where this path meets `other`, ordered along this path.
    ///
    /// Crossings at a vertex are reported once, at the start of the
    /// following segment. Where segments overlap along a stretch, the ends of
    /// the stretch are reported.
    func intersections(with other: borrowing some SegmentContainer & ~Copyable) -> [PathIntersection] {
        let a = CurveTable(self)
        let b = CurveTable(other)
        var result: [PathIntersection] = []
        guard !a.entries.isEmpty, !b.entries.isEmpty else { return result }

        let split = a.entries.count
        var boxes: [CurveTable.Box] = []
        boxes.reserveCapacity(split + b.entries.count)
        for entry in a.entries { boxes.append(entry.box) }
        for entry in b.entries { boxes.append(entry.box) }
        var hits = IntersectionHits()
        BoxPairs.forEach(boxes, split: split) { i, j in
            hits.removeAll()
            a.intersect(i, with: j - split, of: b, into: &hits)
            for k in 0..<hits.count {
                result.append(a.intersection(hits[k], i, j - split, in: b))
            }
        }
        return BezierPath.merged(result)
    }

    /// Every point where this path crosses or touches itself, each reported
    /// once with `location1 < location2`.
    ///
    /// Joints between consecutive segments don't count, nor does the point
    /// where a closed subpath returns to its start.
    func selfIntersections() -> [PathIntersection] {
        let table = CurveTable(self)
        var result: [PathIntersection] = []
        table.forEachIntersection { first, second, hit in
            result.append(table.intersection(hit, first, second, in: table))
        }

        // Order each pair, then merge as for two paths.
        for k in result.indices where result[k].location2 < result[k].location1 {
            (result[k].location1, result[k].location2) = (result[k].location2, result[k].location1)
        }
        return BezierPath.merged(result.filter { $0.location1 != $0.location2 })
    }
}

extension BezierPath {

    /// Sorts by location and drops repeats: a crossing at a vertex is found
    /// on both segments that meet there, and both normalise to the same
    /// location.
    static func merged(_ intersections: [PathIntersection]) -> [PathIntersection] {
        var sorted = intersections.sorted {
            $0.location1 != $1.location1 ? $0.location1 < $1.location1 : $0.location2 < $1.location2
        }
        guard sorted.count > 1 else { return sorted }
        var kept = 1
        for k in 1..<sorted.count {
            let previous = sorted[kept - 1]
            let current = sorted[k]
            let same =
                previous.location1.segmentIndex == current.location1.segmentIndex
                && previous.location2.segmentIndex == current.location2.segmentIndex
                && abs(previous.location1.t - current.location1.t) <= 1e-12
                && abs(previous.location2.t - current.location2.t) <= 1e-12
            if !same {
                sorted[kept] = current
                kept += 1
            }
        }
        sorted.removeLast(sorted.count - kept)
        return sorted
    }
}

/// A path's drawing segments as curves, with each one's box and the curve
/// that follows it in the same subpath.
struct CurveTable {

    /// Bounds of a curve: tight for curves split into monotone pieces.
    struct Box: BitwiseCopyable {
        var minX, minY, maxX, maxY: Double

        init(minX: Double, minY: Double, maxX: Double, maxY: Double) {
            self.minX = minX
            self.minY = minY
            self.maxX = maxX
            self.maxY = maxY
        }

        init(_ curve: BezierCurve) {
            minX = min4(curve.from.x, curve.control1.x, curve.control2.x, curve.to.x)
            maxX = max4(curve.from.x, curve.control1.x, curve.control2.x, curve.to.x)
            minY = min4(curve.from.y, curve.control1.y, curve.control2.y, curve.to.y)
            maxY = max4(curve.from.y, curve.control1.y, curve.control2.y, curve.to.y)
        }

        init(_ point: Point) {
            minX = point.x
            minY = point.y
            maxX = point.x
            maxY = point.y
        }

        @inline(__always)
        mutating func include(_ p: Point) {
            minX = min(minX, p.x)
            minY = min(minY, p.y)
            maxX = max(maxX, p.x)
            maxY = max(maxY, p.y)
        }

        @inline(__always)
        func overlaps(_ other: Box) -> Bool {
            minX <= other.maxX && other.minX <= maxX && minY <= other.maxY && other.minY <= maxY
        }

        @inline(__always)
        func overlapsY(_ other: Box) -> Bool {
            minY <= other.maxY && other.minY <= maxY
        }
    }

    struct Entry: BitwiseCopyable {
        var curve: BezierCurve
        var box: Box
        var segmentIndex: Int
        /// The next curve of the same subpath, continuing from this one's
        /// end; the first curve again for a closed subpath; or -1.
        var next: Int
        /// Where this curve's monotone pieces start in `pieces`, and how many.
        var pieceStart: Int32
        var pieceCount: Int32
        /// Which path the curve came from, when a table holds two.
        var operand: Int32
    }

    var entries: [Entry] = []
    /// Every curve's monotone pieces, found once rather than per pair.
    var pieces: [CurvePiece] = []

    init() {}

    /// The path's drawing segments.
    init(_ path: borrowing some SegmentContainer & ~Copyable) {
        append(path, operand: 0, closingOpenSubpaths: false)
    }

    /// Adds a path's drawing segments. With `closingOpenSubpaths`, as
    /// filling does, a subpath that ends away from its start gets a closing
    /// line too, with segment index `BezierPath.impliedCloseIndex`.
    ///
    /// Points (zero-length segments) are left out: they meet everything
    /// they touch and cross nothing.
    ///
    /// Segments in `range` only, which must start at the path's start or at
    /// a move; and of those, none in `skipping`, ascending subpath ranges
    /// that start with a move.
    mutating func append(
        _ path: borrowing some SegmentContainer & ~Copyable,
        operand: Int32,
        closingOpenSubpaths: Bool,
        range: Range<Int>? = nil,
        skipping: [Range<Int>] = []
    ) {
        let segments = path.segments
        let range = range ?? segments.indices
        // A curve has a few monotone pieces; a line has none.
        var curves = 0
        for index in range {
            switch segments[index] {
            case .quadCurve, .curve: curves += 1
            case .move, .line, .close: break
            }
        }
        entries.reserveCapacity(entries.count + range.count + 1)
        pieces.reserveCapacity(pieces.count + curves * 3)
        // Whether the subpath being read is left out.
        var skip = 0
        var skipped = false
        func isSkipped(_ index: Int) -> Bool {
            while skip < skipping.count && skipping[skip].upperBound <= index { skip += 1 }
            return skip < skipping.count && skipping[skip].contains(index)
        }
        var current = Point.zero
        var start = Point.zero
        var first = -1
        var last = -1

        func add(_ curve: BezierCurve, _ index: Int) {
            guard !curve.isPoint, !skipped else { return }
            let pieceStart = Int32(pieces.count)
            var box = Box(curve)
            if curve.order != .line {
                MonotonePieces.append(curve, to: &pieces)
                // Tighter than the control points: the pieces' ends, widened
                // by rounding error in splitting.
                box = CurvePiece.bounds(pieces.span.extracting(Int(pieceStart)..<pieces.count))
                let slack = 1e-12 * curve.controlScaleExtent
                box.minX -= slack
                box.minY -= slack
                box.maxX += slack
                box.maxY += slack
            }
            entries.append(
                Entry(
                    curve: curve,
                    box: box,
                    segmentIndex: index,
                    next: -1,
                    pieceStart: pieceStart,
                    pieceCount: Int32(pieces.count) - pieceStart,
                    operand: operand
                )
            )
            let added = entries.count - 1
            if last >= 0 { entries[last].next = added } else { first = added }
            last = added
        }

        func finishSubpath() {
            if closingOpenSubpaths, first >= 0, current != start {
                add(BezierCurve(from: current, to: start), BezierPath.impliedCloseIndex)
            }
            // Closed, by Z or by ending where it began: the last curve hands
            // over to the first.
            if first >= 0, last != first, entries[last].curve.to == entries[first].curve.from {
                entries[last].next = first
            }
            first = -1
            last = -1
        }

        for index in range {
            let segment = segments[index]
            // A move finishes the last subpath, its closing line included,
            // before the new one is checked.
            let isMove = if case .move = segment { true } else { false }
            if !skipping.isEmpty && !isMove { skipped = isSkipped(index) }
            switch segment {
            case let .move(to: p):
                finishSubpath()
                if !skipping.isEmpty { skipped = isSkipped(index) }
                current = p
                start = p
            case let .line(to: p):
                add(BezierCurve(from: current, to: p), index)
                current = p
            case let .quadCurve(to: p, control: c):
                add(BezierCurve(from: current, control: c, to: p), index)
                current = p
            case let .curve(to: p, control1: c1, control2: c2):
                add(BezierCurve(from: current, control1: c1, control2: c2, to: p), index)
                current = p
            case .close:
                if current != start { add(BezierCurve(from: current, to: start), index) }
                current = start
                finishSubpath()
            }
        }
        finishSubpath()
    }

    /// Adds where curve `i` of this table meets curve `j` of `other` to
    /// `hits`, using the pieces each table already holds.
    @inline(__always)
    func intersect(_ i: Int, with j: Int, of other: CurveTable, into hits: inout IntersectionHits) {
        let a = entries[i]
        let b = other.entries[j]
        guard let scale = a.curve.appendSimpleIntersections(with: b.curve, into: &hits) else { return }
        let piecesA = pieces.span.extracting(Int(a.pieceStart)..<Int(a.pieceStart + a.pieceCount))
        let piecesB = other.pieces.span.extracting(Int(b.pieceStart)..<Int(b.pieceStart + b.pieceCount))
        a.curve.appendCurveCurve(b.curve, piecesA, piecesB, scale: scale, into: &hits)
    }

    /// Where two curves of a table meet, as `forEachIntersection` finds.
    struct Hit: BitwiseCopyable {
        var first, second: Int32
        var hit: CurveIntersection
    }

    /// Calls `body` with every pair of curves that meet and where, the
    /// first index no greater than the second: each cubic's own loop, then
    /// pairs whose boxes overlap. The joint where one curve hands over
    /// to the next is left out.
    func forEachIntersection(_ body: (Int, Int, CurveIntersection) -> Void) {
        var loops = false
        for index in entries.indices {
            if let loop = entries[index].curve.selfIntersection {
                body(index, index, loop)
                loops = true
            }
        }
        if entries.count <= BoxPairs.allPairsCount {
            forEachSmallIntersection(body)
            return
        }
        var boxes: [Box] = []
        boxes.reserveCapacity(entries.count)
        for entry in entries { boxes.append(entry.box) }
        // Boxes piled many deep, as nested rings make, mean many pairs to
        // test that may not meet: a sweep may prove none do far sooner.
        if !loops, entries.count >= 64, Self.boxesPileUp(boxes), meetsOnlyAtJoints() { return }
        // Each curve's next, where the two can meet only at their joint:
        // the commonest pair in a polygon, ruled out from a compact array.
        var cleanNext = [Int32](repeating: -1, count: entries.count)
        do {
            var out = cleanNext.mutableSpan
            for index in entries.indices {
                let next = entries[index].next
                if next >= 0, Self.onlyMeetAtJoint(entries[index].curve, entries[next].curve) {
                    out[index] = Int32(next)
                }
            }
        }
        var hits = IntersectionHits()
        BoxPairs.forEach(boxes, split: nil) { first, second in
            if cleanNext[first] == Int32(second) || cleanNext[second] == Int32(first) { return }
            hits.removeAll()
            intersect(first, with: second, of: self, into: &hits)
            for k in 0..<hits.count {
                let hit = hits[k]
                if entries[first].next == second && hit.t1 == 1 && hit.t2 == 0 { continue }
                if entries[second].next == first && hit.t1 == 0 && hit.t2 == 1 { continue }
                body(first, second, hit)
            }
        }
    }

    /// As `forEachIntersection`, after the loops, for a table small enough
    /// to test every pair: in the same order, without arrays.
    private func forEachSmallIntersection(_ body: (Int, Int, CurveIntersection) -> Void) {
        var hits = IntersectionHits()
        // Each entry read whole only for a pair whose boxes overlap.
        for first in entries.indices {
            let a = entries[first]
            for second in (first + 1)..<entries.count {
                guard a.box.overlaps(entries[second].box) else { continue }
                let b = entries[second]
                if a.next == second, Self.onlyMeetAtJoint(a.curve, b.curve) { continue }
                if b.next == first, Self.onlyMeetAtJoint(b.curve, a.curve) { continue }
                hits.removeAll()
                intersect(first, with: second, of: self, into: &hits)
                for k in 0..<hits.count {
                    let hit = hits[k]
                    if a.next == second && hit.t1 == 1 && hit.t2 == 0 { continue }
                    if b.next == first && hit.t1 == 0 && hit.t2 == 1 { continue }
                    body(first, second, hit)
                }
            }
        }
    }

    /// Whether the boxes' areas add up to many times that of the box around
    /// them all.
    static func boxesPileUp(_ boxes: [Box]) -> Bool {
        var minX = Double.infinity, minY = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity
        var total = 0.0
        for box in boxes {
            minX = min(minX, box.minX)
            minY = min(minY, box.minY)
            maxX = max(maxX, box.maxX)
            maxY = max(maxY, box.maxY)
            total += (box.maxX - box.minX) * (box.maxY - box.minY)
        }
        let area = (maxX - minX) * (maxY - minY)
        return area.isFinite && area > 0 && total > 8 * area
    }

    /// Whether two curves, one running on from the other, can meet only at
    /// their joint, which isn't reported: the commonest pair in a path.
    ///
    /// Two lines can't meet elsewhere if the turn there is less than a
    /// right angle and each is longer than the tolerance, as then every
    /// point of one stays further than that from the other. Curves can't
    /// if a line through the joint has each one's other control points
    /// clearly on its own side: their hulls meet only at the joint.
    static func onlyMeetAtJoint(_ first: BezierCurve, _ second: BezierCurve) -> Bool {
        guard first.to == second.from else { return false }
        guard first.order == .line, second.order == .line else { return separatedAtJoint(first, second) }
        let r = first.to - first.from
        let s = second.to - second.from
        guard r.dot(s) > 0 else { return false }
        let tolerance = max(first.controlScale, second.controlScale) * 1e-10
        let floor = 4 * tolerance * tolerance
        return r.lengthSquared > floor && s.lengthSquared > floor
    }

    fileprivate static func separatedAtJoint(_ first: BezierCurve, _ second: BezierCurve) -> Bool {
        let joint = first.to
        // The way each curve leaves the joint: towards its nearest control
        // point elsewhere.
        func leaving(_ a: Point, _ b: Point, _ c: Point) -> Point? {
            let p = a != joint ? a : b != joint ? b : c
            let d = p - joint
            let length = d.length
            return length > 0 ? d / length : nil
        }
        guard let back = leaving(first.control2, first.control1, first.from),
            let ahead = leaving(second.control1, second.control2, second.to)
        else { return false }
        // Across the bisector of the two ways out; none where both leave
        // alike, as at a cusp.
        let across = ahead - back
        let length = across.length
        guard length > 0.1 else { return false }
        let limit = max(first.controlScale, second.controlScale) * 1e-9 * length
        // Points on the joint lie on the line, as the joint does.
        func behind(_ p: Point) -> Bool { p == joint || (p - joint).dot(across) < -limit }
        func beyond(_ p: Point) -> Bool { p == joint || (p - joint).dot(across) > limit }
        return behind(first.from) && behind(first.control1) && behind(first.control2)
            && beyond(second.control1) && beyond(second.control2) && beyond(second.to)
    }

    /// A location, moved from the end of a curve to the start of the next
    /// so that a vertex has one name.
    func location(_ index: Int, _ t: Double) -> PathLocation {
        let entry = entries[index]
        if t == 1, entry.next >= 0 {
            return PathLocation(segmentIndex: entries[entry.next].segmentIndex, t: 0)
        }
        return PathLocation(segmentIndex: entry.segmentIndex, t: t)
    }

    func intersection(_ hit: CurveIntersection, _ i: Int, _ j: Int, in other: CurveTable) -> PathIntersection {
        PathIntersection(location1: location(i, hit.t1), location2: other.location(j, hit.t2), point: hit.point)
    }
}

/// Pairs of boxes that overlap, found with a uniform grid of cells about the
/// size of an average box. Each box is listed in the cells it covers, and a
/// pair is reported only from the cell holding the lower corner of the two
/// boxes' overlap, so once. Boxes spanning many cells are checked against
/// every box instead.
enum BoxPairs {

    /// Boxes this few are tested pair by pair.
    static let allPairsCount = 64

    /// Calls `body(i, j)`, `i < j`, for each overlapping pair; with `split`,
    /// only for pairs with `i < split <= j`.
    static func forEach(_ boxes: [CurveTable.Box], split: Int?, _ body: (Int, Int) -> Void) {
        let n = boxes.count
        guard n > 1 else { return }
        // Few enough to test every pair sooner than build a grid.
        if n <= allPairsCount {
            allPairs(boxes, split: split, body)
            return
        }
        var minX = Double.infinity, minY = Double.infinity
        var maxX = -Double.infinity, maxY = -Double.infinity
        var sizes = 0.0
        for box in boxes {
            minX = min(minX, box.minX)
            minY = min(minY, box.minY)
            maxX = max(maxX, box.maxX)
            maxY = max(maxY, box.maxY)
            sizes += max(box.maxX - box.minX, box.maxY - box.minY)
        }
        guard minX.isFinite, minY.isFinite, maxX.isFinite, maxY.isFinite else {
            allPairs(boxes, split: split, body)
            return
        }
        let width = maxX - minX
        let height = maxY - minY
        // Cells about an average box across, but no more than two per box.
        var size = max(sizes / Double(n), (width * height / Double(2 * n)).squareRoot())
        if !(size > 0) { size = max(width, height, 1) }
        let columns = min(Int(width / size) + 1, 4_096)
        let rows = min(Int(height / size) + 1, 4_096)
        let scaleX = Double(columns) / max(width, 1e-300)
        let scaleY = Double(rows) / max(height, 1e-300)

        @inline(__always)
        func column(_ x: Double) -> Int {
            let c = (x - minX) * scaleX
            return c >= 0 ? (c < Double(columns) ? Int(c) : columns - 1) : 0
        }
        @inline(__always)
        func row(_ y: Double) -> Int {
            let r = (y - minY) * scaleY
            return r >= 0 ? (r < Double(rows) ? Int(r) : rows - 1) : 0
        }

        // Count, then fill: each cell's boxes, as compressed rows. Writes go
        // through spans, which don't check that the arrays are uniquely held.
        let maxCells = 64
        let cellCount = columns * rows
        var counts = [Int32](repeating: 0, count: cellCount + 1)
        var large: [Int] = []
        var isLarge = [Bool](repeating: false, count: n)
        do {
            var counts = counts.mutableSpan
            var isLarge = isLarge.mutableSpan
            for index in 0..<n {
                let box = boxes[index]
                let c0 = column(box.minX), c1 = column(box.maxX)
                let r0 = row(box.minY), r1 = row(box.maxY)
                if (c1 - c0 + 1) * (r1 - r0 + 1) > maxCells {
                    large.append(index)
                    isLarge[index] = true
                    continue
                }
                // Half-open ranges: closed ones iterate through protocol
                // witnesses here.
                for r in r0..<(r1 + 1) {
                    for c in c0..<(c1 + 1) { counts[r * columns + c + 1] += 1 }
                }
            }
            for k in 0..<cellCount { counts[k + 1] += counts[k] }
        }
        var items = [Int32](repeating: 0, count: Int(counts[cellCount]))
        do {
            var fill = counts
            var next = fill.mutableSpan
            var out = items.mutableSpan
            for index in 0..<n where !isLarge[index] {
                let box = boxes[index]
                let (c0, c1) = (column(box.minX), column(box.maxX))
                for r in row(box.minY)..<(row(box.maxY) + 1) {
                    for c in c0..<(c1 + 1) {
                        out[Int(next[r * columns + c])] = Int32(index)
                        next[r * columns + c] += 1
                    }
                }
            }
        }

        for r in 0..<rows {
            for c in 0..<columns {
                let cell = r * columns + c
                let lo = Int(counts[cell])
                let hi = Int(counts[cell + 1])
                guard hi - lo > 1 else { continue }
                for x in lo..<(hi - 1) {
                    let p = Int(items[x])
                    let a = boxes[p]
                    for y in (x + 1)..<hi {
                        let q = Int(items[y])
                        let (i, j) = p < q ? (p, q) : (q, p)
                        if let split, !(i < split && split <= j) { continue }
                        let b = boxes[q]
                        guard a.minX <= b.maxX, b.minX <= a.maxX, a.minY <= b.maxY, b.minY <= a.maxY else { continue }
                        // Report from the cell holding the overlap's lower corner.
                        guard column(max(a.minX, b.minX)) == c, row(max(a.minY, b.minY)) == r else { continue }
                        body(i, j)
                    }
                }
            }
        }

        for p in large {
            let a = boxes[p]
            for q in 0..<n where q != p && !(isLarge[q] && q < p) {
                let (i, j) = p < q ? (p, q) : (q, p)
                if let split, !(i < split && split <= j) { continue }
                let b = boxes[q]
                guard a.minX <= b.maxX, b.minX <= a.maxX, a.minY <= b.maxY, b.minY <= a.maxY else { continue }
                body(i, j)
            }
        }
    }

    fileprivate static func allPairs(_ boxes: [CurveTable.Box], split: Int?, _ body: (Int, Int) -> Void) {
        for i in boxes.indices {
            for j in (i + 1)..<boxes.count {
                if let split, !(i < split && split <= j) { continue }
                let a = boxes[i], b = boxes[j]
                guard a.minX <= b.maxX, b.minX <= a.maxX, a.minY <= b.maxY, b.minY <= a.maxY else { continue }
                body(i, j)
            }
        }
    }
}
