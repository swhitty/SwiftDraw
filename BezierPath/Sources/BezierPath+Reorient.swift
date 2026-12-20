//
//  BezierPath+Reorient.swift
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

//  Turns a path's subpaths around so the nonzero rule fills what another
//  rule fills, keeping every subpath's segments: an even-odd icon becomes
//  a nonzero one without being redrawn, as SF Symbols need, whose weights
//  interpolate command by command.
//
//  Subpaths are nested as given, not normalized first. They're found with
//  the curve intersection pass: when no two meet and none meets itself,
//  each lies wholly inside or outside every other, and each one's parent
//  is found with one ray from its rightmost point, as in `ContourNesting`,
//  except that which way the ray crosses the first subpath it meets says
//  whether it leaves it (a parent) or enters it (a sibling); the subpaths
//  may wind either way.
//
//  When subpaths meet, by touching, sharing an edge or crossing, each one
//  is placed by the subpaths that enclose a point on it away from where it
//  meets others; where it has no such point, as a duplicate, the earlier
//  of two subpaths encloses the later. The result of reversing is then
//  checked with the boolean engine, and the path is normalized instead
//  if anywhere it doesn't fill as it should.
//
//  Each subpath keeps its direction unless the fill needs it turned:
//  outer subpaths never turn, and under even-odd only those whose
//  direction matches the subpath around them do.

/// Which subpath of a path lies inside which, as drawn.
package struct SubpathNesting: Equatable, Sendable {

    package struct Subpath: Equatable, Sendable {
        /// The subpath directly around this one, by its index in
        /// `subpathIndex`, or nil at the top level.
        package var parent: Int?
        /// How many subpaths enclose this one: 0 at the top level.
        package var depth: Int
        /// Signed area as drawn, closed as filling closes it: positive
        /// counter-clockwise in a y-up system.
        package var area: Double
        /// Whether it encloses nothing: it draws nothing, or all its points,
        /// control points included, lie on one line. Such a subpath is left
        /// out of the nesting, with no parent, no children and depth 0.
        package var isEmpty: Bool
    }

    /// One for each of the path's subpaths, in the order of `subpathIndex`.
    package var subpaths: [Subpath]
}

/// Paths drawn alike, such as the weights of one symbol, each turned to
/// fill with the nonzero rule.
package struct MatchedReorientation: ~Copyable {
    /// Each path's reorientation, in order.
    package var results: UniqueArray<Reorientation>
    /// Whether every path kept its segments, with the same subpaths
    /// reversed in each: the results still match command for command, so
    /// they interpolate as the paths did. When false, each path was
    /// reoriented on its own, and some may be redrawn.
    package var isMatched: Bool
}

/// A path turned to fill with the nonzero rule, and how.
package struct Reorientation: ~Copyable {
    /// The reoriented path.
    package var path: BezierPath
    /// The subpaths turned around, by index in the original path's
    /// `subpathIndex`; empty when the path was normalized.
    package var reversedSubpaths: [Int]
    /// Whether reversing subpaths couldn't keep the fill, as where they
    /// cross, so `path` is redrawn instead: the outline
    /// `normalized(fillRule:)` draws, though its loops may come in another
    /// order or start elsewhere.
    package var isNormalized: Bool
}

package extension SegmentContainer where Self: ~Copyable {

    /// Which subpath lies inside which, as drawn, without normalizing
    /// first. Subpaths may wind either way, and may touch or share edges
    /// without crossing; a duplicate counts as inside the subpath it copies.
    /// Open subpaths count as closed, as filling closes them.
    ///
    /// Nil when subpaths cross, or one crosses itself, so that nesting
    /// isn't defined, or a point isn't finite.
    func subpathNesting() -> SubpathNesting? {
        guard SubpathNester.isFinite(self) else { return nil }
        var nester = SubpathNester(self)
        guard nester.nest() else { return nil }
        if nester.meets {
            guard nester.isLaminar(self) else { return nil }
        }
        return nester.nesting
    }

    /// The path, turned so the nonzero rule fills what `fillRule` fills
    /// here. Subpaths are reversed, never redrawn, wherever that can keep
    /// the fill: always when no subpaths cross and none crosses itself,
    /// for even-odd, and where subpaths cross but already wind as the fill
    /// needs. Otherwise the result is redrawn, with the outline
    /// `normalized(fillRule:)` draws.
    ///
    /// Positive and negative fills can't always be kept by reversing, as
    /// where an outer subpath winds the wrong way; they're redrawn then.
    ///
    /// A path with a point that isn't finite is returned as it is.
    func reorientation(fillRule: BezierPath.FillRule = .evenOdd) -> Reorientation {
        if fillRule == .nonZero || !SubpathNester.isFinite(self) {
            return Reorientation(path: BezierPath(copying: self), reversedSubpaths: [], isNormalized: false)
        }
        var nester = SubpathNester(self)
        let nested = nester.nest()
        // Where subpaths meet, the curves and meetings found check the
        // fill, and outline it if no reversing keeps it.
        var check: SubpathNester.Check
        var triedAsDrawn = false
        if nested, let reversed = nester.reversals(for: fillRule) {
            if !nester.meets {
                return nester.reorientation(of: self, reversing: reversed)
            }
            check = nester.check(reversed: reversed)
            if check.fills(fillRule) {
                return nester.reorientation(of: self, reversing: reversed)
            }
            triedAsDrawn = !reversed.contains(true)
        } else {
            check = nester.check(reversed: [])
        }
        // As drawn, which may already fill as it should where subpaths cross.
        if !triedAsDrawn, check.fillsAsDrawn(fillRule) {
            return nester.reorientation(of: self, reversing: [])
        }
        let path = check.outline { kept, turned in fillRule.isInside(kept + turned) }
        return Reorientation(path: path, reversedSubpaths: [], isNormalized: true)
    }

    /// The path, turned so the nonzero rule fills what `fillRule` fills
    /// here, by reversing subpaths where that keeps the fill, as
    /// `reorientation(fillRule:)` says.
    func reoriented(fillRule: BezierPath.FillRule = .evenOdd) -> BezierPath {
        let result = reorientation(fillRule: fillRule)
        return result.path
    }
}

package extension BezierPath {

    /// Paths drawn alike, such as the weights of one symbol, each turned so
    /// the nonzero rule fills what `fillRule` fills in it, with the same
    /// subpaths reversed in every one wherever that keeps every fill: the
    /// results then match command for command, as the paths did, and
    /// `isMatched` is true.
    ///
    /// The paths must have as many subpaths each. A subpath that encloses
    /// nothing in one path, such as a hole closed up at one weight, is
    /// turned there as it is in the others. Where no one choice keeps every
    /// fill, as where subpaths cross in one path and not another, or one
    /// runs the other way in one path, each path is reoriented on its own,
    /// as `reorientation(fillRule:)` does, and `isMatched` is false.
    static func reorientation(
        of paths: borrowing UniqueArray<BezierPath>,
        fillRule: FillRule = .evenOdd
    ) -> MatchedReorientation {
        var results = UniqueArray<Reorientation>(capacity: paths.count)
        if fillRule == .nonZero {
            for i in paths.indices {
                results.append(Reorientation(path: paths[i].copy(), reversedSubpaths: [], isNormalized: false))
            }
            return MatchedReorientation(results: results, isMatched: true)
        }
        var nesters: [SubpathNester] = []
        var nested: [Bool] = []
        var alike = true
        for i in paths.indices {
            guard SubpathNester.isFinite(paths[i]) else {
                alike = false
                break
            }
            var nester = SubpathNester(paths[i])
            if let first = nesters.first, first.subpaths.count != nester.subpaths.count {
                alike = false
                break
            }
            nested.append(nester.nest())
            nesters.append(nester)
        }
        if alike, let reversed = SubpathNester.sharedReversals(nesters, nested: nested, fillRule: fillRule) {
            for i in paths.indices {
                results.append(nesters[i].reorientation(of: paths[i], reversing: reversed))
            }
            return MatchedReorientation(results: results, isMatched: true)
        }
        for i in paths.indices {
            results.append(paths[i].reorientation(fillRule: fillRule))
        }
        return MatchedReorientation(results: results, isMatched: false)
    }
}

/// Nests a path's subpaths as drawn.
struct SubpathNester {

    struct Subpath {
        var range: Range<Int>
        /// Where it starts drawing: its move, or for one that follows a
        /// close without a move, where the closed subpath started.
        var start: Point
        var box: CurveTable.Box
        var isEmpty = true
        var area = 0.0
        var rightmost = Point(x: -.infinity, y: 0)
        /// Its entries in the table.
        var entries: Range<Int> = 0..<0
        /// The subpath directly around it, -1 for none, or `unknown`.
        var parent = SubpathNester.unknown
        /// One beside it, sharing its parent, where a ray found one.
        var sibling = -1
        var depth = -1
        /// How many subpaths enclose a point on it, where that was counted.
        var enclosing = -1
    }

    static let unknown = -2

    private(set) var subpaths: [Subpath] = []
    /// Whether any curves meet other than where one hands over to the next.
    private(set) var meets = false
    private var nonEmpty = 0

    private var table = CurveTable()
    private var pieces: [CurvePiece] = []
    private var owner: [Int32] = []
    /// Where on each entry others meet it: `meetT[meetStart[e]..<meetStart[e + 1]]`.
    private var meetStart: [Int] = []
    private var meetT: [Double] = []
    /// Where curves meet, kept for checking the fill when none turn.
    private var hits: [CurveTable.Hit] = []
    private var tolerance = 0.0
    private var rays: RayIndex?

    init(_ path: borrowing some SegmentContainer & ~Copyable) {
        let segments = path.segments
        var extent = 0.0
        // Gathered outside `self`, which the closure would otherwise copy.
        var found: [Subpath] = []
        found.reserveCapacity(4)
        path.forEachSubpath { range, box, _ in
            found.append(Subpath(range: range, start: .zero, box: box))
            extent = max(extent, abs(box.minX), abs(box.minY), abs(box.maxX), abs(box.maxY))
        }
        swap(&subpaths, &found)
        tolerance = 1e-9 * max(extent, 1e-300)

        // Subpaths with all their points on one line enclose nothing.
        var subpathStart = Point.zero
        var skipping: [Range<Int>] = []
        for c in subpaths.indices {
            let range = subpaths[c].range
            if case let .move(to: p) = segments[range.lowerBound] { subpathStart = p }
            subpaths[c].start = subpathStart
            subpaths[c].isEmpty = Self.onOneLine(
                segments,
                range,
                from: subpathStart,
                tolerance: 1e-12 * max(extent, 1e-300)
            )
            if subpaths[c].isEmpty {
                skipping.append(range)
            } else {
                nonEmpty += 1
            }
        }
        guard nonEmpty > 0 else { return }
        table.append(path, operand: 0, closingOpenSubpaths: true, skipping: skipping)

        // Entries run in path order, an implied close after its subpath's
        // last segment.
        var c = 0
        var first = 0
        for (e, entry) in table.entries.enumerated() {
            let index = entry.segmentIndex
            if index != BezierPath.impliedCloseIndex && subpaths[c].range.upperBound <= index {
                subpaths[c].entries = first..<e
                while subpaths[c].range.upperBound <= index { c += 1 }
                first = e
            }
            subpaths[c].area += entry.curve.signedAreaContribution
        }
        subpaths[c].entries = first..<table.entries.count
    }

    /// Each entry's monotone pieces for rays, a line as one, and each
    /// subpath's rightmost point: needed only where subpaths may nest.
    private mutating func readPieces() {
        pieces.reserveCapacity(table.entries.count * 2)
        owner.reserveCapacity(table.entries.count * 2)
        for c in subpaths.indices where !subpaths[c].isEmpty {
            var rightmost = subpaths[c].rightmost
            for e in subpaths[c].entries {
                let entry = table.entries[e]
                let curve = entry.curve
                if entry.pieceCount == 0 {
                    pieces.append(
                        CurvePiece(
                            curve.from,
                            curve.from.interpolated(to: curve.to, at: 1.0 / 3),
                            curve.from.interpolated(to: curve.to, at: 2.0 / 3),
                            curve.to,
                            0,
                            1
                        )
                    )
                    owner.append(Int32(c))
                    if curve.from.x > rightmost.x { rightmost = curve.from }
                    if curve.to.x > rightmost.x { rightmost = curve.to }
                } else {
                    for k in Int(entry.pieceStart)..<Int(entry.pieceStart + entry.pieceCount) {
                        let piece = table.pieces[k]
                        pieces.append(piece)
                        owner.append(Int32(c))
                        if piece.p0.x > rightmost.x { rightmost = piece.p0 }
                        if piece.p3.x > rightmost.x { rightmost = piece.p3 }
                    }
                }
            }
            subpaths[c].rightmost = rightmost
        }
    }

    /// Whether every point of the path is finite.
    static func isFinite(_ path: borrowing some SegmentContainer & ~Copyable) -> Bool {
        let segments = path.segments
        var finite = true
        for k in segments.indices where finite {
            segments[k].forEachPoint { p in
                if !p.x.isFinite || !p.y.isFinite { finite = false }
            }
        }
        return finite
    }

    /// Whether every point lies within `tolerance` of the line through the
    /// start and the point furthest from it.
    fileprivate static func onOneLine(
        _ segments: borrowing Span<BezierPath.Segment>,
        _ range: Range<Int>,
        from start: Point,
        tolerance: Double
    ) -> Bool {
        var far = start
        var reach = 0.0
        for k in range {
            segments[k].forEachPoint { p in
                let d = (p - start).lengthSquared
                if d > reach {
                    reach = d
                    far = p
                }
            }
        }
        guard reach > 0 else { return true }
        let direction = far - start
        let limit = tolerance * reach.squareRoot()
        var flat = true
        for k in range where flat {
            segments[k].forEachPoint { p in
                if abs((p - start).cross(direction)) > limit { flat = false }
            }
        }
        return flat
    }

    // MARK: Nesting

    /// Finds each subpath's parent and depth; false if they can't be found.
    mutating func nest() -> Bool {
        let n = subpaths.count
        guard nonEmpty > 0 else { return true }
        findMeetings()

        // Alone, or apart: none inside another.
        if nonEmpty == 1 || (!meets && !anyBoxesOverlap()) {
            for c in 0..<n where !subpaths[c].isEmpty {
                subpaths[c].parent = -1
                subpaths[c].depth = 0
            }
            return true
        }
        readPieces()
        if pieces.count > 256 { rays = RayIndex(pieces) }

        // How a ray from each subpath first leaves its surroundings.
        var found: [RayCrossing] = []
        var scratch: CountScratch?
        // Those enclosing each subpath that a ray didn't place.
        var around: [[Int]?] = []
        for c in 0..<n where !subpaths[c].isEmpty {
            if !meets {
                switch firstCrossing(of: c, &found) {
                case .none: subpaths[c].parent = -1
                case let .leaving(d): subpaths[c].parent = d
                case let .entering(d): subpaths[c].sibling = d
                case .unsure: break
                }
                if subpaths[c].parent != Self.unknown || subpaths[c].sibling >= 0 { continue }
            }
            if scratch == nil {
                scratch = CountScratch(count: n)
                around = [[Int]?](repeating: nil, count: n)
            }
            guard enclosingSubpaths(of: c, &found, &scratch!) else { return false }
            around[c] = scratch!.list
        }
        // Two that enclose each other are copies: the earlier encloses the
        // later. The one directly around is the smallest; of equals, the later.
        for c in around.indices {
            guard let list = around[c] else { continue }
            let kept = list.filter { d in !(d > c && around[d]?.contains(c) == true) }
            var parent = -1
            for d in kept {
                let (a, b) = (abs(subpaths[d].area), parent >= 0 ? abs(subpaths[parent].area) : 0)
                if parent < 0 || a < b || (a == b && d > parent) { parent = d }
            }
            subpaths[c].parent = parent
            subpaths[c].enclosing = kept.count
        }

        // A sibling shares its parent. Each sibling reaches further right,
        // so chains end.
        var chain: [Int] = []
        for c in 0..<n where !subpaths[c].isEmpty && subpaths[c].parent == Self.unknown {
            chain.removeAll(keepingCapacity: true)
            var current = c
            while subpaths[current].parent == Self.unknown {
                chain.append(current)
                current = subpaths[current].sibling
                guard current >= 0, chain.count <= n else { return false }
            }
            for k in chain { subpaths[k].parent = subpaths[current].parent }
        }

        // Depths, parents first.
        for c in 0..<n where !subpaths[c].isEmpty && subpaths[c].depth < 0 {
            chain.removeAll(keepingCapacity: true)
            var current = c
            while current >= 0 && subpaths[current].depth < 0 {
                chain.append(current)
                current = subpaths[current].parent
                guard chain.count <= n else { return false }
            }
            var d = current >= 0 ? subpaths[current].depth : -1
            for k in chain.reversed() {
                d += 1
                subpaths[k].depth = d
            }
        }
        return true
    }

    /// Whether the boxes of any two subpaths that enclose something overlap.
    private func anyBoxesOverlap() -> Bool {
        var boxes: [CurveTable.Box] = []
        boxes.reserveCapacity(nonEmpty)
        for subpath in subpaths where !subpath.isEmpty { boxes.append(subpath.box) }
        if boxes.count <= 32 {
            for i in boxes.indices {
                for j in (i + 1)..<boxes.count where boxes[i].overlaps(boxes[j]) { return true }
            }
            return false
        }
        var overlap = false
        BoxPairs.forEach(boxes, split: nil) { _, _ in overlap = true }
        return overlap
    }

    var nesting: SubpathNesting {
        SubpathNesting(
            subpaths: subpaths.map {
                SubpathNesting.Subpath(
                    parent: $0.parent >= 0 ? $0.parent : nil,
                    depth: max($0.depth, 0),
                    area: $0.area,
                    isEmpty: $0.isEmpty
                )
            }
        )
    }

    /// Where curves meet, other than where one hands over to the next.
    private mutating func findMeetings() {
        var hits: [CurveTable.Hit] = []
        table.forEachIntersection { i, j, hit in
            if hits.isEmpty { hits.reserveCapacity(8) }
            hits.append(CurveTable.Hit(first: Int32(i), second: Int32(j), hit: hit))
        }
        meets = !hits.isEmpty
        guard meets else { return }
        meetStart = [Int](repeating: 0, count: table.entries.count + 1)
        for hit in hits {
            meetStart[Int(hit.first) + 1] += 1
            meetStart[Int(hit.second) + 1] += 1
        }
        for e in 0..<table.entries.count { meetStart[e + 1] += meetStart[e] }
        meetT = [Double](repeating: 0, count: 2 * hits.count)
        var fill = meetStart
        for hit in hits {
            meetT[fill[Int(hit.first)]] = hit.hit.t1
            fill[Int(hit.first)] += 1
            meetT[fill[Int(hit.second)]] = hit.hit.t2
            fill[Int(hit.second)] += 1
        }
        self.hits = hits
    }

    // MARK: Rays

    /// The pieces a ray from `point` towards +x crosses first, beyond
    /// `beyond`, as `RayIndex.nearestCrossings`.
    private func nearestCrossings(from point: Point, beyond: Double, into found: inout [RayCrossing]) {
        if let rays {
            rays.nearestCrossings(from: point, beyond: beyond, tolerance: tolerance, pieces: pieces, into: &found)
            return
        }
        found.removeAll(keepingCapacity: true)
        var best = Double.infinity
        for p in pieces.indices {
            let piece = pieces[p]
            guard RayIndex.crosses(piece, atY: point.y), max(piece.p0.x, piece.p3.x) > beyond,
                min(piece.p0.x, piece.p3.x) <= best + tolerance
            else { continue }
            let x = RayIndex.x(of: piece, at: point.y)
            guard x > beyond, x <= best + tolerance else { continue }
            best = min(best, x)
            found.append(RayCrossing(piece: Int32(p), x: x))
        }
        found.removeAll { $0.x > best + tolerance }
    }

    /// Every piece a ray from `point` towards +x crosses at or right of
    /// `from`, as `RayIndex.crossings`.
    private func crossings(from point: Point, atOrBeyond from: Double, into found: inout [RayCrossing]) {
        if let rays {
            rays.crossings(from: point, atOrBeyond: from, pieces: pieces, into: &found)
            return
        }
        found.removeAll(keepingCapacity: true)
        for p in pieces.indices {
            let piece = pieces[p]
            guard RayIndex.crosses(piece, atY: point.y), max(piece.p0.x, piece.p3.x) >= from else { continue }
            let x = RayIndex.x(of: piece, at: point.y)
            if x >= from { found.append(RayCrossing(piece: Int32(p), x: x)) }
        }
    }

    private enum Crossing {
        case none
        case leaving(Int)
        case entering(Int)
        case unsure
    }

    /// The first subpath a ray from `c`'s rightmost point crosses, and
    /// which way. Curves that only graze the ray are passed over.
    private func firstCrossing(of c: Int, _ found: inout [RayCrossing]) -> Crossing {
        let point = subpaths[c].rightmost
        var beyond = point.x
        for _ in 0..<16 {
            nearestCrossings(from: point, beyond: beyond, into: &found)
            if found.isEmpty { return .none }
            // Each subpath's crossings here, rising less falling.
            var met = -1
            var net = 0
            var farthest = beyond
            for crossing in found {
                farthest = max(farthest, crossing.x)
                let d = Int(owner[Int(crossing.piece)])
                if d == c { continue }
                let piece = pieces[Int(crossing.piece)]
                let step = piece.p3.y > piece.p0.y ? 1 : -1
                guard met < 0 || met == d else { return .unsure }
                met = d
                net += step
            }
            if met < 0 || net == 0 {
                // Grazed: the ray stays in the same region.
                beyond = farthest + tolerance
                continue
            }
            guard abs(net) == 1 else { return .unsure }
            // Counter-clockwise subpaths rise on their right: rising out.
            return (net > 0) == (subpaths[met].area > 0) ? .leaving(met) : .entering(met)
        }
        return .unsure
    }

    private struct CountScratch {
        var parity: [UInt8]
        var onEdge: [Bool]
        var touched: [Int] = []
        var candidates: [Candidate] = []
        var ts: [Double] = []
        /// The subpaths enclosing, as last found.
        var list: [Int] = []

        init(count: Int) {
            parity = [UInt8](repeating: 0, count: count)
            onEdge = [Bool](repeating: false, count: count)
        }
    }

    private struct Candidate {
        var gap: Double
        var entry: Int
        var t: Double
    }

    /// The subpaths enclosing `c`: those enclosing a point on it away from
    /// where others meet it. Where every point tried lies on another, one is
    /// nudged inside `c`, so a subpath sharing that edge from outside
    /// doesn't enclose it and a copy of it does. Into `scratch.list`; false
    /// if there's no point.
    private func enclosingSubpaths(of c: Int, _ found: inout [RayCrossing], _ scratch: inout CountScratch) -> Bool {
        // Points on c, best first: the middle of the longest stretch of a
        // curve between places others meet it. Lines along the ray are
        // passed over.
        var candidates: [Candidate] = []
        var ts: [Double] = []
        swap(&candidates, &scratch.candidates)
        swap(&ts, &scratch.ts)
        defer {
            candidates.removeAll(keepingCapacity: true)
            swap(&candidates, &scratch.candidates)
            swap(&ts, &scratch.ts)
        }
        for e in subpaths[c].entries {
            let curve = table.entries[e].curve
            if curve.order == .line && curve.from.y == curve.to.y { continue }
            ts.removeAll(keepingCapacity: true)
            ts.append(0)
            ts.append(1)
            if meets {
                for k in meetStart[e]..<meetStart[e + 1] { ts.append(min(max(meetT[k], 0), 1)) }
                ts.sort()
            }
            var best = Candidate(gap: -1, entry: e, t: 0.5)
            for k in 1..<ts.count where ts[k] - ts[k - 1] > best.gap {
                best.gap = ts[k] - ts[k - 1]
                best.t = (ts[k] + ts[k - 1]) / 2
            }
            candidates.append(best)
        }
        guard !candidates.isEmpty else { return false }
        candidates.sort { $0.gap > $1.gap }

        for candidate in candidates.prefix(8) {
            let point = table.entries[candidate.entry].curve.point(at: candidate.t)
            if enclosing(c, at: point, &found, &scratch, onEdge: false) { return true }
        }
        let best = candidates[0]
        let curve = table.entries[best.entry].curve
        // The normal points left: inside a counter-clockwise subpath.
        let inward = curve.normal(at: best.t) * (subpaths[c].area >= 0 ? 100 * tolerance : -100 * tolerance)
        return enclosing(c, at: curve.point(at: best.t) + inward, &found, &scratch, onEdge: true)
    }

    /// The subpaths other than `c` that enclose `point`, counting the
    /// crossings of a ray from it with each, into `scratch.list`. Where the
    /// point lies on one, false, or it counts as enclosed by it if `onEdge`.
    private func enclosing(
        _ c: Int,
        at point: Point,
        _ found: inout [RayCrossing],
        _ scratch: inout CountScratch,
        onEdge: Bool
    ) -> Bool {
        crossings(from: point, atOrBeyond: point.x - tolerance, into: &found)
        var touches = false
        for crossing in found {
            let d = Int(owner[Int(crossing.piece)])
            if d == c { continue }
            if scratch.parity[d] == 0 && !scratch.onEdge[d] { scratch.touched.append(d) }
            if crossing.x <= point.x + tolerance {
                scratch.onEdge[d] = true
                touches = true
            } else {
                // Bit 1 marks it seen; bit 2 counts crossings, odd or even.
                scratch.parity[d] ^= 2
                scratch.parity[d] |= 1
            }
        }
        scratch.list.removeAll(keepingCapacity: true)
        for d in scratch.touched {
            if scratch.onEdge[d] ? onEdge : scratch.parity[d] & 2 != 0 { scratch.list.append(d) }
            scratch.parity[d] = 0
            scratch.onEdge[d] = false
        }
        scratch.touched.removeAll(keepingCapacity: true)
        return !(touches && !onEdge)
    }

    // MARK: Directions

    /// Which subpaths to reverse so the nonzero rule fills what `fillRule`
    /// fills, by index, or empty when none need to; nil if reversing
    /// can't. Each keeps its direction unless the fill needs it turned.
    func reversals(for fillRule: BezierPath.FillRule) -> [Bool]? {
        let n = subpaths.count
        // All at the top level: none turns, unless one winds the wrong way.
        if !subpaths.contains(where: { $0.depth > 0 }) {
            for subpath in subpaths where !subpath.isEmpty {
                guard fillRule.isInside(subpath.area >= 0 ? 1 : -1) else { return nil }
            }
            return []
        }
        var reversed = [Bool](repeating: false, count: n)
        // Parents before children.
        var order: [Int] = []
        order.reserveCapacity(nonEmpty)
        for c in 0..<n where !subpaths[c].isEmpty { order.append(c) }
        order.sort { subpaths[$0].depth < subpaths[$1].depth }
        // The winding inside each subpath as drawn, and as it will be.
        var drawn = [Int](repeating: 0, count: n)
        var turned = [Int](repeating: 0, count: n)
        for c in order {
            let own = subpaths[c].area >= 0 ? 1 : -1
            let p = subpaths[c].parent
            drawn[c] = (p >= 0 ? drawn[p] : 0) + own
            let around = p >= 0 ? turned[p] : 0
            let step: Int
            if fillRule.isInside(drawn[c]) {
                // Filled: any winding but zero, as close to zero as can be.
                step = around == 0 ? own : abs(around) == 1 ? (around > 0 ? 1 : -1) : (around > 0 ? -1 : 1)
            } else {
                // Empty: only from ±1.
                guard abs(around) == 1 else { return nil }
                step = -around
            }
            turned[c] = around + step
            reversed[c] = step != own
        }
        return reversed
    }

    /// The path with the subpaths marked reversed, and the rest as drawn.
    func applying(_ reversed: [Bool], to path: borrowing some SegmentContainer & ~Copyable) -> BezierPath {
        guard reversed.contains(true) else { return BezierPath(copying: path) }
        let segments = path.segments
        var result = BezierPath(capacity: segments.count + 4)
        for (c, subpath) in subpaths.enumerated() {
            let range = subpath.range
            guard reversed[c] else {
                result.storage.append(copying: segments.extracting(range))
                continue
            }
            Self.appendReversed(segments, range, start: subpath.start, to: &result)
        }
        return result
    }

    /// Appends one subpath run backwards, as `BezierPath.reversed()` runs
    /// it: from its last point, every segment back to where it began, then
    /// Z if it was closed. The segment count and kinds depend only on the
    /// subpath's commands, never on whether two of its points coincide, so
    /// paths drawn alike still match command for command once reversed.
    fileprivate static func appendReversed(
        _ segments: borrowing Span<BezierPath.Segment>,
        _ range: Range<Int>,
        start: Point,
        to result: inout BezierPath
    ) {
        var first = range.lowerBound
        if case .move = segments[first] { first += 1 }
        var last = range.upperBound
        var closed = false
        if last > first, case .close = segments[last - 1] {
            closed = true
            last -= 1
        }
        let lastPoint = last > first ? end(of: segments[last - 1], start: start) : start
        result.move(to: lastPoint)
        // Each segment, from its end back to where it began.
        var i = last - 1
        while i >= first {
            let previous = i > first ? end(of: segments[i - 1], start: start) : start
            switch segments[i] {
            case .line:
                result.line(to: previous)
            case let .quadCurve(_, control: c):
                result.quadCurve(to: previous, control: c)
            case let .curve(_, control1: c1, control2: c2):
                result.curve(to: previous, control1: c2, control2: c1)
            case .move, .close:
                break
            }
            i -= 1
        }
        if closed { result.close() }
    }

    fileprivate static func end(of segment: BezierPath.Segment, start: Point) -> Point {
        switch segment {
        case let .move(to: p), let .line(to: p), let .quadCurve(to: p, _), let .curve(to: p, _, _): p
        case .close: start
        }
    }

    // MARK: Checks

    /// The curves split where they meet, with the windings beside each
    /// piece: those of the subpaths kept and of those turned.
    struct Check {
        var graph: PieceGraph
        var sides: PieceGraph.Sides

        /// Whether the nonzero rule fills the path, with the subpaths
        /// turned, as `fillRule` fills it as drawn: whether, at every face,
        /// the winding as turned (that of the subpaths kept less those
        /// turned) is other than zero just where `fillRule` holds for the
        /// winding as drawn (their sum).
        func fills(_ fillRule: BezierPath.FillRule) -> Bool {
            !graph.anySide(sides) { kept, turned in (kept != turned) != fillRule.isInside(kept + turned) }
        }

        /// Whether the nonzero rule fills the path as drawn, none turned, as
        /// `fillRule` does: the winding as drawn is the sum either way.
        func fillsAsDrawn(_ fillRule: BezierPath.FillRule) -> Bool {
            !graph.anySide(sides) { kept, turned in (kept + turned != 0) != fillRule.isInside(kept + turned) }
        }

        /// The outline of where `keep` holds, as `normalized(fillRule:)`
        /// draws it.
        mutating func outline(_ keep: (Int, Int) -> Bool) -> BezierPath {
            var path = BezierPath()
            guard !graph.table.entries.isEmpty else { return path }
            graph.keep(sides, keep)
            for loop in graph.assemble() { loop.append(to: &path) }
            return path
        }
    }

    /// The curves found, split where they meet, those of the subpaths in
    /// `reversed` as a second operand.
    func check(reversed: [Bool]) -> Check {
        var table = table
        for (c, flag) in reversed.enumerated() where flag {
            for e in subpaths[c].entries { table.entries[e].operand = 1 }
        }
        var graph = PieceGraph(table: table)
        if !table.entries.isEmpty { graph.split(hits: hits) }
        let sides = graph.sides()
        return Check(graph: graph, sides: sides)
    }

    /// The path with the subpaths in `reversed` turned, kept as drawn
    /// otherwise.
    func reorientation(
        of path: borrowing some SegmentContainer & ~Copyable,
        reversing reversed: [Bool]
    ) -> Reorientation {
        var indices: [Int] = []
        for (k, flag) in reversed.enumerated() where flag { indices.append(k) }
        return Reorientation(path: applying(reversed, to: path), reversedSubpaths: indices, isNormalized: false)
    }

    /// Whether the nonzero rule fills the path, with the subpaths in
    /// `reversed` turned, as `fillRule` fills it as drawn: by the nesting,
    /// when `nested` and no subpaths meet, or else by the curves split
    /// where they meet.
    func fills(_ fillRule: BezierPath.FillRule, reversing reversed: [Bool], nested: Bool) -> Bool {
        guard nested, !meets else { return check(reversed: reversed).fills(fillRule) }
        // Between a subpath and those inside it, the winding as drawn and as
        // turned is its own added to its parent's.
        var order: [Int] = []
        order.reserveCapacity(nonEmpty)
        for c in subpaths.indices where !subpaths[c].isEmpty { order.append(c) }
        order.sort { subpaths[$0].depth < subpaths[$1].depth }
        var drawn = [Int](repeating: 0, count: subpaths.count)
        var turned = [Int](repeating: 0, count: subpaths.count)
        for c in order {
            let own = subpaths[c].area >= 0 ? 1 : -1
            let p = subpaths[c].parent
            drawn[c] = (p >= 0 ? drawn[p] : 0) + own
            turned[c] = (p >= 0 ? turned[p] : 0) + (!reversed.isEmpty && reversed[c] ? -own : own)
            if fillRule.isInside(drawn[c]) != (turned[c] != 0) { return false }
        }
        return true
    }

    /// One choice of subpaths to reverse that keeps the fill of every path,
    /// as `fills(_:reversing:nested:)` checks; nil if none tried does. Tried
    /// in turn: each subpath as the first path it encloses something in
    /// would have it; the choice that meets every path's nesting, under
    /// even-odd; each path's own choice; then none reversed.
    static func sharedReversals(_ nesters: [SubpathNester], nested: [Bool], fillRule: BezierPath.FillRule) -> [Bool]? {
        guard let count = nesters.first?.subpaths.count else { return [] }
        let none = [Bool](repeating: false, count: count)
        let own: [[Bool]?] = nesters.indices.map { i in
            guard nested[i], let reversed = nesters[i].reversals(for: fillRule) else { return nil }
            return reversed.isEmpty ? none : reversed
        }
        var first = none
        for c in 0..<count {
            for i in nesters.indices {
                if let reversed = own[i], !nesters[i].subpaths[c].isEmpty {
                    first[c] = reversed[c]
                    break
                }
            }
        }
        var candidates = [first]
        if fillRule == .evenOdd, let solved = evenOddReversals(nesters, nested: nested), !candidates.contains(solved) {
            candidates.append(solved)
        }
        for case let reversed? in own where !candidates.contains(reversed) { candidates.append(reversed) }
        if !candidates.contains(none) { candidates.append(none) }
        for candidate in candidates {
            if nesters.indices.allSatisfy({ nesters[$0].fills(fillRule, reversing: candidate, nested: nested[$0]) }) {
                return candidate
            }
        }
        return nil
    }

    /// The subpaths to reverse so that, in every path nested as found, the
    /// nonzero rule fills what even-odd does; nil if no one choice can.
    ///
    /// Each subpath winds once, so inside a subpath at even depth even-odd
    /// fills (an odd count encloses it) and at odd depth it doesn't. As
    /// turned, the winding is then free at even depth so long as its parent's
    /// is zero, and zero at odd depth just when the subpath runs against its
    /// parent: the one condition is that, in every path, each subpath at odd
    /// depth ends up running against its parent. Each is a condition on
    /// whether two subpaths are reversed alike, solved with a union-find
    /// that tracks parity. Each set of subpaths so linked keeps its
    /// shallowest subpath as drawn.
    static func evenOddReversals(_ nesters: [SubpathNester], nested: [Bool]) -> [Bool]? {
        guard let count = nesters.first?.subpaths.count else { return [] }
        // `link[c]` is the subpath `c` is linked to, `flip[c]` whether the two
        // are reversed unalike.
        var link = Array(0..<count)
        var flip = [Bool](repeating: false, count: count)
        func find(_ c: Int) -> (root: Int, flip: Bool) {
            var c = c
            var flipped = false
            while link[c] != c {
                flipped = flipped != flip[c]
                c = link[c]
            }
            return (c, flipped)
        }
        for i in nesters.indices where nested[i] {
            for (c, subpath) in nesters[i].subpaths.enumerated() where !subpath.isEmpty && subpath.depth & 1 == 1 {
                let parent = nesters[i].subpaths[subpath.parent]
                // Drawn alike, one of the two turns.
                let unalike = (subpath.area >= 0) == (parent.area >= 0)
                let (a, flipA) = find(c)
                let (b, flipB) = find(subpath.parent)
                if a == b {
                    if (flipA != flipB) != unalike { return nil }
                } else {
                    link[b] = a
                    flip[b] = (flipA != flipB) != unalike
                }
            }
        }
        // The shallowest subpath of each set, in the first path where it
        // encloses something, stays as drawn.
        var depth = [Int](repeating: .max, count: count)
        for c in 0..<count {
            for i in nesters.indices where nested[i] && !nesters[i].subpaths[c].isEmpty {
                depth[c] = nesters[i].subpaths[c].depth
                break
            }
        }
        var kept = [Int](repeating: -1, count: count)
        for c in 0..<count {
            let root = find(c).root
            if kept[root] < 0 || depth[c] < depth[kept[root]] { kept[root] = c }
        }
        var reversed = [Bool](repeating: false, count: count)
        for c in 0..<count {
            let (root, flipC) = find(c)
            reversed[c] = flipC != find(kept[root]).flip
        }
        return reversed
    }

    /// Whether the nesting found holds: turned so outer subpaths run
    /// counter-clockwise and each other one against the one around it,
    /// every region winds zero or once, and each subpath has as many around
    /// it as were counted.
    func isLaminar(_ path: borrowing some SegmentContainer & ~Copyable) -> Bool {
        for subpath in subpaths where !subpath.isEmpty && subpath.enclosing >= 0 && subpath.enclosing != subpath.depth {
            return false
        }
        var reversed = [Bool](repeating: false, count: subpaths.count)
        for (c, subpath) in subpaths.enumerated() where !subpath.isEmpty {
            reversed[c] = (subpath.area >= 0) != (subpath.depth & 1 == 0)
        }
        let turned = applying(reversed, to: path)
        return BooleanOperation.loops(turned, BezierPath(), windings: { w, _ in w < 0 || w > 1 }).isEmpty
    }
}

private extension BezierPath.Segment {

    /// Each point the segment names, control points included.
    func forEachPoint(_ body: (Point) -> Void) {
        switch self {
        case let .move(to: p), let .line(to: p):
            body(p)
        case let .quadCurve(to: p, control: c):
            body(c)
            body(p)
        case let .curve(to: p, control1: c1, control2: c2):
            body(c1)
            body(c2)
            body(p)
        case .close:
            break
        }
    }
}
