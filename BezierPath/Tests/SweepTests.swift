//
//  SweepTests.swift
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

//  The sweep may say nothing crosses only when nothing does: checked
//  against testing every pair.

@testable import SwiftDrawBezierPath
import Foundation
import Testing

struct SweepTests {

    func table(_ path: borrowing BezierPath) -> CurveTable {
        var table = CurveTable()
        table.append(path, operand: 0, closingOpenSubpaths: true)
        return table
    }

    /// Whether any two curves meet but at a joint, testing every pair.
    func anyMeet(_ table: CurveTable) -> Bool {
        var hits = IntersectionHits()
        for i in table.entries.indices {
            for j in (i + 1)..<table.entries.count {
                hits.removeAll()
                table.intersect(i, with: j, of: table, into: &hits)
                for k in 0..<hits.count {
                    let hit = hits[k]
                    if table.entries[i].next == j && hit.t1 == 1 && hit.t2 == 0 { continue }
                    if table.entries[j].next == i && hit.t1 == 0 && hit.t2 == 1 { continue }
                    return true
                }
            }
        }
        return false
    }

    func ellipse(cx: Double, cy: Double, rx: Double, ry: Double, clockwise: Bool = false) -> String {
        let k = 0.5522847498307936
        let (sx, sy) = (rx, clockwise ? -ry : ry)
        return "M \(cx + sx) \(cy) "
            + "C \(cx + sx) \(cy + k * sy) \(cx + k * sx) \(cy + sy) \(cx) \(cy + sy) "
            + "C \(cx - k * sx) \(cy + sy) \(cx - sx) \(cy + k * sy) \(cx - sx) \(cy) "
            + "C \(cx - sx) \(cy - k * sy) \(cx - k * sx) \(cy - sy) \(cx) \(cy - sy) "
            + "C \(cx + k * sx) \(cy - sy) \(cx + sx) \(cy - k * sy) \(cx + sx) \(cy) Z "
    }

    /// Rings 2 apart, each centre moved up to `jitter` at random.
    func rings(_ count: Int, jitter: Double, seed: UInt64) throws -> BezierPath {
        var rng = SplitMix64(seed: seed)
        var data = ""
        for ring in 0..<count {
            let r = 200 - 2 * Double(ring)
            let dx = Double.random(in: -jitter...jitter, using: &rng)
            let dy = Double.random(in: -jitter...jitter, using: &rng)
            data += ellipse(cx: 500 + dx, cy: 500 + dy, rx: r, ry: r * 0.8, clockwise: ring % 3 == 0)
        }
        return try BezierPath(svgPathData: data)
    }

    @Test
    func concentricRingsMeetNowhere() throws {
        let path = try rings(60, jitter: 0, seed: 1)
        let table = table(path)
        #expect(table.meetsOnlyAtJoints())
        #expect(!anyMeet(table))
    }

    /// Moved less than the gap, they still don't meet, and the sweep can
    /// tell; moved more, some cross, and it must not say otherwise.
    @Test(arguments: [0.4, 0.9, 1.5, 3.0, 8.0])
    func jitteredRings(_ jitter: Double) throws {
        for seed in 0..<8 {
            let path = try rings(40, jitter: jitter, seed: UInt64(seed))
            let table = table(path)
            let swept = table.meetsOnlyAtJoints()
            let meet = anyMeet(table)
            #expect(!(swept && meet), "jitter \(jitter) seed \(seed): the sweep missed a crossing")
            if jitter < 0.5 { #expect(swept, "jitter \(jitter) seed \(seed)") }
        }
    }

    /// Random ellipses, most crossing: the sweep must never claim none do
    /// when some do.
    @Test(arguments: 0..<20)
    func randomEllipses(_ seed: Int) throws {
        var rng = SplitMix64(seed: UInt64(seed))
        var data = ""
        for _ in 0..<Int.random(in: 3...30, using: &rng) {
            data += ellipse(
                cx: Double.random(in: 0...100, using: &rng),
                cy: Double.random(in: 0...100, using: &rng),
                rx: Double.random(in: 1...60, using: &rng),
                ry: Double.random(in: 1...60, using: &rng),
                clockwise: Bool.random(using: &rng)
            )
        }
        let table = table(try BezierPath(svgPathData: data))
        #expect(!(table.meetsOnlyAtJoints() && anyMeet(table)))
    }

    /// Rings that touch at a point, inside or out, or share an end point.
    @Test
    func touchingRingsAreNotMissed() throws {
        let cases = [
            // Tangent inside at the right.
            ellipse(cx: 0, cy: 0, rx: 10, ry: 10) + ellipse(cx: 5, cy: 0, rx: 5, ry: 5),
            // Tangent outside.
            ellipse(cx: 0, cy: 0, rx: 10, ry: 10) + ellipse(cx: 20, cy: 0, rx: 10, ry: 10),
            // Tangent at the top, where neither has an end point.
            ellipse(cx: 0, cy: 0, rx: 10, ry: 10) + ellipse(cx: 0, cy: 15, rx: 5, ry: 5),
            // Touching where one has a joint and the other doesn't.
            ellipse(cx: 0, cy: 0, rx: 10, ry: 10)
                + ellipse(cx: 7.0710678118654755, cy: 7.0710678118654755 + 5, rx: 5, ry: 5),
        ]
        for data in cases {
            var many = data
            // Enough nested rings around them that the sweep is tried.
            for r in stride(from: 40.0, to: 200, by: 2) { many += ellipse(cx: 0, cy: 0, rx: r, ry: r) }
            let table = table(try BezierPath(svgPathData: many))
            #expect(anyMeet(table))
            #expect(!table.meetsOnlyAtJoints())
        }
    }

    /// Normalizing nested rings takes the sweep, and gives every ring back
    /// as it was, nested in the one around it.
    @Test
    func nestedRingsTree() throws {
        let path = try rings(80, jitter: 0.3, seed: 5)
        let tree = path.contourTree(fillRule: .evenOdd)
        #expect(tree.contours.count == 80)
        for (k, contour) in tree.contours.enumerated() {
            #expect(contour.depth == k)
            #expect(contour.parent == (k == 0 ? nil : k - 1))
        }
    }
}
