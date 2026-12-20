//
//  BezierPath+Boolean.swift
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

//  Booleans, crossings removed and disjoint components, keeping curves as
//  curves.
//
//  1. Both paths' curves go in one table, each subpath closed as filling
//     closes it, and every crossing between any two curves (and each cubic's
//     own loop) is found with the sweep used for intersections.
//  2. Crossing points become vertices. Vertices closer than a tolerance are
//     merged, so three curves through one point share it exactly.
//  3. Each curve is split at its vertices into pieces. A piece lies on the
//     result's outline if the result is filled on one side of it and not
//     the other. Both sides are tested by winding numbers of each operand at
//     points just off the piece's middle, using a y-band index so each test
//     looks only at curves near that height. Kept pieces are turned so the
//     fill lies on their left; pieces repeated where outlines coincide are
//     kept once.
//  4. Kept pieces are joined end to end into closed loops. Where several
//     leave one vertex, the sharpest left turn is taken, so regions that
//     touch at a point stay separate loops. Neighbouring pieces of the same
//     original curve are joined back into one.

package extension SegmentContainer where Self: ~Copyable {

    /// The area filled by either path.
    func union(
        _ other: borrowing some SegmentContainer & ~Copyable,
        fillRule: BezierPath.FillRule = .nonZero
    ) -> BezierPath {
        BooleanOperation.run(self, other, fillRule: fillRule) { $0 || $1 }
    }

    /// The area filled by both paths.
    func intersection(
        _ other: borrowing some SegmentContainer & ~Copyable,
        fillRule: BezierPath.FillRule = .nonZero
    ) -> BezierPath {
        BooleanOperation.run(self, other, fillRule: fillRule) { $0 && $1 }
    }

    /// The area filled by this path and not by `other`.
    func subtracting(
        _ other: borrowing some SegmentContainer & ~Copyable,
        fillRule: BezierPath.FillRule = .nonZero
    ) -> BezierPath {
        BooleanOperation.run(self, other, fillRule: fillRule) { $0 && !$1 }
    }

    /// The area filled by exactly one of the paths.
    func symmetricDifference(
        _ other: borrowing some SegmentContainer & ~Copyable,
        fillRule: BezierPath.FillRule = .nonZero
    ) -> BezierPath {
        BooleanOperation.run(self, other, fillRule: fillRule) { $0 != $1 }
    }

    /// The same filled area, outlined without crossings or overlaps: every
    /// point inside has winding number 1 and every point outside 0, under
    /// either fill rule. Outer loops run counter-clockwise in a y-up system
    /// (clockwise on screen) and holes the other way.
    func normalized(fillRule: BezierPath.FillRule = .nonZero) -> BezierPath {
        BooleanOperation.run(self, BezierPath(), fillRule: fillRule) { a, _ in a }
    }

    /// The filled area as separate pieces that don't touch except at single
    /// points: each is one outer loop with any holes inside it, normalized.
    func componentsSeparated(fillRule: BezierPath.FillRule = .nonZero) -> UniqueArray<BezierPath> {
        let loops = BooleanOperation.loops(self, BezierPath(), fillRule: fillRule) { a, _ in a }
        // Each hole's parent is the outer loop directly around it.
        let (parents, areas) = ContourNesting.parents(loops)
        var outers = loops.indices.filter { areas[$0] > 0 }
        outers.sort { areas[$0] > areas[$1] }
        var holeStart = [Int](repeating: 0, count: loops.count + 1)
        for (loop, parent) in parents.enumerated() where areas[loop] <= 0 && parent >= 0 { holeStart[parent + 1] += 1 }
        for k in 0..<loops.count { holeStart[k + 1] += holeStart[k] }
        var holes = [Int](repeating: 0, count: holeStart[loops.count])
        var fill = holeStart
        for (loop, parent) in parents.enumerated() where areas[loop] <= 0 && parent >= 0 {
            holes[fill[parent]] = loop
            fill[parent] += 1
        }

        var components = UniqueArray<BezierPath>(capacity: outers.count)
        for outer in outers {
            var path = BezierPath()
            loops[outer].append(to: &path)
            for k in holeStart[outer]..<holeStart[outer + 1] {
                loops[holes[k]].append(to: &path)
            }
            components.append(path)
        }
        return components
    }
}

// MARK: - Engine

enum BooleanOperation {

    static func run(
        _ a: borrowing some SegmentContainer & ~Copyable,
        _ b: borrowing some SegmentContainer & ~Copyable,
        fillRule: BezierPath.FillRule,
        _ keep: (Bool, Bool) -> Bool
    ) -> BezierPath {
        let loops = loops(a, b, fillRule: fillRule, keep)
        var path = BezierPath()
        for loop in loops { loop.append(to: &path) }
        return path
    }

    /// The result's outline as closed loops, fill on the left of each.
    static func loops(
        _ a: borrowing some SegmentContainer & ~Copyable,
        _ b: borrowing some SegmentContainer & ~Copyable,
        fillRule: BezierPath.FillRule,
        _ keep: (Bool, Bool) -> Bool
    ) -> [OutlineLoop] {
        loops(a, b) { keep(fillRule.isInside($0), fillRule.isInside($1)) }
    }

    /// The outline of where `keep` holds for the two paths' winding
    /// numbers, as closed loops with that region on the left of each.
    /// `keep(0, 0)` must be false: the result is bounded.
    static func loops(
        _ a: borrowing some SegmentContainer & ~Copyable,
        _ b: borrowing some SegmentContainer & ~Copyable,
        windings keep: (Int, Int) -> Bool
    ) -> [OutlineLoop] {
        var loops: [OutlineLoop] = []
        var skipA: [Range<Int>] = []
        var skipB: [Range<Int>] = []
        // Only where neither path fills can be left unfilled.
        if !keep(0, 0) {
            passIsolated(a, b, keep, loops: &loops, skipA: &skipA, skipB: &skipB)
        }

        var table = CurveTable()
        table.append(a, operand: 0, closingOpenSubpaths: true, skipping: skipA)
        table.append(b, operand: 1, closingOpenSubpaths: true, skipping: skipB)
        guard !table.entries.isEmpty else { return loops }

        // Polygons take the leaner engine, unless it can't be sure.
        if var lines = LineGraph(table: table), let found = lines.loops(keep) {
            if loops.isEmpty { return found }
            loops.append(contentsOf: found)
            return loops
        }
        var graph = PieceGraph(table: table)
        graph.split()
        graph.classify(keep)
        if loops.isEmpty { return graph.assemble() }
        loops.append(contentsOf: graph.assemble())
        return loops
    }

    /// As `loops(_:_:windings:)`, for curves already in a table with where
    /// they meet, as `CurveTable.forEachIntersection` found them: that pass
    /// isn't run again.
    static func loops(
        _ table: CurveTable,
        hits: [CurveTable.Hit],
        windings keep: (Int, Int) -> Bool
    ) -> [OutlineLoop] {
        guard !table.entries.isEmpty else { return [] }
        var graph = PieceGraph(table: table)
        graph.split(hits: hits)
        graph.classify(keep)
        return graph.assemble()
    }

    /// Hands a subpath whose box meets no other subpath's, in either path,
    /// straight to the result, when it doesn't cross itself: nothing else
    /// can change what it encloses. It's kept, turned to run
    /// counter-clockwise, when what it encloses is kept, and left out of
    /// the rest of the work either way.
    fileprivate struct IsolatedCandidate {
        var range: Range<Int>
        var operand: Int32
        var moved: Bool
    }

    fileprivate static func passIsolated(
        _ a: borrowing some SegmentContainer & ~Copyable,
        _ b: borrowing some SegmentContainer & ~Copyable,
        _ keep: (Int, Int) -> Bool,
        loops: inout [OutlineLoop],
        skipA: inout [Range<Int>],
        skipB: inout [Range<Int>]
    ) {
        var candidates: [IsolatedCandidate] = []
        var boxes: [CurveTable.Box] = []
        func collect(_ path: borrowing some SegmentContainer & ~Copyable, _ operand: Int32) {
            path.forEachSubpath { range, box, moved in
                // A lone move draws nothing.
                if moved && range.count == 1 { return }
                candidates.append(IsolatedCandidate(range: range, operand: operand, moved: moved))
                boxes.append(box)
            }
        }
        collect(a, 0)
        collect(b, 1)
        guard !candidates.isEmpty else { return }

        var isolated = [Bool](repeating: true, count: candidates.count)
        BoxPairs.forEach(boxes, split: nil) { i, j in
            isolated[i] = false
            isolated[j] = false
        }

        var scratch = CurveTable()
        var hits = IntersectionHits()
        for (k, candidate) in candidates.enumerated() where isolated[k] && candidate.moved {
            // Small subpaths only: checking that a large one doesn't cross
            // itself is the full work anyway.
            guard candidate.range.count <= 33 else { continue }
            scratch.entries.removeAll(keepingCapacity: true)
            scratch.pieces.removeAll(keepingCapacity: true)
            if candidate.operand == 0 {
                scratch.append(a, operand: 0, closingOpenSubpaths: true, range: candidate.range)
            } else {
                scratch.append(b, operand: 1, closingOpenSubpaths: true, range: candidate.range)
            }
            guard let area = simpleLoopArea(scratch, hits: &hits) else { continue }
            let winding = area > 0 ? 1 : -1
            let kept =
                candidate.operand == 0
                ? keep(winding, 0)
                : keep(0, winding)
            if kept {
                var curves: [BezierCurve] = []
                curves.reserveCapacity(scratch.entries.count)
                if area > 0 {
                    for entry in scratch.entries { curves.append(entry.curve) }
                } else {
                    for entry in scratch.entries.reversed() { curves.append(entry.curve.reversed()) }
                }
                var loop = OutlineLoop(curves: curves)
                loop.isolated = true
                loops.append(loop)
            }
            if candidate.operand == 0 {
                skipA.append(candidate.range)
            } else {
                skipB.append(candidate.range)
            }
        }
    }

    /// The signed area of a table holding one closed loop that meets itself
    /// only where each curve hands over to the next; nil for any other.
    fileprivate static func simpleLoopArea(_ table: CurveTable, hits: inout IntersectionHits) -> Double? {
        let entries = table.entries
        guard entries.count >= 2, entries[entries.count - 1].next == 0 else { return nil }
        var area = 0.0
        var extent = 0.0
        for entry in entries {
            if entry.curve.selfIntersection != nil { return nil }
            area += entry.curve.signedAreaContribution
            extent = max(extent, entry.box.maxX - entry.box.minX, entry.box.maxY - entry.box.minY)
        }
        // Nearly flat: overlapping itself, perhaps, where crossings aren't
        // found.
        guard abs(area) > 1e-9 * extent * extent else { return nil }
        for i in entries.indices {
            for j in (i + 1)..<entries.count where entries[i].box.overlaps(entries[j].box) {
                hits.removeAll()
                table.intersect(i, with: j, of: table, into: &hits)
                for h in 0..<hits.count {
                    let hit = hits[h]
                    if entries[i].next == j && hit.t1 == 1 && hit.t2 == 0 { continue }
                    if entries[j].next == i && hit.t1 == 0 && hit.t2 == 1 { continue }
                    return nil
                }
            }
        }
        return area
    }
}

/// A closed loop of the result's outline.
struct OutlineLoop {
    var curves: [BezierCurve]
    /// Whether no other loop's box meets this one's, so it has no parent
    /// or children.
    var isolated = false

    /// The curves in order, with lines bridging any gaps between them,
    /// including the one back to the start.
    init(curves: [BezierCurve]) {
        var bridged: [BezierCurve] = []
        bridged.reserveCapacity(curves.count)
        for curve in curves {
            if let last = bridged.last, last.to != curve.from {
                bridged.append(BezierCurve(from: last.to, to: curve.from))
            }
            bridged.append(curve)
        }
        if let first = bridged.first, let last = bridged.last, last.to != first.from {
            bridged.append(BezierCurve(from: last.to, to: first.from))
        }
        self.curves = bridged
    }

    /// Signed area: positive for counter-clockwise loops in a y-up system.
    var area: Double {
        var total = 0.0
        for curve in curves { total += curve.signedAreaContribution }
        return total
    }

    /// A point on the loop, away from its vertices.
    var probe: Point {
        curves[0].point(at: 0.5)
    }

    func winding(at point: Point) -> Int {
        var winding = 0
        for curve in curves { winding += WindingRay.curve(curve, point) }
        return winding
    }

    /// A point `reach` to the right of the loop, beside the middle of its
    /// largest curve, or nil if no curve has a direction there.
    func pointOnRight(reach: Double) -> Point? {
        var best = -1
        var size = 0.0
        for (k, curve) in curves.enumerated() {
            let extent = curve.controlScaleExtent
            if extent > size {
                size = extent
                best = k
            }
        }
        guard best >= 0 else { return nil }
        let curve = curves[best]
        let normal = curve.normal(at: 0.5)
        guard normal.x.isFinite, normal.lengthSquared > 0 else { return nil }
        return curve.point(at: 0.5) - normal * min(reach, 0.25 * size)
    }

    /// The same loop run the other way.
    var reversed: OutlineLoop {
        var loop = self
        loop.curves = curves.reversed().map { $0.reversed() }
        return loop
    }

    func append(to path: inout BezierPath) {
        guard let first = curves.first else { return }
        path.move(to: first.from)
        for (index, curve) in curves.enumerated() {
            // Z draws the final line back to the start.
            if index == curves.count - 1 && curve.order == .line { break }
            path.append(curve.segment)
        }
        path.close()
    }
}

extension BezierCurve {

    /// This curve's share of the area of a closed loop, ½∮(x dy − y dx):
    /// for a cubic, integrated in closed form over its control points.
    var signedAreaContribution: Double {
        if order == .line { return from.cross(to) / 2 }
        let (p0, p1, p2, p3) = (from, control1, control2, to)
        let ends = 6 * (p0.cross(p1) + p2.cross(p3))
        let middle = 3 * (p0.cross(p2) + p1.cross(p2) + p1.cross(p3))
        return (ends + middle + p0.cross(p3)) / 20
    }
}

/// Every curve split at every vertex, then classified and joined.
struct PieceGraph {

    struct Piece {
        var curve: BezierCurve
        var entry: Int
        /// Parameters on the entry's curve, in the piece's direction.
        var t0, t1: Double
        var start, end: Int
        var kept = false
    }

    let table: CurveTable
    var vertices = VertexSet()
    var entryStart: [Int] = []
    var entryEnd: [Int] = []
    var pieces: [Piece] = []
    let scale: Double

    init(table: CurveTable) {
        self.table = table
        var scale = 0.0
        for entry in table.entries { scale = max(scale, entry.curve.controlScale) }
        self.scale = max(scale, 1e-300)
    }

    // MARK: Splitting

    /// Splits every curve where curves meet: at `hits`, when the table's
    /// intersections were found already.
    mutating func split(hits: [CurveTable.Hit]? = nil) {
        let entries = table.entries
        entryStart.reserveCapacity(entries.count)
        entryEnd.reserveCapacity(entries.count)
        // Two ends a curve and a point a meeting, at most.
        vertices.reserveCapacity(2 * entries.count + (hits?.count ?? 0))
        for (index, entry) in entries.enumerated() {
            // A curve starting where the one before ended shares its vertex.
            if index > 0, entries[index - 1].curve.to == entry.curve.from {
                entryStart.append(entryEnd[index - 1])
            } else {
                entryStart.append(vertices.add(entry.curve.from))
            }
            entryEnd.append(vertices.add(entry.curve.to))
        }

        struct Split { var entry: Int; var t: Double; var vertex: Int }
        var splits: [Split] = []
        if let hits { splits.reserveCapacity(2 * hits.count) }

        func record(_ entry: Int, _ t: Double, _ vertex: Int, into vertices: inout VertexSet) {
            if t == 0 {
                vertices.union(vertex, entryStart[entry])
            } else if t == 1 {
                vertices.union(vertex, entryEnd[entry])
            } else {
                splits.append(Split(entry: entry, t: t, vertex: vertex))
            }
        }

        var found = VertexSet()
        swap(&found, &vertices)
        if let hits {
            for meeting in hits {
                let vertex = found.add(meeting.hit.point)
                record(Int(meeting.first), meeting.hit.t1, vertex, into: &found)
                record(Int(meeting.second), meeting.hit.t2, vertex, into: &found)
            }
        } else {
            table.forEachIntersection { i, j, hit in
                let vertex = found.add(hit.point)
                record(i, hit.t1, vertex, into: &found)
                record(j, hit.t2, vertex, into: &found)
            }
        }
        swap(&found, &vertices)
        vertices.mergeNearby(tolerance: scale * 1e-9)
        pieces.reserveCapacity(entries.count + splits.count)

        // By entry, through buckets, then by parameter within each.
        var bucket = [Int](repeating: 0, count: entries.count + 1)
        for split in splits { bucket[split.entry + 1] += 1 }
        for e in 0..<entries.count { bucket[e + 1] += bucket[e] }
        var bySplit = splits
        var fill = bucket
        for split in splits {
            bySplit[fill[split.entry]] = split
            fill[split.entry] += 1
        }
        splits = bySplit
        for e in 0..<entries.count where bucket[e + 1] - bucket[e] > 1 {
            let range = bucket[e]..<bucket[e + 1]
            if range.count > 16 {
                splits[range].sort { $0.t < $1.t }
                continue
            }
            for i in (range.lowerBound + 1)..<range.upperBound {
                let split = splits[i]
                var j = i
                while j > range.lowerBound && splits[j - 1].t > split.t {
                    splits[j] = splits[j - 1]
                    j -= 1
                }
                splits[j] = split
            }
        }
        var k = 0
        for index in entries.indices {
            var t0 = 0.0
            var v0 = vertices.root(entryStart[index])
            while k < splits.count && splits[k].entry == index {
                let split = splits[k]
                k += 1
                let v = vertices.root(split.vertex)
                // A split merged into the previous vertex adds nothing, but a
                // loop back to it does.
                guard split.t > t0, v != v0 || !isTiny(index, t0, split.t) else { continue }
                addPiece(index, t0, split.t, v0, v)
                t0 = split.t
                v0 = v
            }
            let end = vertices.root(entryEnd[index])
            if t0 == 0 || end != v0 || !isTiny(index, t0, 1) {
                addPiece(index, t0, 1, v0, end)
            } else if let last = pieces.indices.last, pieces[last].entry == index {
                // The last split merged with the end: stretch the last piece.
                pieces[last].t1 = 1
                pieces[last].end = end
                pieces[last].curve = makeCurve(index, pieces[last].t0, 1, pieces[last].start, end)
            }
        }
    }

    /// Whether the part of an entry's curve between two parameters is too
    /// small to matter.
    func isTiny(_ entry: Int, _ t0: Double, _ t1: Double) -> Bool {
        table.entries[entry].curve.split(from: t0, to: t1).controlScaleExtent <= scale * 1e-9
    }

    /// The part of an entry's curve between two parameters, with its ends
    /// moved exactly onto its vertices.
    func makeCurve(_ entry: Int, _ t0: Double, _ t1: Double, _ start: Int, _ end: Int) -> BezierCurve {
        let original = table.entries[entry].curve
        let part = (t0 == 0 && t1 == 1) ? original : original.split(from: t0, to: t1)
        let from = vertices.point(start)
        let to = vertices.point(end)
        switch part.order {
        case .line:
            return BezierCurve(from: from, to: to)
        case .quadratic:
            return BezierCurve(from: from, control: part.quadraticControl, to: to)
        case .cubic:
            return BezierCurve(from: from, control1: part.control1, control2: part.control2, to: to)
        }
    }

    private mutating func addPiece(_ entry: Int, _ t0: Double, _ t1: Double, _ start: Int, _ end: Int) {
        let curve = makeCurve(entry, t0, t1, start, end)
        // A piece that starts and ends at one vertex is only worth keeping if
        // it goes somewhere: a whole loop.
        if start == end && curve.controlScaleExtent <= scale * 1e-9 { return }
        pieces.append(Piece(curve: curve, entry: entry, t0: t0, t1: t1, start: start, end: end))
    }

    // MARK: Classification

    mutating func classify(_ keep: (Int, Int) -> Bool) {
        let sides = sides()
        self.keep(sides, keep)
    }

    /// The winding numbers of both operands just left of each group of
    /// coincident pieces, which `keep(_:_:)` keeps by, and the groups.
    struct Sides {
        var groups: CoincidentGroups
        var left: [(Int, Int)?]
    }

    func sides() -> Sides {
        let index = WindingIndex(table)
        let offset = scale * 1e-7
        let tolerance = scale * 1e-7

        let groups = coincidentGroups(tolerance: tolerance)
        let single = groups.single

        // The winding numbers just left of each piece: tested afresh, or
        // carried along the path from the piece before. Carried through a
        // corner, they may be wrong where other curves pass within rounding
        // of it, between the tests either side; so a run that turns a
        // corner is checked by a test where it ends, and tested afresh if
        // the two disagree.
        let incidence = Incidence(pieces, vertexCount: vertices.count)
        var left = [(Int, Int)?](repeating: nil, count: pieces.count)
        var runStart = -1
        var cornered = false
        func check(_ last: Int, carried: (Int, Int)?, tested: (Int, Int)?) {
            if cornered, let carried, let tested, carried != tested {
                for j in runStart...last { left[j] = windingsLeft(of: j, index: index, offset: offset) }
            }
            runStart = -1
            cornered = false
        }
        for k in pieces.indices {
            var next: (windings: (Int, Int), corner: Bool)?
            if k > 0, single[k], single[k - 1], let before = left[k - 1] {
                next = carry(before, from: k - 1, to: k, incidence)
            }
            // Checked runs may run longer.
            if let next, runStart < 0 || k - runStart < (cornered || next.corner ? 64 : 16) {
                left[k] = next.windings
                if runStart < 0 { runStart = k }
                if next.corner { cornered = true }
                continue
            }
            let tested = windingsLeft(of: k, index: index, offset: offset)
            left[k] = tested
            guard runStart >= 0 else { continue }
            if !cornered {
                runStart = -1
            } else if let next {
                // The run reaches this piece: compare here.
                check(k - 1, carried: next.windings, tested: tested)
            } else {
                // The run ends at the piece before: test it there.
                check(k - 1, carried: left[k - 1], tested: windingsLeft(of: k - 1, index: index, offset: offset))
            }
        }
        if runStart >= 0, cornered, let last = pieces.indices.last {
            check(last, carried: left[last], tested: windingsLeft(of: last, index: index, offset: offset))
        }
        return Sides(groups: groups, left: left)
    }

    /// Keeps each group of pieces that has `keep` holding on one side and
    /// not the other, turned so that side lies on its left.
    mutating func keep(_ sides: Sides, _ keep: (Int, Int) -> Bool) {
        for g in 0..<sides.groups.count {
            let group = sides.groups[g]
            classifyGroup(group, left: sides.left[Int(group[group.startIndex])], keep)
        }
    }

    /// Whether `test` holds for the windings either side of any piece.
    func anySide(_ sides: Sides, where test: (Int, Int) -> Bool) -> Bool {
        for g in 0..<sides.groups.count {
            let group = sides.groups[g]
            guard let left = sides.left[Int(group[group.startIndex])] else { continue }
            let right = windingsRight(of: group, left: left)
            if test(left.0, left.1) || test(right.0, right.1) { return true }
        }
        return false
    }

    /// The windings right of a group, from those left of it: crossing it
    /// changes each operand's winding by the pieces of that operand running
    /// the same way, less those running against.
    private func windingsRight(of group: ArraySlice<Int32>, left: (Int, Int)) -> (Int, Int) {
        let lead = pieces[Int(group[group.startIndex])]
        var right = left
        for member in group {
            let piece = pieces[Int(member)]
            let along =
                piece.start != piece.end
                ? piece.start == lead.start
                : piece.curve.tangent(at: 0).dot(lead.curve.tangent(at: 0)) > 0
            let step = along ? 1 : -1
            if table.entries[piece.entry].operand == 0 { right.0 -= step } else { right.1 -= step }
        }
        return right
    }

    /// Pieces that coincide: the same ends, and middles within
    /// `tolerance`. Bucketed by lower vertex, then compared within each
    /// bucket. Also whether each group's lead piece stands alone.
    func coincidentGroups(tolerance: Double) -> CoincidentGroups {
        let vertexCount = vertices.count
        var bucketStart = [Int32](repeating: 0, count: vertexCount + 1)
        for piece in pieces { bucketStart[min(piece.start, piece.end) + 1] += 1 }
        for v in 0..<vertexCount { bucketStart[v + 1] += bucketStart[v] }
        var bucket = [Int32](repeating: 0, count: pieces.count)
        var fill = bucketStart
        for (k, piece) in pieces.enumerated() {
            let v = min(piece.start, piece.end)
            bucket[Int(fill[v])] = Int32(k)
            fill[v] += 1
        }

        var groups = CoincidentGroups(single: [Bool](repeating: false, count: pieces.count))
        groups.members.reserveCapacity(pieces.count)
        groups.start.reserveCapacity(pieces.count + 1)
        var done = [Bool](repeating: false, count: pieces.count)
        for v in 0..<vertexCount {
            let lo = Int(bucketStart[v])
            let hi = Int(bucketStart[v + 1])
            for i in lo..<hi where !done[Int(bucket[i])] {
                let first = Int(bucket[i])
                done[first] = true
                groups.members.append(Int32(first))
                if hi - i > 1 {
                    let other = max(pieces[first].start, pieces[first].end)
                    let middle = pieces[first].curve.point(at: 0.5)
                    for j in (i + 1)..<hi {
                        let k = Int(bucket[j])
                        guard !done[k], max(pieces[k].start, pieces[k].end) == other,
                            pieces[k].curve.point(at: 0.5).distance(to: middle) <= tolerance
                        else { continue }
                        groups.members.append(Int32(k))
                        done[k] = true
                    }
                }
                groups.single[first] = groups.members.count - Int(groups.start[groups.start.count - 1]) == 1
                groups.start.append(Int32(groups.members.count))
            }
        }
        return groups
    }

    /// Pieces grouped where they coincide, stored flat: group `g` is
    /// `members[start[g]..<start[g + 1]]`, its lead piece first.
    struct CoincidentGroups {
        var start: [Int32] = [0]
        var members: [Int32] = []
        /// Per piece: whether it leads a group of one.
        var single: [Bool]

        var count: Int { start.count - 1 }

        subscript(g: Int) -> ArraySlice<Int32> {
            members[Int(start[g])..<Int(start[g + 1])]
        }
    }

    /// The pieces meeting at each vertex.
    private struct Incidence {
        var start: [Int32]
        var items: [Int32]

        init(_ pieces: [Piece], vertexCount: Int) {
            start = [Int32](repeating: 0, count: vertexCount + 1)
            for piece in pieces {
                start[piece.start + 1] += 1
                start[piece.end + 1] += 1
            }
            for v in 0..<vertexCount { start[v + 1] += start[v] }
            items = [Int32](repeating: 0, count: Int(start[vertexCount]))
            var fill = start
            for (k, piece) in pieces.enumerated() {
                items[Int(fill[piece.start])] = Int32(k)
                fill[piece.start] += 1
                items[Int(fill[piece.end])] = Int32(k)
                fill[piece.end] += 1
            }
        }

        func count(_ v: Int) -> Int { Int(start[v + 1] - start[v]) }
    }

    /// The windings left of piece `b`, from those left of `a`, the piece
    /// before it on the path: unchanged through a vertex only they meet; at
    /// a clean crossing of one other curve, changed by one for its operand,
    /// up or down as it crosses. Nil where the vertex is anything else.
    private func carry(
        _ windings: (Int, Int),
        from a: Int,
        to b: Int,
        _ incidence: Incidence
    ) -> (windings: (Int, Int), corner: Bool)? {
        let pa = pieces[a]
        let pb = pieces[b]
        let vertex = pb.start
        guard pa.end == vertex, pa.start != pa.end, pb.start != pb.end else { return nil }
        guard pa.entry == pb.entry || table.entries[pa.entry].next == pb.entry else { return nil }
        switch incidence.count(vertex) {
        case 2:
            return (windings, pa.curve.tangent(at: 1).dot(pb.curve.tangent(at: 0)) <= 0.999)
        case 4:
            // The other curve passing through: one piece arriving, one leaving.
            var arriving = -1
            var leaving = -1
            let first = Int(incidence.start[vertex])
            for i in first..<(first + 4) {
                let k = Int(incidence.items[i])
                guard k != a && k != b else { continue }
                let piece = pieces[k]
                guard piece.start != piece.end else { return nil }
                if piece.end == vertex { arriving = k } else { leaving = k }
            }
            guard arriving >= 0, leaving >= 0 else { return nil }
            let operand = table.entries[pieces[arriving].entry].operand
            guard table.entries[pieces[leaving].entry].operand == operand else { return nil }
            // Both smooth through the vertex, and crossing cleanly.
            let along = pa.curve.tangent(at: 1)
            let alongNext = pb.curve.tangent(at: 0)
            let other = pieces[arriving].curve.tangent(at: 1)
            let otherNext = pieces[leaving].curve.tangent(at: 0)
            guard along.dot(alongNext) > 0.999, other.dot(otherNext) > 0.999 else { return nil }
            let crossing = other.cross(along)
            guard abs(crossing) > 0.01, other.cross(alongNext) * crossing > 0 else { return nil }
            // Past the vertex, the left side lies left of the other curve
            // when it crosses from right to left.
            let step = crossing > 0 ? 1 : -1
            return (operand == 0 ? (windings.0 + step, windings.1) : (windings.0, windings.1 + step), false)
        default:
            return nil
        }
    }

    /// The windings just left of a piece, tested at a point beside it.
    private func windingsLeft(of k: Int, index: WindingIndex, offset: Double) -> (Int, Int)? {
        let curve = pieces[k].curve
        // Test where the curve moves fastest of a few points near the
        // middle, so a cusp there doesn't spoil the test.
        var t = 0.5
        var speed = curve.derivative(at: 0.5).lengthSquared
        let extent = curve.controlScaleExtent
        for candidate in [0.375, 0.625, 0.25, 0.75] where speed < 1e-6 * extent * extent {
            let s = curve.derivative(at: candidate).lengthSquared
            if s > speed {
                t = candidate
                speed = s
            }
        }
        let normal = curve.normal(at: t)
        guard normal.x.isFinite, normal.lengthSquared > 0 else { return nil }
        // The normal points left of the direction of travel. A piece much
        // shorter than the usual offset is tested closer in, so the test
        // stays beside it.
        let reach = min(offset, max(0.25 * extent, offset * 1e-5))
        return index.windings(at: curve.point(at: t) + normal * reach)
    }

    /// Classifies coincident pieces together.
    private mutating func classifyGroup(
        _ group: ArraySlice<Int32>,
        left: (Int, Int)?,
        _ keep: (Int, Int) -> Bool
    ) {
        guard let left else { return }
        let curve = pieces[Int(group[group.startIndex])].curve
        let right = windingsRight(of: group, left: left)
        let fillLeft = keep(left.0, left.1)
        let fillRight = keep(right.0, right.1)
        guard fillLeft != fillRight else { return }

        // Keep one, turned so the fill lies on its left.
        let k = Int(group[group.startIndex])
        pieces[k].kept = true
        if !fillLeft {
            pieces[k].curve = curve.reversed()
            (pieces[k].t0, pieces[k].t1) = (pieces[k].t1, pieces[k].t0)
            (pieces[k].start, pieces[k].end) = (pieces[k].end, pieces[k].start)
        }
    }

    // MARK: Assembly

    func assemble() -> [OutlineLoop] {
        let kept = pieces.indices.filter { pieces[$0].kept }
        guard !kept.isEmpty else { return [] }

        // Pieces leaving each vertex, as compressed rows.
        var outgoingStart = [Int](repeating: 0, count: vertices.count + 1)
        for k in kept { outgoingStart[pieces[k].start + 1] += 1 }
        for v in 0..<vertices.count { outgoingStart[v + 1] += outgoingStart[v] }
        var outgoing = [Int](repeating: 0, count: kept.count)
        var fill = outgoingStart
        for k in kept {
            outgoing[fill[pieces[k].start]] = k
            fill[pieces[k].start] += 1
        }

        var used = [Bool](repeating: false, count: pieces.count)
        var loops: [OutlineLoop] = []
        var chains: [[Int]] = []
        var loop: [Int] = []
        for first in kept where !used[first] {
            loop.removeAll(keepingCapacity: true)
            loop.append(first)
            used[first] = true
            var current = first
            var closed = true
            while pieces[current].end != pieces[first].start {
                let end = pieces[current].end
                guard
                    let next = nextPiece(
                        after: current,
                        from: outgoing[outgoingStart[end]..<outgoingStart[end + 1]],
                        used: used
                    )
                else {
                    closed = false
                    break
                }
                used[next] = true
                loop.append(next)
                current = next
            }
            if closed {
                loops.append(OutlineLoop(curves: joined(loop)))
            } else {
                chains.append(loop)
            }
        }
        for loop in closeChains(chains) {
            loops.append(OutlineLoop(curves: joined(loop)))
        }
        return loops
    }

    /// Walks that ran into a dead end, where rounding left a vertex with
    /// more pieces arriving than leaving, made into loops: first by joining
    /// chains that meet end to start, then each to the chain starting
    /// nearest its end, which bridges the gap with a line.
    private func closeChains(_ chains: [[Int]]) -> [[Int]] {
        guard !chains.isEmpty else { return [] }
        var chains = chains
        var alive = [Bool](repeating: true, count: chains.count)
        var loops: [[Int]] = []

        func start(_ c: Int) -> Int { pieces[chains[c][0]].start }
        func end(_ c: Int) -> Int { pieces[chains[c][chains[c].count - 1]].end }

        // Chains by start vertex, to join those that meet exactly.
        var startingAt: [Int: [Int]] = [:]
        for c in chains.indices { startingAt[start(c), default: []].append(c) }
        for c in chains.indices where alive[c] {
            while end(c) != start(c) {
                guard let d = startingAt[end(c)]?.first(where: { $0 != c && alive[$0] }) else { break }
                alive[d] = false
                chains[c] += chains[d]
            }
            if end(c) == start(c) {
                alive[c] = false
                loops.append(chains[c])
            }
        }

        // Bridge the rest: each to the open chain starting nearest its end,
        // itself included, which closes it.
        while let c = alive.firstIndex(of: true) {
            let point = vertices.point(end(c))
            var best = c
            var bestDistance = vertices.point(start(c)).distance(to: point)
            for d in chains.indices where alive[d] && d != c {
                let distance = vertices.point(start(d)).distance(to: point)
                if distance < bestDistance {
                    best = d
                    bestDistance = distance
                }
            }
            if best == c {
                alive[c] = false
                loops.append(chains[c])
            } else {
                alive[best] = false
                chains[c] += chains[best]
            }
        }
        return loops
    }

    /// The unused piece leaving where `current` ends that turns most sharply
    /// left, measured anticlockwise from the way back.
    private func nextPiece(after current: Int, from candidates: ArraySlice<Int>, used: [Bool]) -> Int? {
        let incoming = pieces[current].curve
        let back = -incoming.tangent(at: 1)
        var best: Int?
        var bestAngle = -1.0
        var bestTie = -1.0
        for candidate in candidates where !used[candidate] {
            let curve = pieces[candidate].curve
            let angle = Self.anticlockwiseAngle(from: back, to: curve.tangent(at: 0))
            // Curves leaving along one tangent: tell them apart further on.
            let tie = Self.anticlockwiseAngle(from: back, to: curve.point(at: 0.25) - curve.from)
            if angle > bestAngle + 1e-12 || (abs(angle - bestAngle) <= 1e-12 && tie > bestTie) {
                best = candidate
                bestAngle = angle
                bestTie = tie
            }
        }
        return best
    }

    /// The anticlockwise angle from `a` to `b` as a "diamond angle" in
    /// 0..<4, which orders like the true angle without trigonometry.
    static func anticlockwiseAngle(from a: Point, to b: Point) -> Double {
        let x = a.dot(b)
        let y = a.cross(b)
        if x == 0 && y == 0 { return 0 }
        if y >= 0 {
            return x >= 0 ? y / (x + y) : 1 - x / (-x + y)
        }
        return x < 0 ? 2 - y / (-x - y) : 3 + x / (x - y)
    }

    /// The loop's curves, with neighbouring pieces of one original curve
    /// joined back together.
    private func joined(_ loop: [Int]) -> [BezierCurve] {
        var curves: [BezierCurve] = []
        curves.reserveCapacity(loop.count)
        var k = 0
        // Start the walk where a join can't span the end and the start.
        var startOffset = 0
        if loop.count > 1 {
            for offset in 0..<loop.count {
                let previous = pieces[loop[(offset + loop.count - 1) % loop.count]]
                let piece = pieces[loop[offset]]
                if !(previous.entry == piece.entry && previous.t1 == piece.t0) {
                    startOffset = offset
                    break
                }
            }
        }
        while k < loop.count {
            let first = pieces[loop[(startOffset + k) % loop.count]]
            var last = first
            k += 1
            while k < loop.count {
                let next = pieces[loop[(startOffset + k) % loop.count]]
                guard next.entry == last.entry, next.t0 == last.t1 else { break }
                last = next
                k += 1
            }
            if first.t0 == last.t0 && first.t1 == last.t1 {
                curves.append(first.curve)
            } else {
                curves.append(makeCurve(first.entry, first.t0, last.t1, first.start, last.end))
            }
        }
        return curves
    }
}

extension BezierCurve {
    /// Size of the control points' box.
    var controlScaleExtent: Double {
        let minX = min4(from.x, control1.x, control2.x, to.x)
        let maxX = max4(from.x, control1.x, control2.x, to.x)
        let minY = min4(from.y, control1.y, control2.y, to.y)
        let maxY = max4(from.y, control1.y, control2.y, to.y)
        return max(maxX - minX, maxY - minY)
    }
}

/// Points, merged into vertices by union–find.
struct VertexSet {
    private var points: [Point] = []
    private var parent: [Int] = []

    var count: Int { points.count }

    mutating func reserveCapacity(_ count: Int) {
        points.reserveCapacity(count)
        parent.reserveCapacity(count)
    }

    mutating func add(_ point: Point) -> Int {
        points.append(point)
        parent.append(points.count - 1)
        return points.count - 1
    }

    mutating func root(_ index: Int) -> Int {
        var i = index
        while parent[i] != i {
            parent[i] = parent[parent[i]]
            i = parent[i]
        }
        return i
    }

    /// The earlier point stays the root, so end points of the original
    /// curves win over crossing points found later.
    mutating func union(_ a: Int, _ b: Int) {
        let ra = root(a)
        let rb = root(b)
        if ra < rb { parent[rb] = ra } else if rb < ra { parent[ra] = rb }
    }

    func point(_ index: Int) -> Point {
        points[index]
    }

    /// The root of a point once `mergeNearby` has flattened the sets, read
    /// without the writes `root` makes.
    func flattenedRoot(_ index: Int) -> Int {
        parent[index]
    }

    /// Merges points closer than `tolerance` on both axes, found through
    /// cells at least as wide as the tolerance: each point is compared with
    /// those in its own cell and the cells after it, sorted by cell.
    mutating func mergeNearby(tolerance: Double) {
        struct Key {
            var cx: Int64
            var cy: Int64
            var index: Int32
        }
        let n = points.count
        guard n > 1 else { return }
        // Few enough to compare every pair: the same pairs the cells find.
        if n <= 24 {
            for a in 0..<n {
                for b in (a + 1)..<n {
                    let p = points[a]
                    let q = points[b]
                    if abs(q.x - p.x) <= tolerance && abs(q.y - p.y) <= tolerance { union(a, b) }
                }
            }
            do {
                var parent = parent.mutableSpan
                for i in 0..<parent.count { parent[i] = parent[parent[i]] }
            }
            return
        }
        var low = points[0]
        var high = points[0]
        for p in points {
            low = Point(x: min(low.x, p.x), y: min(low.y, p.y))
            high = Point(x: max(high.x, p.x), y: max(high.y, p.y))
        }
        let extent = max(high.x - low.x, high.y - low.y)
        var keys: [Key] = []
        keys.reserveCapacity(n)
        if extent.isFinite {
            // Cells no finer than a millionth of the extent: about a point
            // each in practice, and coordinates of 20 bits, which pack into
            // one key that a radix sort orders in a few passes.
            let cell = max(tolerance, extent * 0x1p-20, 1e-300)
            let limit = Double(1 << 20)
            var packed = [UInt64](repeating: 0, count: n)
            var order = [Int32](repeating: 0, count: n)
            do {
                var packedOut = packed.mutableSpan
                var orderOut = order.mutableSpan
                let points = points.span
                for k in 0..<n {
                    let p = points[k]
                    let cx = UInt64(min(((p.x - low.x) / cell).rounded(.down), limit))
                    let cy = UInt64(min(((p.y - low.y) / cell).rounded(.down), limit))
                    // Side by side, so the key spans as few digits as it can.
                    packedOut[k] = cx << 21 | cy
                    orderOut[k] = Int32(k)
                }
            }
            RadixSort.sort(&packed, &order)
            keys = [Key](repeating: Key(cx: 0, cy: 0, index: 0), count: n)
            do {
                var out = keys.mutableSpan
                for k in 0..<n {
                    out[k] = Key(cx: Int64(packed[k] >> 21), cy: Int64(packed[k] & 0x1F_FFFF), index: order[k])
                }
            }
        } else {
            let cell = max(tolerance, 1e-300)
            func coordinate(_ v: Double) -> Int64 {
                let c = (v / cell).rounded(.down)
                return Int64(min(max(c, -9e18), 9e18))
            }
            for (index, p) in points.enumerated() {
                keys.append(Key(cx: coordinate(p.x), cy: coordinate(p.y), index: Int32(index)))
            }
            keys.sort { $0.cx != $1.cx ? $0.cx < $1.cx : $0.cy < $1.cy }
        }

        func before(_ k: Key, _ cx: Int64, _ cy: Int64) -> Bool {
            k.cx < cx || (k.cx == cx && k.cy < cy)
        }
        func near(_ a: Int32, _ b: Int32) -> Bool {
            let p = points[Int(a)]
            let q = points[Int(b)]
            return abs(q.x - p.x) <= tolerance && abs(q.y - p.y) <= tolerance
        }
        // The cells to compare a run with are its own, the one above it,
        // which follows it directly, and three in the next column, found by
        // a pointer that only moves forwards as the runs do.
        var column = 0
        var i = 0
        while i < keys.count {
            let (cx, cy) = (keys[i].cx, keys[i].cy)
            var end = i + 1
            while end < keys.count && keys[end].cx == cx && keys[end].cy == cy { end += 1 }
            for a in i..<end {
                for b in (a + 1)..<end where near(keys[a].index, keys[b].index) {
                    union(Int(keys[a].index), Int(keys[b].index))
                }
            }
            var j = end
            while j < keys.count && keys[j].cx == cx && keys[j].cy == cy + 1 {
                for a in i..<end where near(keys[a].index, keys[j].index) {
                    union(Int(keys[a].index), Int(keys[j].index))
                }
                j += 1
            }
            if column < end { column = end }
            while column < keys.count && before(keys[column], cx + 1, cy - 1) { column += 1 }
            j = column
            while j < keys.count && keys[j].cx == cx + 1 && keys[j].cy <= cy + 1 {
                for a in i..<end where near(keys[a].index, keys[j].index) {
                    union(Int(keys[a].index), Int(keys[j].index))
                }
                j += 1
            }
            i = end
        }
        // Flatten, so root lookups need no writes later. A root is always
        // the lowest index of its set, so going up the indices each parent
        // is flattened before it's needed: one step each.
        do {
            var parent = parent.mutableSpan
            for i in 0..<parent.count { parent[i] = parent[parent[i]] }
        }
    }
}

/// Winding numbers of both operands at a point.
///
/// Curves go in horizontal bands, sorted by left edge. A ray towards +x
/// meets curves wholly right of the point only through their end points'
/// heights (`WindingRay.curve`), and for most curves of a band those lie
/// outside the band, so their count is the same anywhere in it: a suffix
/// sum finds it. The rest of the curves right of the point need only their
/// end points compared; those under the point need the full test, and lie
/// within the band's widest curve of it.
struct WindingIndex {
    private struct Varying: BitwiseCopyable {
        var minX, y0, y3: Double
        var operand: Int
    }

    private struct ItemPieces: BitwiseCopyable {
        var start, count, operand: Int32
    }

    private struct Sums: BitwiseCopyable {
        var first, second: Int32
    }

    /// A curve of a small table, tested directly.
    private struct Item: BitwiseCopyable {
        var minX, maxX, y0, y3: Double
        var start, count, operand: Int32
    }

    /// Tables this small are scanned whole rather than banded.
    static let smallCount = 24

    private let minY, maxY, bandHeight: Double
    private let bandCount: Int
    /// Per band, its items (entry indices) sorted by left edge.
    private var bandStart: [Int] = []
    private var itemMinX: [Double] = []
    /// Each item's curve as monotone pieces (a line as one piece), and its
    /// operand: all the full test needs, kept small.
    private var itemPieces: [ItemPieces] = []
    private var pieces: [CurvePiece] = []
    /// For each item, the count of the band's items from it on whose ends lie
    /// outside the band, per operand; one extra zero entry closes each band.
    private var suffix: [Sums] = []
    /// Per band, the items with an end inside it, sorted by left edge.
    private var varyingStart: [Int] = []
    private var varying: [Varying] = []
    private var bandWidth: [Double] = []
    /// A small table's curves, when it isn't banded.
    private var items: [Item] = []

    init(_ table: CurveTable) {
        let entries = table.entries
        var minY = Double.infinity
        var maxY = -Double.infinity
        var heights = 0.0
        for entry in entries {
            minY = min(minY, entry.box.minY)
            maxY = max(maxY, entry.box.maxY)
            heights += entry.box.maxY - entry.box.minY
        }
        let height = max(maxY - minY, 1e-300)
        let count = Double(entries.count)
        self.minY = minY
        self.maxY = maxY
        if entries.count <= Self.smallCount {
            self.bandCount = 0
            self.bandHeight = height
            self.initSmall(table)
            return
        }
        // About four bands per average curve height, so each curve lies in a
        // handful of bands.
        let average = max(heights / count, height / count)
        let bands = Int(min(4 * height / average, 4 * count, 1_048_576).rounded(.up))
        self.bandCount = max(1, bands)
        self.bandHeight = height / Double(bandCount)

        // Entries by left edge, then dealt into bands in that order, so
        // each band's items come out sorted. Arrays are sized first and
        // filled through spans, which write without uniqueness checks.
        let n = entries.count
        var byLeft = [UInt64](repeating: 0, count: n)
        var sorted = [Int32](repeating: 0, count: n)
        do {
            var keys = byLeft.mutableSpan
            var indices = sorted.mutableSpan
            for index in 0..<n {
                keys[index] = RadixSort.key(entries[index].box.minX)
                indices[index] = Int32(index)
            }
        }
        RadixSort.sort(&byLeft, &sorted)

        var firstBand = [Int32](repeating: 0, count: n)
        var lastBand = [Int32](repeating: 0, count: n)
        var counts = [Int](repeating: 0, count: bandCount + 1)
        do {
            var first = firstBand.mutableSpan
            var last = lastBand.mutableSpan
            var counts = counts.mutableSpan
            for index in 0..<n {
                let box = entries[index].box
                let (lo, hi) = (band(box.minY), band(box.maxY))
                first[index] = Int32(lo)
                last[index] = Int32(hi)
                // Half-open: closed ranges iterate through protocol witnesses.
                for b in lo..<(hi + 1) { counts[b + 1] += 1 }
            }
            for b in 0..<bandCount { counts[b + 1] += counts[b] }
        }
        let itemCount = counts[bandCount]
        var order = [Int32](repeating: 0, count: itemCount)
        do {
            var fill = counts
            var next = fill.mutableSpan
            var out = order.mutableSpan
            let sorted = sorted.span
            let first = firstBand.span
            let last = lastBand.span
            for k in sorted.indices {
                let index = sorted[k]
                for b in Int(first[Int(index)])..<(Int(last[Int(index)]) + 1) {
                    out[next[b]] = index
                    next[b] += 1
                }
            }
        }

        // Each entry's curve as monotone pieces, a line as one.
        var pieceTotal = 0
        for entry in entries { pieceTotal += max(1, Int(entry.pieceCount)) }
        var pieces = [CurvePiece](repeating: CurvePiece(.zero, .zero, .zero, .zero, 0, 1), count: pieceTotal)
        var pieceStart = [Int32](repeating: 0, count: n + 1)
        do {
            var out = pieces.mutableSpan
            var starts = pieceStart.mutableSpan
            let source = table.pieces.span
            var at = 0
            for index in 0..<n {
                let entry = entries[index]
                starts[index] = Int32(at)
                if entry.pieceCount == 0 {
                    let (a, b) = (entry.curve.from, entry.curve.to)
                    out[at] = CurvePiece(
                        a,
                        a.interpolated(to: b, at: 1.0 / 3.0),
                        a.interpolated(to: b, at: 2.0 / 3.0),
                        b,
                        0,
                        1
                    )
                    at += 1
                } else {
                    let first = Int(entry.pieceStart)
                    for k in first..<(first + Int(entry.pieceCount)) {
                        out[at] = source[k]
                        at += 1
                    }
                }
            }
            starts[n] = Int32(at)
        }

        var itemPieces = [ItemPieces](repeating: ItemPieces(start: 0, count: 0, operand: 0), count: itemCount)
        var itemMinX = [Double](repeating: 0, count: itemCount)
        // One closing zero per band: item i of band b sums at i + b.
        var suffix = [Sums](repeating: Sums(first: 0, second: 0), count: itemCount + bandCount)
        var bandWidth = [Double](repeating: 0, count: bandCount)
        var varyingStart = [Int](repeating: 0, count: bandCount + 1)
        var varying = [Varying](repeating: Varying(minX: 0, y0: 0, y3: 0, operand: 0), count: itemCount)
        var varyingCount = 0
        do {
            var itemPiecesOut = itemPieces.mutableSpan
            var itemMinXOut = itemMinX.mutableSpan
            var suffixOut = suffix.mutableSpan
            var widthOut = bandWidth.mutableSpan
            var varyingStartOut = varyingStart.mutableSpan
            var varyingOut = varying.mutableSpan
            let order = order.span
            let starts = pieceStart.span
            let counts = counts.span
            for b in 0..<bandCount {
                let (lo, hi) = bounds(b)
                var width = 0.0
                varyingStartOut[b] = varyingCount
                for i in counts[b]..<counts[b + 1] {
                    let item = Int(order[i])
                    let entry = entries[item]
                    itemPiecesOut[i] = ItemPieces(
                        start: starts[item],
                        count: starts[item + 1] - starts[item],
                        operand: Int32(entry.operand)
                    )
                    itemMinXOut[i] = entry.box.minX
                    width = max(width, entry.box.maxX - entry.box.minX)
                    let y0 = entry.curve.from.y
                    let y3 = entry.curve.to.y
                    // `y > py` is the same for every py in [lo, hi) when y ≥ hi
                    // or y ≤ lo.
                    if (y0 >= hi || y0 <= lo) && (y3 >= hi || y3 <= lo) {
                        let step = Int32((y3 >= hi ? 1 : 0) - (y0 >= hi ? 1 : 0))
                        suffixOut[i + b] =
                            entry.operand == 0 ? Sums(first: step, second: 0) : Sums(first: 0, second: step)
                    } else {
                        varyingOut[varyingCount] = Varying(
                            minX: entry.box.minX,
                            y0: y0,
                            y3: y3,
                            operand: Int(entry.operand)
                        )
                        varyingCount += 1
                    }
                }
                // Sums from each item to the band's closing zero.
                var k = counts[b + 1] + b - 1
                while k >= counts[b] + b {
                    suffixOut[k].first += suffixOut[k + 1].first
                    suffixOut[k].second += suffixOut[k + 1].second
                    k -= 1
                }
                widthOut[b] = width
            }
            varyingStartOut[bandCount] = varyingCount
        }
        varying.removeLast(itemCount - varyingCount)
        self.bandStart = counts
        self.pieces = pieces
        self.itemPieces = itemPieces
        self.itemMinX = itemMinX
        self.suffix = suffix
        self.bandWidth = bandWidth
        self.varyingStart = varyingStart
        self.varying = varying
    }

    /// Two arrays, rather than a dozen, for a table that a scan answers
    /// about as soon as bands would.
    private mutating func initSmall(_ table: CurveTable) {
        let entries = table.entries
        var pieceTotal = 0
        for entry in entries { pieceTotal += max(1, Int(entry.pieceCount)) }
        pieces.reserveCapacity(pieceTotal)
        items.reserveCapacity(entries.count)
        for entry in entries {
            let start = Int32(pieces.count)
            if entry.pieceCount == 0 {
                let (a, b) = (entry.curve.from, entry.curve.to)
                pieces.append(
                    CurvePiece(a, a.interpolated(to: b, at: 1.0 / 3.0), a.interpolated(to: b, at: 2.0 / 3.0), b, 0, 1)
                )
            } else {
                let first = Int(entry.pieceStart)
                for k in first..<(first + Int(entry.pieceCount)) { pieces.append(table.pieces[k]) }
            }
            items.append(
                Item(
                    minX: entry.box.minX,
                    maxX: entry.box.maxX,
                    y0: entry.curve.from.y,
                    y3: entry.curve.to.y,
                    start: start,
                    count: Int32(pieces.count) - start,
                    operand: entry.operand
                )
            )
        }
    }

    /// As `windings(at:)`, testing every curve: those wholly right of the
    /// point by their ends, as the bands do.
    private func smallWindings(at point: Point) -> (Int, Int) {
        let px = point.x
        let py = point.y
        var winding = (0, 0)
        for item in items {
            var step = 0
            if item.minX > px {
                step = (item.y3 > py ? 1 : 0) - (item.y0 > py ? 1 : 0)
            } else if item.maxX >= px {
                for piece in Int(item.start)..<Int(item.start + item.count) {
                    step += WindingRay.monotone(pieces[piece], point)
                }
            }
            if item.operand == 0 { winding.0 += step } else { winding.1 += step }
        }
        return winding
    }

    @inline(__always)
    private func band(_ y: Double) -> Int {
        // Clamp before converting: a flat table has a tiny band height.
        let b = (y - minY) / bandHeight
        return b >= 0 ? (b < Double(bandCount) ? Int(b) : bandCount - 1) : 0
    }

    /// The heights band `b` covers, [lo, hi).
    @inline(__always)
    private func bounds(_ b: Int) -> (Double, Double) {
        let lo = b == 0 ? minY : minY + Double(b) * bandHeight
        let hi = b == bandCount - 1 ? maxY : minY + Double(b + 1) * bandHeight
        return (lo, hi)
    }

    func windings(at point: Point) -> (Int, Int) {
        let px = point.x
        let py = point.y
        guard py >= minY, py < maxY else { return (0, 0) }
        if bandCount == 0 { return smallWindings(at: point) }
        // The band whose bounds, as the sums assumed them, hold py, rounding
        // aside.
        var b = band(py)
        while b > 0 && py < bounds(b).0 { b -= 1 }
        while b < bandCount - 1 && py >= bounds(b).1 { b += 1 }
        let lo = bandStart[b]
        let hi = bandStart[b + 1]

        // The first item wholly right of the point.
        var first = lo
        var last = hi
        while first < last {
            let middle = (first + last) / 2
            if itemMinX[middle] > px { last = middle } else { first = middle + 1 }
        }
        // Suffix sums carry one closing entry per band before this one.
        let sums = suffix[first + b]
        var winding = (Int(sums.first), Int(sums.second))

        var v = varyingStart[b]
        var vEnd = varyingStart[b + 1]
        while v < vEnd {
            let middle = (v + vEnd) / 2
            if varying[middle].minX > px { vEnd = middle } else { v = middle + 1 }
        }
        for k in v..<varyingStart[b + 1] {
            let item = varying[k]
            let step = (item.y3 > py ? 1 : 0) - (item.y0 > py ? 1 : 0)
            if item.operand == 0 { winding.0 += step } else { winding.1 += step }
        }

        // Items starting at or left of the point, back as far as the band's
        // widest item reaches.
        let reach = px - bandWidth[b]
        var k = first - 1
        while k >= lo && itemMinX[k] >= reach {
            // Its monotone pieces, mostly settled by their ends.
            let item = itemPieces[k]
            var step = 0
            for piece in Int(item.start)..<Int(item.start + item.count) {
                step += WindingRay.monotone(pieces[piece], point)
            }
            if item.operand == 0 { winding.0 += step } else { winding.1 += step }
            k -= 1
        }
        return winding
    }
}
