//
//  BezierPath+Sweep.swift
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

//  Proving that curves don't cross, without testing every pair whose boxes
//  overlap: the sweep of Shamos and Hoey. Nested rings are the case it is
//  for: every ring's box holds every ring inside it, so a box search tests
//  each pair, while no two rings meet.
//
//  The curves' monotone pieces are swept from left to right, those the
//  sweep line crosses kept in order of height. Until the leftmost crossing
//  that order holds, and just before it the two pieces that cross there are
//  neighbours in it. So testing each pair of pieces as they become
//  neighbours finds a crossing if there is one: when no such test does,
//  nothing crosses. A test that finds one, or anything the sweep can't
//  order for sure, ends it, and the box search runs instead.
//
//  End points that meet at the same x, one piece leaving as another
//  arrives, are never neighbours in the sweep, so they are checked apart:
//  each curve's end may meet only its neighbour's, at their joint.

extension CurveTable {

    /// Whether no two curves meet but at the joints between neighbours in
    /// a subpath, as the sweep proves; false where it can't, which says
    /// nothing either way. Assumes no curve crosses itself.
    func meetsOnlyAtJoints(maxActive: Int = 4_096) -> Bool {
        let n = entries.count
        guard n > 1 else { return true }
        var scale = 0.0
        for entry in entries { scale = max(scale, entry.curve.controlScale) }
        guard scale.isFinite, scale > 0 else { return false }
        let tolerance = scale * 1e-9

        guard endPointsMeetOnlyAtJoints(tolerance: tolerance) else { return false }

        // Each piece's span in x, and the curve it is part of.
        let pieceCount = pieces.count
        var owner = [Int32](repeating: 0, count: pieceCount)
        var low = [Double](repeating: 0, count: pieceCount)
        var high = [Double](repeating: 0, count: pieceCount)
        for index in 0..<n {
            let entry = entries[index]
            for p in Int(entry.pieceStart)..<Int(entry.pieceStart + entry.pieceCount) {
                let piece = pieces[p]
                // A vertical piece has no height at a single x to order by.
                guard piece.p0.x != piece.p3.x else { return false }
                owner[p] = Int32(index)
                low[p] = min(piece.p0.x, piece.p3.x)
                high[p] = max(piece.p0.x, piece.p3.x)
            }
        }

        // Pieces in order of where they start, and of where they end.
        func ordered(_ x: [Double]) -> [Int32] {
            var keys = x.map { RadixSort.key($0) }
            var order = (0..<pieceCount).map { Int32($0) }
            RadixSort.sort(&keys, &order)
            return order
        }
        let starts = ordered(low)
        let ends = ordered(high)

        var active: [Int32] = []
        var tested = Set<UInt64>()
        var hits = IntersectionHits()

        /// Whether the curves of two pieces meet anywhere but a joint.
        func meet(_ a: Int32, _ b: Int32) -> Bool {
            let (i, j) = (Int(min(owner[Int(a)], owner[Int(b)])), Int(max(owner[Int(a)], owner[Int(b)])))
            guard i != j else { return false }
            guard tested.insert(UInt64(i) << 32 | UInt64(j)).inserted else { return false }
            hits.removeAll()
            intersect(i, with: j, of: self, into: &hits)
            for k in 0..<hits.count {
                let hit = hits[k]
                if entries[i].next == j && hit.t1 == 1 && hit.t2 == 0 { continue }
                if entries[j].next == i && hit.t1 == 0 && hit.t2 == 1 { continue }
                return true
            }
            return false
        }

        var s = 0
        var e = 0
        while e < pieceCount {
            // Pieces ending at or before the next start leave first; once
            // all have started, the rest leave in turn, each leaving its
            // neighbours side by side.
            if s == pieceCount || high[Int(ends[e])] <= low[Int(starts[s])] {
                let leaving = ends[e]
                e += 1
                guard let at = active.firstIndex(of: leaving) else { return false }
                active.remove(at: at)
                if at > 0 && at < active.count && meet(active[at - 1], active[at]) { return false }
                continue
            }
            let next = Int(starts[s])
            s += 1
            // Where the new piece goes, by height where it starts.
            let x = low[next]
            let entering = pieces[next]
            let y = entering.p0.x < entering.p3.x ? entering.p0.y : entering.p3.y
            var lo = 0
            var hi = active.count
            while lo < hi {
                let mid = (lo + hi) / 2
                let other = Int(active[mid])
                let height = Self.y(of: pieces[other], atX: x)
                var below = height < y
                if abs(height - y) <= tolerance {
                    // Starting on another piece: order them a little on,
                    // halfway to where the first of them ends.
                    let further = x + 0.5 * (min(high[other], high[next]) - x)
                    guard further > x else { return false }
                    let a = Self.y(of: pieces[other], atX: further)
                    let b = Self.y(of: entering, atX: further)
                    guard abs(a - b) > tolerance else { return false }
                    below = a < b
                }
                if below { lo = mid + 1 } else { hi = mid }
            }
            active.insert(Int32(next), at: lo)
            guard active.count <= maxActive else { return false }
            if lo > 0 && meet(active[lo - 1], active[lo]) { return false }
            if lo + 1 < active.count && meet(active[lo], active[lo + 1]) { return false }
        }
        return true
    }

    /// Whether every curve's ends meet only the ends of its neighbours in
    /// the subpath, at their joint, and no other curve's ends.
    private func endPointsMeetOnlyAtJoints(tolerance: Double) -> Bool {
        let n = entries.count
        // End point 2i is curve i's start, 2i + 1 its end.
        var ends = VertexSet()
        for entry in entries {
            _ = ends.add(entry.curve.from)
            _ = ends.add(entry.curve.to)
        }
        ends.mergeNearby(tolerance: tolerance)
        var count = [Int8](repeating: 0, count: 2 * n)
        for k in 0..<(2 * n) {
            let root = ends.flattenedRoot(k)
            count[root] = count[root] &+ 1
            guard count[root] <= 2 else { return false }
        }
        for k in 0..<(2 * n) {
            let root = ends.flattenedRoot(k)
            guard root != k else { continue }
            // Two ends together: one curve's end and its neighbour's start.
            let (first, second) = (min(root, k), max(root, k))
            let (i, j) = (first / 2, second / 2)
            let joined: Bool
            switch (first & 1, second & 1) {
            case (1, 0): joined = entries[i].next == j
            case (0, 1): joined = entries[j].next == i
            default: joined = false
            }
            guard joined else { return false }
        }
        return true
    }

    /// The height of a piece, monotone in x, at `x`: Newton's method kept
    /// within a shrinking bracket. Ends outside the piece clamp to it.
    static func y(of piece: CurvePiece, atX x: Double) -> Double {
        let (x0, x1, x2, x3) = (piece.p0.x, piece.p1.x, piece.p2.x, piece.p3.x)
        let rising = x3 > x0
        if (x <= x0) == rising { return piece.p0.y }
        if (x >= x3) == rising { return piece.p3.y }
        let a = -x0 + 3 * x1 - 3 * x2 + x3
        let b = 3 * x0 - 6 * x1 + 3 * x2
        let c = 3 * (x1 - x0)
        let d = x0 - x
        var lo = 0.0
        var hi = 1.0
        var t = d / (x0 - x3)
        if !(t >= 0 && t <= 1) { t = 0.5 }
        for _ in 0..<64 {
            let f = ((a * t + b) * t + c) * t + d
            if f == 0 { break }
            if (f > 0) == rising { hi = t } else { lo = t }
            let slope = (3 * a * t + 2 * b) * t + c
            var next = slope != 0 ? t - f / slope : (lo + hi) / 2
            if !(next > lo && next < hi) { next = (lo + hi) / 2 }
            if abs(next - t) <= 1e-15 || hi - lo <= 1e-15 {
                t = next
                break
            }
            t = next
        }
        let u = 1 - t
        return u * u * u * piece.p0.y + 3 * u * u * t * piece.p1.y + 3 * u * t * t * piece.p2.y + t * t * t * piece.p3.y
    }
}
