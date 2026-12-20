//
//  LineIntersectionTests.swift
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

import Testing
@testable import SwiftDrawBezierPath

#if canImport(CoreGraphics) && canImport(BezierKit)
import BezierKit
import CoreFoundation
import CoreGraphics
#endif

struct LineIntersectionTests {

    // https://www.particleincell.com/2013/cubic-line-intersection/
    @Test
    func cubicCrossesLineOnce() throws {
        let curve = Curve(
            from: Point(60, 400),
            control1: Point(150, 80),
            control2: Point(500, 400),
            to: Point(700, 200)
        )
        let line = (from: Point(300, 50), to: Point(400, 450))
        let points = curve.intersections(with: line).array
        render("cubic-crosses-once", curve: curve, line: line, points: points)

        try #require(points.count == 1)
        #expect(points[0].isClose(to: Point(351.6515, 256.606)))
    }

    @Test
    func cubicCrossesLineThreeTimes() throws {
        let curve = Curve(from: Point(238, 369), control1: Point(186, 9), control2: Point(505, 570), to: Point(488, 47))
        let line = (from: Point(592, 70), to: Point(74, 401))
        let points = curve.intersections(with: line).array.sortedByX()
        render("cubic-crosses-three-times", curve: curve, line: line, points: points)

        try #require(points.count == 3)
        #expect(points[0].isClose(to: Point(232.2743, 299.86329)))
        #expect(points[1].isClose(to: Point(308.8441, 250.9355)))
        #expect(points[2].isClose(to: Point(487.1773, 136.9812)))
    }

    @Test(arguments: [
        ("long-line", Point(180, 70), Point(250, 300)),
        ("short-vertical-line", Point(230, 70), Point(230, 71)),
    ])
    func intersectionsLieOnCurveAndLine(_ name: String, from: Point, to: Point) {
        let curve = Curve(
            from: Point(180, 180),
            control1: Point(260, 150),
            control2: Point(140, 300),
            to: Point(250, 235)
        )
        let line = (from: from, to: to)
        let points = curve.intersections(with: line).array
        render("curve-\(name)", curve: curve, line: line, points: points)

        let path = BezierPath(curve)
        for p in points {
            #expect(p.distance(toSegmentFrom: from, to: to) < 1e-6)
            #expect(path.approximateDistance(to: p) < 0.01)
        }
    }

    /// Runs a slightly tilted line across the middle of every fixture.
    /// Every reported point must lie on both the line and the path.
    @Test(arguments: PathFixture.drawable)
    func pathIntersectionsLieOnPathAndLine(_ fixture: PathFixture) throws {
        let path = fixture.path
        // Outside #require: its expansion can't take a ~Copyable argument.
        let probe = probeLine(across: path)
        let line = try #require(probe)
        let points = path.intersections(with: line).array.sortedByX()

        var svg = SVGDocument("line × \(fixture.name)")
        svg.note("\(points.count) intersection(s)")
        svg.path(path)
        svg.line(from: line.from, to: line.to)
        for (i, p) in points.enumerated() {
            svg.point(p, label: "\(i)")
        }
        SVGOutput.write(svg, to: "line-intersections/\(fixture.name)")

        for p in points {
            #expect(p.distance(toSegmentFrom: line.from, to: line.to) < 1e-6, "\(p) is off the line")
            #expect(path.approximateDistance(to: p) < 0.01, "\(p) is off the path")
        }
    }

    @Test
    func cubicWithVanishingCubicTerm() throws {
        // Evenly spaced collinear control points make the cubic coefficient zero.
        let path = PathFixture.named("cubic-degree-1").path
        let line = (from: Point(105, 50), to: Point(105, 150))
        let points = path.intersections(with: line).array

        var svg = SVGDocument("vanishing cubic term")
        svg.note("expected one intersection at (105, 100)")
        svg.path(path)
        svg.line(from: line.from, to: line.to)
        for p in points { svg.point(p) }
        SVGOutput.write(svg, to: "line-intersections/vanishing-cubic-term")

        try #require(points.count == 1)
        #expect(points[0].isClose(to: Point(105, 100)))
    }

    #if canImport(CoreGraphics) && canImport(BezierKit)
    /// 2,000 random cubic and line pairs, compared with BezierKit's solver.
    @Test
    func randomCubicsMatchBezierKit() {
        var rng = SplitMix64(seed: 11)
        func random() -> Point {
            Point(Double.random(in: -500...500, using: &rng), Double.random(in: -500...500, using: &rng))
        }
        for _ in 0..<2_000 {
            let (p0, p1, p2, p3) = (random(), random(), random(), random())
            let line = (from: random(), to: random())
            let ours = Curve(from: p0, control1: p1, control2: p2, to: p3).intersections(with: line).array.sortedByX()
            let theirs = BezierKit.CubicCurve(p0: p0.cg, p1: p1.cg, p2: p2.cg, p3: p3.cg)
                .intersections(with: BezierKit.LineSegment(p0: line.from.cg, p1: line.to.cg))
                .map { i in BezierKit.CubicCurve(p0: p0.cg, p1: p1.cg, p2: p2.cg, p3: p3.cg).point(at: i.t1) }
                .map { Point($0.x, $0.y) }
                .sortedByX()
            #expect(ours.count == theirs.count, "\([p0, p1, p2, p3]) × \(line)")
            for (a, b) in zip(ours, theirs) {
                #expect(a.isClose(to: b, tolerance: 1e-6), "\(a) vs \(b)")
            }
        }
    }
    #endif

    // MARK: Helpers

    private func render(_ name: String, curve: Curve, line: (from: Point, to: Point), points: [Point]) {
        var svg = SVGDocument(name)
        svg.note("\(points.count) intersection(s)")
        svg.path(BezierPath(curve), style: .outline)
        svg.line(from: line.from, to: line.to)
        for (i, p) in points.enumerated() {
            svg.point(p, label: "\(i): (\(svgNumber(p.x.rounded4)), \(svgNumber(p.y.rounded4)))")
        }
        SVGOutput.write(svg, to: "line-intersections/\(name)")
    }

    private func probeLine(across path: borrowing BezierPath) -> (from: Point, to: Point)? {
        guard let box = path.controlBox else { return nil }
        let midY = (box.min.y + box.max.y) / 2
        return (Point(box.min.x - 20, midY - 15), Point(box.max.x + 20, midY + 15))
    }
}

extension BezierPath {
    init(_ curve: Curve) {
        self.init(segments: [
            .move(to: curve.from),
            .curve(to: curve.to, control1: curve.control1, control2: curve.control2),
        ])
    }
}

extension [Point] {
    func sortedByX() -> [Point] {
        sorted { ($0.x, $0.y) < ($1.x, $1.y) }
    }
}
