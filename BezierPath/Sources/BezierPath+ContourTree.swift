//
//  BezierPath+ContourTree.swift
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

//  The filled area's outline as a tree of nested contours, as Clipper2's
//  PolyTree: outer contours at the top, the holes in each beneath it, the
//  islands in each hole beneath that, and so on.
//
//  The fill is normalized into loops that don't cross, outer loops running
//  counter-clockwise (in a y-up system) and holes clockwise. Each loop's
//  parent is found with one ray: from the loop's rightmost point, where its
//  outside lies to the right, the first other loop the ray meets borders
//  the region around it. That loop is either the parent, when it winds the
//  other way, or a sibling, whose parent it shares. A sibling met this way
//  reaches further right, so following siblings always ends.

/// Nested contours of a filled area.
package struct ContourTree: ~Copyable {

    package struct Contour: Hashable, Sendable {
        /// The contour directly around this one, or nil at the top level.
        package var parent: Int?
        /// 0 for top-level outer contours, 1 for their holes, and so on.
        package var depth: Int
        /// Signed area: positive for outer contours, negative for holes.
        package var area: Double
        /// Where the contour's closed subpath lies in `path.segments`.
        package var segments: Range<Int>

        package var isHole: Bool { depth & 1 == 1 }
    }

    /// The contours depth first: each is followed by everything inside it.
    package private(set) var contours: [Contour]
    /// Every contour as one closed subpath, in the order of `contours`.
    package private(set) var path: BezierPath

    /// The contours directly inside `contour`, or the top-level ones for nil.
    package func children(of contour: Int?) -> [Int] {
        guard let contour else { return contours.indices.filter { contours[$0].parent == nil } }
        var result: [Int] = []
        var k = contour + 1
        while k < contours.count && contours[k].depth > contours[contour].depth {
            if contours[k].parent == contour { result.append(k) }
            k += 1
        }
        return result
    }

    /// One contour as a path of its own.
    package func path(of contour: Int) -> BezierPath {
        let segments = path.segments
        var result = BezierPath(capacity: contours[contour].segments.count)
        for k in contours[contour].segments { result.append(segments[k]) }
        return result
    }
}

package extension SegmentContainer where Self: ~Copyable {

    /// The filled area as a tree of nested contours, normalized as by
    /// `normalized(fillRule:)`.
    func contourTree(fillRule: BezierPath.FillRule = .nonZero) -> ContourTree {
        let loops = BooleanOperation.loops(self, BezierPath(), fillRule: fillRule) { a, _ in a }
        return ContourNesting.tree(loops)
    }
}

enum ContourNesting {

    /// Each loop's parent, or -1.
    static func parents(_ loops: [OutlineLoop]) -> (parents: [Int], areas: [Double]) {
        let n = loops.count
        var areas = [Double](repeating: 0, count: n)
        guard n > 0 else { return ([], []) }

        // Every loop's monotone pieces, and its rightmost point.
        var curveCount = 0
        for loop in loops { curveCount += loop.curves.count }
        var pieces: [CurvePiece] = []
        var owner: [Int32] = []
        pieces.reserveCapacity(curveCount * 2)
        owner.reserveCapacity(curveCount * 2)
        var rightmost = [Point](repeating: Point(x: -.infinity, y: 0), count: n)
        for (index, loop) in loops.enumerated() {
            areas[index] = loop.area
            // Nothing meets an isolated loop's box, so no ray reaches it
            // before one that encloses the ray's start.
            if loop.isolated { continue }
            for curve in loop.curves {
                let monotone = MonotonePieces(curve)
                let span = monotone.span
                for k in span.indices {
                    let piece = span[k]
                    pieces.append(piece)
                    owner.append(Int32(index))
                    if piece.p0.x > rightmost[index].x { rightmost[index] = piece.p0 }
                    if piece.p3.x > rightmost[index].x { rightmost[index] = piece.p3 }
                }
            }
        }
        let index = RayIndex(pieces)

        // The first other loop each ray meets.
        var hit = [Int](repeating: -1, count: n)
        for loop in 0..<n where !loops[loop].isolated {
            hit[loop] = index.firstHit(from: rightmost[loop], excluding: loop, owner: owner, pieces: pieces)
        }

        // Opposite winding: the parent. Same: a sibling, sharing its parent.
        var parents = [Int](repeating: -2, count: n)
        var chain: [Int] = []
        func resolve(_ loop: Int) -> Int {
            chain.removeAll(keepingCapacity: true)
            var current = loop
            var parent = -1
            while true {
                if parents[current] != -2 {
                    parent = parents[current]
                    break
                }
                let met = hit[current]
                if met < 0 {
                    parent = -1
                    chain.append(current)
                    break
                }
                if (areas[met] > 0) != (areas[current] > 0) {
                    parents[current] = met
                    parent = met
                    break
                }
                chain.append(current)
                current = met
            }
            for k in chain { parents[k] = parent }
            return parents[loop]
        }
        for loop in 0..<n where parents[loop] == -2 { _ = resolve(loop) }
        return (parents, areas)
    }

    static func tree(_ loops: [OutlineLoop]) -> ContourTree {
        let (parents, areas) = parents(loops)
        let n = loops.count
        // Children lists, then a depth-first walk.
        var childStart = [Int](repeating: 0, count: n + 2)
        for p in parents { childStart[p + 2] += 1 }
        for k in 0..<(n + 1) { childStart[k + 1] += childStart[k] }
        var children = [Int](repeating: 0, count: n)
        var fill = childStart
        for (loop, p) in parents.enumerated() {
            children[fill[p + 1]] = loop
            fill[p + 1] += 1
        }

        var contours: [ContourTree.Contour] = []
        contours.reserveCapacity(n)
        var path = BezierPath()
        var newIndex = [Int](repeating: -1, count: n)
        // (loop, depth) still to visit, in the loops' order.
        var stack: [(Int, Int)] = []
        func push(childrenOf parent: Int, depth: Int) {
            let range = childStart[parent + 1]..<childStart[parent + 2]
            for k in range.reversed() { stack.append((children[k], depth)) }
        }
        push(childrenOf: -1, depth: 0)
        while let (loop, depth) = stack.popLast() {
            let start = path.count
            loops[loop].append(to: &path)
            newIndex[loop] = contours.count
            let parent = parents[loop]
            contours.append(
                ContourTree.Contour(
                    parent: parent >= 0 ? newIndex[parent] : nil,
                    depth: depth,
                    area: areas[loop],
                    segments: start..<path.count
                )
            )
            push(childrenOf: loop, depth: depth + 1)
        }
        return ContourTree(contours: contours, path: path)
    }
}

/// Where a rightward ray crosses a piece.
struct RayCrossing: BitwiseCopyable {
    var piece: Int32
    var x: Double
}

/// Horizontal bands of y-monotone pieces, for finding the nearest piece a
/// rightward ray meets.
struct RayIndex {
    private var minY = 0.0
    private var bandHeight = 1.0
    private var bandStart: [Int] = []
    /// Each band's pieces in order of their left edges.
    private var items: [Int32] = []
    private var itemMinX: [Double] = []
    /// The widest piece in each band: none starting further left reaches x.
    private var bandWidth: [Double] = []

    init(_ pieces: [CurvePiece]) {
        var lo = Double.infinity
        var hi = -Double.infinity
        var heights = 0.0
        for piece in pieces {
            let (a, b) = (min(piece.p0.y, piece.p3.y), max(piece.p0.y, piece.p3.y))
            lo = min(lo, a)
            hi = max(hi, b)
            heights += b - a
        }
        guard lo < hi else {
            bandStart = [0, pieces.count]
            items = (0..<pieces.count).map { Int32($0) }
            minY = lo.isFinite ? lo : 0
            bandHeight = .infinity
            sortBands(pieces)
            return
        }
        // About four bands per average piece height, within reason.
        let average = max(heights / Double(pieces.count), (hi - lo) / 65_536)
        let count = max(1, min(Int(((hi - lo) / (average / 4)).rounded(.up)), 4 * pieces.count + 1, 65_536))
        minY = lo
        bandHeight = (hi - lo) / Double(count)
        var counts = [Int](repeating: 0, count: count + 1)
        for piece in pieces {
            let (a, b) = band(range: piece, bands: count)
            for k in a...b { counts[k + 1] += 1 }
        }
        for k in 0..<count { counts[k + 1] += counts[k] }
        bandStart = counts
        items = [Int32](repeating: 0, count: counts[count])
        var fill = counts
        for (i, piece) in pieces.enumerated() {
            let (a, b) = band(range: piece, bands: count)
            for k in a...b {
                items[fill[k]] = Int32(i)
                fill[k] += 1
            }
        }
        sortBands(pieces)
    }

    private mutating func sortBands(_ pieces: [CurvePiece]) {
        func left(_ i: Int32) -> Double { min(pieces[Int(i)].p0.x, pieces[Int(i)].p3.x) }
        for k in 0..<(bandStart.count - 1) {
            items[bandStart[k]..<bandStart[k + 1]].sort { left($0) < left($1) }
        }
        itemMinX = items.map(left)
        bandWidth = [Double](repeating: 0, count: bandStart.count - 1)
        for k in 0..<(bandStart.count - 1) {
            for i in bandStart[k]..<bandStart[k + 1] {
                let piece = pieces[Int(items[i])]
                bandWidth[k] = max(bandWidth[k], abs(piece.p3.x - piece.p0.x))
            }
        }
    }

    private func band(_ y: Double, bands: Int) -> Int {
        let b = ((y - minY) / bandHeight).rounded(.down)
        return Int(max(0, min(Double(bands - 1), b)))
    }

    private func band(range piece: CurvePiece, bands: Int) -> (Int, Int) {
        (band(min(piece.p0.y, piece.p3.y), bands: bands), band(max(piece.p0.y, piece.p3.y), bands: bands))
    }

    /// The loop whose piece a ray from `point` towards +x meets first, at or
    /// right of the point; -1 if none.
    func firstHit(from point: Point, excluding loop: Int, owner: [Int32], pieces: [CurvePiece]) -> Int {
        let bands = bandStart.count - 1
        guard bands > 0 else { return -1 }
        let k = band(point.y, bands: bands)
        var best = Double.infinity
        var found = -1
        // Skip pieces that end before the point: binary search by left edge.
        let reach = point.x - bandWidth[k]
        var lo = bandStart[k]
        var hi = bandStart[k + 1]
        while lo < hi {
            let mid = (lo + hi) / 2
            if itemMinX[mid] < reach { lo = mid + 1 } else { hi = mid }
        }
        for i in lo..<bandStart[k + 1] {
            // Every piece from here on starts right of the best so far.
            if itemMinX[i] >= best { break }
            let p = Int(items[i])
            guard Int(owner[p]) != loop else { continue }
            let piece = pieces[p]
            let (y0, y3) = (piece.p0.y, piece.p3.y)
            guard min(y0, y3) <= point.y, point.y <= max(y0, y3), y0 != y3 else { continue }
            guard max(piece.p0.x, piece.p3.x) >= point.x else { continue }
            let x = Self.x(of: piece, at: point.y)
            if x >= point.x - 1e-9 * max(1, abs(point.x)) && x < best {
                best = x
                found = Int(owner[p])
            }
        }
        return found
    }

    /// The piece a ray from `point` towards +x meets first, strictly right
    /// of `beyond`, and where; nil if none.
    func firstHit(from point: Point, beyond: Double, pieces: [CurvePiece]) -> (piece: Int, x: Double)? {
        let bands = bandStart.count - 1
        guard bands > 0 else { return nil }
        let k = band(point.y, bands: bands)
        var best = Double.infinity
        var found = -1
        let reach = point.x - bandWidth[k]
        var lo = bandStart[k]
        var hi = bandStart[k + 1]
        while lo < hi {
            let mid = (lo + hi) / 2
            if itemMinX[mid] < reach { lo = mid + 1 } else { hi = mid }
        }
        for i in lo..<bandStart[k + 1] {
            if itemMinX[i] >= best { break }
            let p = Int(items[i])
            let piece = pieces[p]
            let (y0, y3) = (piece.p0.y, piece.p3.y)
            guard min(y0, y3) <= point.y, point.y <= max(y0, y3), y0 != y3 else { continue }
            guard max(piece.p0.x, piece.p3.x) > beyond else { continue }
            let x = Self.x(of: piece, at: point.y)
            if x > beyond && x < best {
                best = x
                found = p
            }
        }
        return found >= 0 ? (found, best) : nil
    }

    /// The first index in band `k` whose piece may reach `x`.
    private func firstReaching(_ x: Double, band k: Int) -> Int {
        let reach = x - bandWidth[k]
        var lo = bandStart[k]
        var hi = bandStart[k + 1]
        while lo < hi {
            let mid = (lo + hi) / 2
            if itemMinX[mid] < reach { lo = mid + 1 } else { hi = mid }
        }
        return lo
    }

    /// Whether a ray at height `y` crosses the piece, counting each piece
    /// over the lower end of its heights but not the upper: a ray through
    /// the joint of two rising pieces crosses one, and one that grazes a
    /// peak or a trough crosses none or both.
    @inline(__always)
    static func crosses(_ piece: CurvePiece, atY y: Double) -> Bool {
        let (y0, y3) = (piece.p0.y, piece.p3.y)
        return y0 < y3 ? (y0 <= y && y < y3) : (y3 <= y && y < y0)
    }

    /// Every piece a ray from `point` towards +x crosses at or right of
    /// `from`, and where, into `found`, in no particular order.
    func crossings(from point: Point, atOrBeyond from: Double, pieces: [CurvePiece], into found: inout [RayCrossing]) {
        found.removeAll(keepingCapacity: true)
        let bands = bandStart.count - 1
        guard bands > 0 else { return }
        let k = band(point.y, bands: bands)
        for i in firstReaching(from, band: k)..<bandStart[k + 1] {
            let p = Int(items[i])
            let piece = pieces[p]
            guard Self.crosses(piece, atY: point.y), max(piece.p0.x, piece.p3.x) >= from else { continue }
            let x = Self.x(of: piece, at: point.y)
            if x >= from { found.append(RayCrossing(piece: Int32(p), x: x)) }
        }
    }

    /// The pieces a ray from `point` towards +x crosses first, strictly
    /// right of `beyond`: every one within `tolerance` of the nearest, and
    /// where, into `found`.
    func nearestCrossings(
        from point: Point,
        beyond: Double,
        tolerance: Double,
        pieces: [CurvePiece],
        into found: inout [RayCrossing]
    ) {
        found.removeAll(keepingCapacity: true)
        let bands = bandStart.count - 1
        guard bands > 0 else { return }
        let k = band(point.y, bands: bands)
        var best = Double.infinity
        for i in firstReaching(beyond, band: k)..<bandStart[k + 1] {
            // Every piece from here on starts right of the nearest so far.
            if itemMinX[i] > best + tolerance { break }
            let p = Int(items[i])
            let piece = pieces[p]
            guard Self.crosses(piece, atY: point.y), max(piece.p0.x, piece.p3.x) > beyond else { continue }
            let x = Self.x(of: piece, at: point.y)
            guard x > beyond, x <= best + tolerance else { continue }
            best = min(best, x)
            found.append(RayCrossing(piece: Int32(p), x: x))
        }
        found.removeAll { $0.x > best + tolerance }
    }

    /// Where a y-monotone piece reaches height `y`: Newton's method kept
    /// within a shrinking bracket.
    static func x(of piece: CurvePiece, at y: Double) -> Double {
        let (y0, y1, y2, y3) = (piece.p0.y, piece.p1.y, piece.p2.y, piece.p3.y)
        let a = -y0 + 3 * y1 - 3 * y2 + y3
        let b = 3 * y0 - 6 * y1 + 3 * y2
        let c = 3 * (y1 - y0)
        let d = y0 - y
        let rising = y3 > y0
        var lo = 0.0
        var hi = 1.0
        var t = d / (y0 - y3)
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
        return u * u * u * piece.p0.x + 3 * u * u * t * piece.p1.x + 3 * u * t * t * piece.p2.x + t * t * t * piece.p3.x
    }
}
