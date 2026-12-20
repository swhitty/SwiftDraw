//
//  LineGraphTests.swift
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

//  The polygon engine must give what the general one gives.

@testable import SwiftDrawBezierPath
import Foundation
import Testing

struct LineGraphTests {

    static let operations: [(String, @Sendable (Bool, Bool) -> Bool)] = [
        ("union", { $0 || $1 }),
        ("intersection", { $0 && $1 }),
        ("subtract", { $0 && !$1 }),
        ("xor", { $0 != $1 }),
    ]
    static let fillRules: [BezierPath.FillRule] = [.nonZero, .evenOdd, .positive, .negative]

    func table(_ a: borrowing BezierPath, _ b: borrowing BezierPath) -> CurveTable {
        var table = CurveTable()
        table.append(a, operand: 0, closingOpenSubpaths: true)
        table.append(b, operand: 1, closingOpenSubpaths: true)
        return table
    }

    /// The general engine's result.
    func general(_ table: CurveTable, _ fillRule: BezierPath.FillRule, _ keep: (Bool, Bool) -> Bool) -> BezierPath {
        var graph = PieceGraph(table: table)
        graph.split()
        graph.classify { keep(fillRule.isInside($0), fillRule.isInside($1)) }
        var result = BezierPath()
        for loop in graph.assemble() { loop.append(to: &result) }
        return result
    }

    /// The polygon engine's result, or nil if it declined.
    func lines(_ table: CurveTable, _ fillRule: BezierPath.FillRule, _ keep: (Bool, Bool) -> Bool) -> BezierPath? {
        guard var graph = LineGraph(table: table),
            let loops = graph.loops({ keep(fillRule.isInside($0), fillRule.isInside($1)) })
        else { return nil }
        var result = BezierPath()
        for loop in loops { loop.append(to: &result) }
        return result
    }

    /// Checks every operation and fill rule: both engines give the same
    /// lines, and fill the same points. Returns how many the line engine
    /// declined.
    @discardableResult
    func checkAll(_ a: borrowing BezierPath, _ b: borrowing BezierPath, _ label: String) -> Int {
        var declined = 0
        var rng = SplitMix64(seed: 11)
        let (boxA, boxB) = (a.bounds, b.bounds)
        let low = Point(min(boxA.min.x, boxB.min.x), min(boxA.min.y, boxB.min.y))
        let high = Point(max(boxA.max.x, boxB.max.x), max(boxA.max.y, boxB.max.y))
        let probes = (0..<200).map { _ in
            Point(Double.random(in: low.x...high.x, using: &rng), Double.random(in: low.y...high.y, using: &rng))
        }
        for (name, keep) in Self.operations {
            for rule in Self.fillRules {
                let table = table(a, b)
                let general = general(table, rule, keep)
                guard let lines = lines(table, rule, keep) else {
                    declined += 1
                    continue
                }
                #expect(
                    lines.count == general.count,
                    "\(label) \(name) \(rule): \(lines.count) segments, against \(general.count)"
                )
                let differ = probes.filter { lines.contains($0) != general.contains($0) }
                #expect(differ.isEmpty, "\(label) \(name) \(rule): fills differ at \(differ.prefix(3))")
            }
        }
        return declined
    }

    func polygon(_ points: [Point]) -> String {
        var data = "M \(points[0].x) \(points[0].y)"
        for p in points.dropFirst() { data += " L \(p.x) \(p.y)" }
        return data + " Z "
    }

    func starPolygons(count: Int, seed: UInt64) throws -> BezierPath {
        var rng = SplitMix64(seed: seed)
        var data = ""
        for _ in 0..<count {
            let center = Point(Double.random(in: 0...100, using: &rng), Double.random(in: 0...100, using: &rng))
            let sides = Int.random(in: 3...12, using: &rng)
            let clockwise = Bool.random(using: &rng)
            var points: [Point] = []
            for k in 0..<sides {
                let angle = Double(k) / Double(sides) * 2 * .pi * (clockwise ? -1 : 1)
                let r = Double.random(in: 5...25, using: &rng)
                points.append(Point(center.x + r * cos(angle), center.y + r * sin(angle)))
            }
            data += polygon(points)
        }
        return try BezierPath(svgPathData: data)
    }

    func tangledPolygons(count: Int, seed: UInt64) throws -> BezierPath {
        var rng = SplitMix64(seed: seed)
        var data = ""
        for _ in 0..<count {
            let points = (0..<Int.random(in: 3...9, using: &rng)).map { _ in
                Point(Double.random(in: 0...100, using: &rng), Double.random(in: 0...100, using: &rng))
            }
            data += polygon(points)
        }
        return try BezierPath(svgPathData: data)
    }

    @Test(arguments: 0..<12)
    func randomStarPolygons(_ seed: Int) throws {
        let a = try starPolygons(count: 15, seed: UInt64(seed))
        let b = try starPolygons(count: 15, seed: UInt64(seed + 100))
        let declined = checkAll(a, b, "stars \(seed)")
        #expect(declined == 0)
    }

    @Test(arguments: 0..<12)
    func randomTangledPolygons(_ seed: Int) throws {
        let a = try tangledPolygons(count: 4, seed: UInt64(seed))
        let b = try tangledPolygons(count: 4, seed: UInt64(seed + 100))
        let declined = checkAll(a, b, "tangled \(seed)")
        #expect(declined == 0)
    }

    /// Squares sharing edges, against the same grid half a square along:
    /// edges overlap along their length.
    @Test
    func gridsSharingEdges() throws {
        var a = ""
        var b = ""
        for row in 0..<4 {
            for column in 0..<4 {
                let (x, y) = (Double(column) * 10, Double(row) * 10)
                a += Shapes.rect(x: x, y: y, width: 10, height: 10)
                b += Shapes.rect(x: x + 5, y: y, width: 10, height: 10, clockwise: row % 2 == 0)
            }
        }
        let declined = checkAll(try BezierPath(svgPathData: a), try BezierPath(svgPathData: b), "grids")
        #expect(declined == 0)
    }

    /// A square with a hole, an island in the hole, and a square across
    /// them: graphs apart from the leftmost one need their own tests.
    @Test
    func holesAndIslands() throws {
        let a = try BezierPath(
            svgPathData:
                Shapes.rect(x: 0, y: 0, width: 100, height: 100)
                + Shapes.rect(x: 20, y: 20, width: 60, height: 60, clockwise: false)
                + Shapes.rect(x: 40, y: 40, width: 20, height: 20)
        )
        let b = try BezierPath(
            svgPathData:
                Shapes.rect(x: 45, y: 10, width: 10, height: 80)
                + Shapes.rect(x: 200, y: 200, width: 10, height: 10)
        )
        let declined = checkAll(a, b, "holes")
        #expect(declined == 0)
    }

    /// Flattened circles, as polygon-only libraries such as Clipper2 take them.
    @Test
    func flattenedCircles() throws {
        var a = ""
        var b = ""
        for row in 0..<6 {
            for column in 0..<6 {
                a += Shapes.circle(cx: Double(column) * 10, cy: Double(row) * 10, r: 4.5)
                b += Shapes.circle(cx: Double(column) * 10 + 3, cy: Double(row) * 10 + 3, r: 4.5)
            }
        }
        let flatA = try BezierPath(svgPathData: a).flattened(tolerance: 0.25)
        let flatB = try BezierPath(svgPathData: b).flattened(tolerance: 0.25)
        let declined = checkAll(flatA, flatB, "circles")
        #expect(declined == 0)
    }

    /// The public operations take the line path for polygons and agree with
    /// the general one there too.
    @Test
    func unionOfPolygonsMatchesItsPieces() throws {
        let a = try starPolygons(count: 30, seed: 7)
        let b = try starPolygons(count: 30, seed: 8)
        let union = a.union(b)
        var rng = SplitMix64(seed: 3)
        for _ in 0..<500 {
            let p = Point(Double.random(in: -30...130, using: &rng), Double.random(in: -30...130, using: &rng))
            let expected = a.contains(p) || b.contains(p)
            #expect(union.contains(p) == expected, "\(p)")
        }
    }
}
