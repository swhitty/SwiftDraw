//
//  BezierPath+LineGraph.swift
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

//  The boolean engine for outlines made only of lines, as polygons are:
//  the same steps as the general one, with compact pieces and a cheaper
//  classification.
//
//  1. Lines are split at every crossing, as in `PieceGraph`, into pieces
//     kept as their two vertices and the line they came from.
//  2. Pieces between the same two vertices coincide, and are grouped.
//  3. Split at every crossing, the pieces meet only at vertices. Round a
//     vertex they divide the plane near it into wedges, and crossing a
//     piece changes the windings by its operand, up or down by its
//     direction. So the windings of one wedge give every wedge at the
//     vertex, and from there the far ends of its pieces: one known winding
//     settles a whole connected graph. The region beyond the leftmost
//     vertex is outside everything, so the graph holding it needs no test
//     at all; any other gets one test beside a piece.
//  4. Kept pieces are joined into loops by the sharpest left turn, as in
//     `PieceGraph`, with neighbouring pieces of one line joined back.
//
//  Each piece is reached from both its ends, and the two windings must
//  agree. Where they don't, as where rounding left the graph inconsistent,
//  where pieces leave a vertex in one direction, so their order round it is
//  unclear, or where a loop doesn't close, the engine gives up and the
//  general one runs instead.

struct LineGraph {

    let table: CurveTable
    let scale: Double
    var vertices = VertexSet()
    /// Each piece's vertices, and the table entry it is part of.
    var pieceStart: [Int32] = []
    var pieceEnd: [Int32] = []
    var pieceEntry: [Int32] = []
    /// Each entry's operand.
    private var operand: [Int8] = []

    /// A graph for `table`, or nil if it holds anything but lines.
    init?(table: CurveTable) {
        var scale = 0.0
        for entry in table.entries {
            guard entry.curve.order == .line else { return nil }
            scale = max(scale, entry.curve.controlScale)
        }
        self.table = table
        self.scale = max(scale, 1e-300)
    }

    /// The result's outline as closed loops, fill on the left of each, or
    /// nil where this engine can't be sure of it.
    mutating func loops(_ keep: (Int, Int) -> Bool) -> [OutlineLoop]? {
        split()
        guard !pieceStart.isEmpty else { return [] }
        let groups = coincidentGroups()
        guard let left = windings(groups) else { return nil }

        // Keep a group's lead where the result is filled on one side of it
        // and not the other, turned so the fill lies on its left. Listed in
        // piece order, so loops start where the general engine's do.
        let count = pieceStart.count
        var turn = [Int8](repeating: 0, count: count)
        for g in groups.lead.indices where left.known[g] {
            let l = left.value[g]
            let c = groups.change[g]
            let r = (l.0 - c.0, l.1 - c.1)
            let fillLeft = keep(Int(l.0), Int(l.1))
            let fillRight = keep(Int(r.0), Int(r.1))
            guard fillLeft != fillRight else { continue }
            turn[Int(groups.lead[g])] = fillLeft ? 1 : -1
        }
        var kept: [Int32] = []
        var forward: [Bool] = []
        for k in 0..<count where turn[k] != 0 {
            kept.append(Int32(k))
            forward.append(turn[k] > 0)
        }
        return assemble(kept, forward)
    }

    // MARK: Splitting

    private mutating func split() {
        let entries = table.entries
        let count = entries.count
        operand.reserveCapacity(count)
        for entry in entries { operand.append(Int8(truncatingIfNeeded: entry.operand)) }

        var entryStart = [Int](repeating: 0, count: count)
        var entryEnd = [Int](repeating: 0, count: count)
        for index in 0..<count {
            let curve = entries[index].curve
            // A line starting where the one before ended shares its vertex.
            if index > 0, entries[index - 1].curve.to == curve.from {
                entryStart[index] = entryEnd[index - 1]
            } else {
                entryStart[index] = vertices.add(curve.from)
            }
            entryEnd[index] = vertices.add(curve.to)
        }

        struct Split { var entry: Int; var t: Double; var vertex: Int }
        var splits: [Split] = []
        splits.reserveCapacity(count)
        var found = vertices
        func record(_ entry: Int, _ t: Double, _ vertex: Int) {
            if t == 0 {
                found.union(vertex, entryStart[entry])
            } else if t == 1 {
                found.union(vertex, entryEnd[entry])
            } else {
                splits.append(Split(entry: entry, t: t, vertex: vertex))
            }
        }
        table.forEachIntersection { i, j, hit in
            let vertex = found.add(hit.point)
            record(i, hit.t1, vertex)
            record(j, hit.t2, vertex)
        }
        vertices = found
        vertices.mergeNearby(tolerance: scale * 1e-9)

        // Splits by entry, through buckets, then by parameter within each.
        var bucket = [Int](repeating: 0, count: count + 1)
        for split in splits { bucket[split.entry + 1] += 1 }
        for e in 0..<count { bucket[e + 1] += bucket[e] }
        var ordered = splits
        do {
            var fill = bucket
            for split in splits {
                ordered[fill[split.entry]] = split
                fill[split.entry] += 1
            }
        }
        for e in 0..<count where bucket[e + 1] - bucket[e] > 1 {
            ordered[bucket[e]..<bucket[e + 1]].sort { $0.t < $1.t }
        }

        // At most a piece per line and one more per split, written through
        // spans and trimmed after.
        let capacity = count + splits.count
        var pieceStart = [Int32](repeating: 0, count: capacity)
        var pieceEnd = [Int32](repeating: 0, count: capacity)
        var pieceEntry = [Int32](repeating: 0, count: capacity)
        let vertices = self.vertices
        let tiny = scale * 1e-9
        var made = 0
        do {
            var starts = pieceStart.mutableSpan
            var ends = pieceEnd.mutableSpan
            var lines = pieceEntry.mutableSpan
            var k = 0
            for index in 0..<count {
                let length = entries[index].curve.from.distance(to: entries[index].curve.to)
                var t0 = 0.0
                var v0 = vertices.flattenedRoot(entryStart[index])
                let last = bucket[index + 1]
                // Each split, then the line's end.
                while k <= last {
                    let v: Int
                    if k < last {
                        let split = ordered[k]
                        k += 1
                        v = vertices.flattenedRoot(split.vertex)
                        // A split merged into the vertex before adds nothing.
                        guard split.t > t0, v != v0 || (split.t - t0) * length > tiny else { continue }
                        t0 = split.t
                    } else {
                        k += 1
                        v = vertices.flattenedRoot(entryEnd[index])
                    }
                    // Ends merged into one vertex leave nothing.
                    if v != v0 {
                        starts[made] = Int32(v0)
                        ends[made] = Int32(v)
                        lines[made] = Int32(index)
                        made += 1
                    }
                    v0 = v
                }
                k = last
            }
        }
        pieceStart.removeLast(capacity - made)
        pieceEnd.removeLast(capacity - made)
        pieceEntry.removeLast(capacity - made)
        self.pieceStart = pieceStart
        self.pieceEnd = pieceEnd
        self.pieceEntry = pieceEntry
    }

    // MARK: Coincident pieces

    /// Pieces between the same two vertices, grouped, each group led by one
    /// of them.
    struct Groups {
        var lead: [Int32] = []
        /// How crossing the lead from left to right changes the windings:
        /// down by one for each member running along it, up for each
        /// running against it.
        var change: [(Int32, Int32)] = []
    }

    private func coincidentGroups() -> Groups {
        let count = pieceStart.count
        let vertexCount = vertices.count
        // Pieces by their lower vertex, through a count of each: vertex
        // numbers are small and dense, so this is one pass, not a sort.
        var bucket = [Int32](repeating: 0, count: vertexCount + 1)
        var order = [Int32](repeating: 0, count: count)
        do {
            var counts = bucket.mutableSpan
            let starts = pieceStart.span
            let ends = pieceEnd.span
            for k in 0..<count { counts[Int(min(starts[k], ends[k])) + 1] += 1 }
            for v in 0..<vertexCount { counts[v + 1] += counts[v] }
        }
        do {
            let starts = pieceStart.span
            let ends = pieceEnd.span
            var fill = bucket
            var next = fill.mutableSpan
            var out = order.mutableSpan
            for k in 0..<count {
                let low = Int(min(starts[k], ends[k]))
                out[Int(next[low])] = Int32(k)
                next[low] += 1
            }
        }

        // Within a vertex's pieces, those sharing the upper vertex too
        // coincide. There are only a few, so they are matched directly.
        var groups = Groups()
        groups.lead.reserveCapacity(count)
        groups.change.reserveCapacity(count)
        var taken = [Bool](repeating: false, count: count)
        for v in 0..<vertexCount {
            let lo = Int(bucket[v])
            let hi = Int(bucket[v + 1])
            for i in lo..<hi {
                let lead = Int(order[i])
                guard !taken[lead] else { continue }
                let high = max(pieceStart[lead], pieceEnd[lead])
                var step: (Int32, Int32) = (0, 0)
                for j in i..<hi {
                    let k = Int(order[j])
                    guard !taken[k], max(pieceStart[k], pieceEnd[k]) == high else { continue }
                    taken[k] = true
                    let along: Int32 = pieceStart[k] == pieceStart[lead] ? 1 : -1
                    if operand[Int(pieceEntry[k])] == 0 { step.0 += along } else { step.1 += along }
                }
                groups.lead.append(Int32(lead))
                groups.change.append(step)
            }
        }
        return groups
    }

    // MARK: Windings

    /// The windings left of each group's lead, where known.
    struct Windings {
        var value: [(Int32, Int32)]
        var known: [Bool]
    }

    /// One end of a group's lead piece, at a vertex.
    private struct End {
        var group: Int32
        /// Whether the piece leaves the vertex here, rather than arrives.
        var outgoing: Bool
        /// The direction away from the vertex, and its anticlockwise angle
        /// from +x as a diamond angle in 0..<4.
        var direction: Point
        var angle: Double
    }

    /// The windings left of each group's lead, or nil if the graph isn't
    /// consistent. Arrays are sized first and used through spans, so writes
    /// don't check that they are uniquely held.
    private func windings(_ groups: Groups) -> Windings? {
        let groupCount = groups.lead.count
        let vertexCount = vertices.count

        var slotStart = [Int](repeating: 0, count: vertexCount + 1)
        do {
            var slots = slotStart.mutableSpan
            for g in 0..<groupCount {
                let piece = Int(groups.lead[g])
                slots[Int(pieceStart[piece]) + 1] += 1
                slots[Int(pieceEnd[piece]) + 1] += 1
            }
            for v in 0..<vertexCount { slots[v + 1] += slots[v] }
        }

        // The ends at each vertex, sorted anticlockwise.
        var ends = [End](
            repeating: End(group: 0, outgoing: false, direction: .zero, angle: 0),
            count: slotStart[vertexCount]
        )
        var clear = [Bool](repeating: false, count: vertexCount)
        var widest = 1
        do {
            var out = ends.mutableSpan
            var fill = slotStart
            var next = fill.mutableSpan
            let east = Point(x: 1, y: 0)
            for g in 0..<groupCount {
                let piece = Int(groups.lead[g])
                let (start, end) = (Int(pieceStart[piece]), Int(pieceEnd[piece]))
                let d = vertices.point(end) - vertices.point(start)
                out[next[start]] = End(
                    group: Int32(g),
                    outgoing: true,
                    direction: d,
                    angle: PieceGraph.anticlockwiseAngle(from: east, to: d)
                )
                next[start] += 1
                out[next[end]] = End(
                    group: Int32(g),
                    outgoing: false,
                    direction: -d,
                    angle: PieceGraph.anticlockwiseAngle(from: east, to: -d)
                )
                next[end] += 1
            }
            // Where two ends leave in one direction their order is unclear,
            // and the walk doesn't go round that vertex.
            var clearOut = clear.mutableSpan
            for v in 0..<vertexCount {
                let lo = slotStart[v]
                let hi = slotStart[v + 1]
                widest = max(widest, hi - lo)
                guard hi - lo >= 2 else { continue }
                for i in (lo + 1)..<hi {
                    let end = out[i]
                    var j = i
                    while j > lo && out[j - 1].angle > end.angle {
                        out[j] = out[j - 1]
                        j -= 1
                    }
                    out[j] = end
                }
                var distinct = true
                for i in lo..<hi {
                    let a = out[i].direction
                    let b = out[i + 1 < hi ? i + 1 : lo].direction
                    // Squared, so no roots: |a × b| ≤ 1e-12 |a| |b|.
                    let cross = a.cross(b)
                    if a.dot(b) > 0 && cross * cross <= 1e-24 * a.lengthSquared * b.lengthSquared {
                        distinct = false
                        break
                    }
                }
                clearOut[v] = distinct
            }
        }

        // The leftmost vertex, lowest of those: nothing reaches past it to
        // the left, so the wedge holding that direction is outside
        // everything. Directions from it run from just past straight down,
        // through east, to straight up; west, angle 2, lies in the wedge
        // after the last end below it.
        var outside: (vertex: Int, wedge: Int)?
        do {
            var leftmost = -1
            var lowest = Point(x: .infinity, y: .infinity)
            for v in 0..<vertexCount where slotStart[v + 1] > slotStart[v] {
                let p = vertices.point(v)
                if p.x < lowest.x || (p.x == lowest.x && p.y < lowest.y) {
                    leftmost = v
                    lowest = p
                }
            }
            if leftmost >= 0, clear[leftmost] {
                let lo = slotStart[leftmost]
                var j = slotStart[leftmost + 1] - 1
                while j > lo && ends[j].angle >= 2 { j -= 1 }
                if ends[j].angle < 2 { outside = (leftmost, j - lo) }
            }
        }

        // What the walk needs of each end, in the ends' order, so going round
        // a vertex reads one run of memory: the group, the vertex at the
        // piece's far end, and the change crossing it anticlockwise makes,
        // from its right to its left when it leaves, the reverse when it
        // arrives.
        struct Step {
            var group: Int32
            var far: Int32
            var delta: (Int32, Int32)
            var outgoing: Bool
        }
        let slotCount = ends.count
        var steps = [Step](repeating: Step(group: 0, far: 0, delta: (0, 0), outgoing: false), count: slotCount)
        do {
            var out = steps.mutableSpan
            let ends = ends.span
            let change = groups.change.span
            let lead = groups.lead.span
            for s in 0..<slotCount {
                let end = ends[s]
                let g = Int(end.group)
                let piece = Int(lead[g])
                let c = change[g]
                out[s] = Step(
                    group: end.group,
                    far: end.outgoing ? pieceEnd[piece] : pieceStart[piece],
                    delta: end.outgoing ? c : (-c.0, -c.1),
                    outgoing: end.outgoing
                )
            }
        }

        // Windings left of each group's lead, `unknown` in the first until
        // found. Compared a field at a time: tuples compare generically.
        let unknown = Int32.min
        var values = [(Int32, Int32)](repeating: (unknown, unknown), count: groupCount)
        var done = [Bool](repeating: false, count: vertexCount)
        var wedges = [(Int32, Int32)](repeating: (0, 0), count: widest)
        // Each group is found once, and pushes one vertex then, or two as a
        // seed: the stack never holds more than that.
        var stack = [Int32](repeating: 0, count: 2 * groupCount + 2)
        var index: WindingIndex?
        var nextSeed = 0
        do {
            var left = values.mutableSpan
            var done = done.mutableSpan
            var wedges = wedges.mutableSpan
            var stack = stack.mutableSpan
            var top = 0
            let steps = steps.span
            let slotStart = slotStart.span
            let clear = clear.span
            let lead = groups.lead.span

            while true {
                // The next vertex to go round, and what fixes its windings:
                // the outside wedge, or an end whose windings are known.
                var v: Int
                var outsideWedge = -1
                if let o = outside {
                    (v, outsideWedge) = o
                    outside = nil
                } else if top > 0 {
                    top -= 1
                    v = Int(stack[top])
                } else {
                    // A graph not reached yet: test beside one piece of it.
                    while nextSeed < groupCount && left[nextSeed].0 != unknown { nextSeed += 1 }
                    guard nextSeed < groupCount else { break }
                    let g = nextSeed
                    nextSeed += 1
                    if index == nil { index = WindingIndex(table) }
                    let piece = Int(lead[g])
                    guard let windings = windingsLeft(of: piece, index: index!) else { continue }
                    left[g] = (Int32(windings.0), Int32(windings.1))
                    stack[top] = pieceStart[piece]
                    stack[top + 1] = pieceEnd[piece]
                    top += 2
                    continue
                }
                guard !done[v], clear[v] else { continue }
                let lo = slotStart[v]
                let k = slotStart[v + 1] - lo
                var knownSlot = -1
                if outsideWedge < 0 {
                    for i in 0..<k where left[Int(steps[lo + i].group)].0 != unknown {
                        knownSlot = i
                        break
                    }
                    guard knownSlot >= 0 else { continue }
                }
                done[v] = true

                // Wedge i lies anticlockwise after end i.
                var w: (Int32, Int32) = (0, 0)
                wedges[0] = w
                for i in 1..<k {
                    let d = steps[lo + i].delta
                    w = (w.0 &+ d.0, w.1 &+ d.1)
                    wedges[i] = w
                }
                // All the way round, the windings come back to where they
                // began.
                let d = steps[lo].delta
                guard w.0 &+ d.0 == 0, w.1 &+ d.1 == 0 else { return nil }

                // Left of a leaving piece is the wedge after it; of an
                // arriving one, the wedge before.
                var shift: (Int32, Int32)
                if outsideWedge >= 0 {
                    shift = (-wedges[outsideWedge].0, -wedges[outsideWedge].1)
                } else {
                    let step = steps[lo + knownSlot]
                    let r = step.outgoing ? wedges[knownSlot] : wedges[knownSlot == 0 ? k - 1 : knownSlot - 1]
                    let value = left[Int(step.group)]
                    shift = (value.0 &- r.0, value.1 &- r.1)
                }
                for i in 0..<k {
                    let step = steps[lo + i]
                    let g = Int(step.group)
                    let r = step.outgoing ? wedges[i] : wedges[i == 0 ? k - 1 : i - 1]
                    let value = (r.0 &+ shift.0, r.1 &+ shift.1)
                    let existing = left[g]
                    if existing.0 != unknown {
                        // Reached before, from its other end: they must agree.
                        guard existing.0 == value.0, existing.1 == value.1 else { return nil }
                        continue
                    }
                    left[g] = value
                    stack[top] = step.far
                    top += 1
                }
            }
        }
        var known = [Bool](repeating: false, count: groupCount)
        do {
            var out = known.mutableSpan
            for g in 0..<groupCount { out[g] = values[g].0 != unknown }
        }
        return Windings(value: values, known: known)
    }

    /// The windings just left of a piece, tested at a point beside its
    /// middle.
    private func windingsLeft(of piece: Int, index: WindingIndex) -> (Int, Int)? {
        let a = vertices.point(Int(pieceStart[piece]))
        let b = vertices.point(Int(pieceEnd[piece]))
        let d = b - a
        let length = d.length
        guard length > 0, length.isFinite else { return nil }
        let normal = d.perpendicular / length
        // A piece much shorter than the usual offset is tested closer in,
        // so the test stays beside it.
        let offset = scale * 1e-7
        let reach = min(offset, max(0.25 * length, offset * 1e-5))
        return index.windings(at: a.interpolated(to: b, at: 0.5) + normal * reach)
    }

    // MARK: Assembly

    /// Joins kept pieces into loops: from each vertex by the sharpest left
    /// turn, as `PieceGraph` does. Nil if a walk comes to a dead end.
    private func assemble(_ kept: [Int32], _ forward: [Bool]) -> [OutlineLoop]? {
        guard !kept.isEmpty else { return [] }
        let vertexCount = vertices.count
        var from = [Int32](repeating: 0, count: kept.count)
        var to = [Int32](repeating: 0, count: kept.count)
        for k in kept.indices {
            let piece = Int(kept[k])
            (from[k], to[k]) = forward[k] ? (pieceStart[piece], pieceEnd[piece]) : (pieceEnd[piece], pieceStart[piece])
        }

        // Kept pieces leaving each vertex, as compressed rows.
        var outgoingStart = [Int](repeating: 0, count: vertexCount + 1)
        for k in kept.indices { outgoingStart[Int(from[k]) + 1] += 1 }
        for v in 0..<vertexCount { outgoingStart[v + 1] += outgoingStart[v] }
        var outgoing = [Int32](repeating: 0, count: kept.count)
        do {
            var fill = outgoingStart
            for k in kept.indices {
                outgoing[fill[Int(from[k])]] = Int32(k)
                fill[Int(from[k])] += 1
            }
        }

        var used = [Bool](repeating: false, count: kept.count)
        var loops: [OutlineLoop] = []
        var loop: [Int] = []
        for first in kept.indices where !used[first] {
            loop.removeAll(keepingCapacity: true)
            loop.append(first)
            used[first] = true
            var current = first
            while to[current] != from[first] {
                let v = Int(to[current])
                let lo = outgoingStart[v]
                let hi = outgoingStart[v + 1]
                var next = -1
                if hi - lo == 1 {
                    let only = Int(outgoing[lo])
                    if !used[only] { next = only }
                } else {
                    // The one turning most sharply left, measured
                    // anticlockwise from the way back.
                    let here = vertices.point(v)
                    let back = vertices.point(Int(from[current])) - here
                    var best = -1.0
                    for s in lo..<hi {
                        let candidate = Int(outgoing[s])
                        guard !used[candidate] else { continue }
                        let angle = PieceGraph.anticlockwiseAngle(
                            from: back,
                            to: vertices.point(Int(to[candidate])) - here
                        )
                        if angle > best {
                            best = angle
                            next = candidate
                        }
                    }
                }
                guard next >= 0 else { return nil }
                used[next] = true
                loop.append(next)
                current = next
            }

            // The loop's lines, with neighbouring pieces of one line, run
            // the same way, joined back together. Start where a join can't
            // span the loop's end and start.
            func joins(_ a: Int, _ b: Int) -> Bool {
                pieceEntry[Int(kept[a])] == pieceEntry[Int(kept[b])] && forward[a] == forward[b]
            }
            let n = loop.count
            var startOffset = 0
            if n > 1 {
                for offset in 0..<n where !joins(loop[(offset + n - 1) % n], loop[offset]) {
                    startOffset = offset
                    break
                }
            }
            var curves: [BezierCurve] = []
            curves.reserveCapacity(n)
            var k = 0
            while k < n {
                let firstPiece = loop[(startOffset + k) % n]
                var last = firstPiece
                k += 1
                while k < n {
                    let next = loop[(startOffset + k) % n]
                    guard joins(last, next) else { break }
                    last = next
                    k += 1
                }
                curves.append(
                    BezierCurve(from: vertices.point(Int(from[firstPiece])), to: vertices.point(Int(to[last])))
                )
            }
            loops.append(OutlineLoop(curves: curves))
        }
        return loops
    }
}
