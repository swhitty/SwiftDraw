//
//  BoundsTests.swift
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

struct BoundsTests {

    /// Bounds must contain every point on the path and touch it on all four sides.
    /// Checked against points sampled along each segment, independent of the
    /// library's derivative-root maths.
    @Test(arguments: PathFixture.drawable)
    func boundsAreTight(_ fixture: PathFixture) throws {
        let path = fixture.path
        let bounds = path.bounds
        let samples = path.sampledPoints()
        let lowest = samples.reduce(Point(.infinity, .infinity)) { Point(min($0.x, $1.x), min($0.y, $1.y)) }
        let highest = samples.reduce(Point(-.infinity, -.infinity)) { Point(max($0.x, $1.x), max($0.y, $1.y)) }

        var svg = SVGDocument("bounds: \(fixture.name)")
        svg.note(
            "bounds (\(svgNumber(bounds.min.x.rounded4)), \(svgNumber(bounds.min.y.rounded4))) – (\(svgNumber(bounds.max.x.rounded4)), \(svgNumber(bounds.max.y.rounded4)))"
        )
        svg.path(path)
        svg.rect(bounds)
        SVGOutput.write(svg, to: "bounds/\(fixture.name)")

        let contains = 1e-9
        #expect(bounds.min.x <= lowest.x + contains)
        #expect(bounds.min.y <= lowest.y + contains)
        #expect(bounds.max.x >= highest.x - contains)
        #expect(bounds.max.y >= highest.y - contains)

        // Sampling can fall just short of a true extreme.
        let tight = 0.01
        #expect(lowest.x - bounds.min.x < tight)
        #expect(lowest.y - bounds.min.y < tight)
        #expect(bounds.max.x - highest.x < tight)
        #expect(bounds.max.y - highest.y < tight)
    }

    @Test(arguments: [
        ("M 10,10 L 100, 100 C 75,50 120,100 120,50", Point(10, 10), Point(120, 100)),
        ("M 10,10 L 80,80 C 160,50 40,200 150,135", Point(10, 10), Point(150, 151.5064)),
        ("M 10,10 L 100, 100 L 80, 102", Point(10, 10), Point(100, 102)),
        ("M 10,10 M 50, 50 L 100, 100 L 75, 100 Z L 75, 0", Point(50, 0), Point(100, 100)),
    ])
    func knownBounds(_ data: String, min: Point, max: Point) throws {
        let bounds = try BezierPath(svgPathData: data).bounds
        #expect(bounds.min.isClose(to: min))
        #expect(bounds.max.isClose(to: max))
    }

    @Test(arguments: ["", "M 100 100", "M 10 10 M 20 20"])
    func pathsThatDrawNothingHaveZeroBounds(_ data: String) throws {
        let bounds = try BezierPath(svgPathData: data).bounds
        #expect(bounds == Rect(min: .zero, max: .zero))
    }

    #if canImport(CoreGraphics) && canImport(BezierKit)
    /// Cross-check against BezierKit, which computes bounds independently.
    @Test(arguments: PathFixture.drawable)
    func matchesBezierKit(_ fixture: PathFixture) {
        let path = fixture.path
        let ours = path.bounds
        let theirs = BezierKit.Path(cgPath: path.cgPath).boundingBox
        #expect(ours.min.isClose(to: Point(theirs.min.x, theirs.min.y), tolerance: 1e-6))
        #expect(ours.max.isClose(to: Point(theirs.max.x, theirs.max.y), tolerance: 1e-6))
    }

    /// 2,000 random cubics, many with control points far outside their ends.
    @Test
    func randomCubicsMatchBezierKit() {
        var rng = SplitMix64(seed: 7)
        for _ in 0..<2_000 {
            let points = (0..<4).map { _ in
                Point(Double.random(in: -500...500, using: &rng), Double.random(in: -500...500, using: &rng))
            }
            let path = BezierPath(segments: [
                .move(to: points[0]), .curve(to: points[3], control1: points[1], control2: points[2]),
            ])
            let ours = path.bounds
            let theirs = BezierKit.CubicCurve(p0: points[0].cg, p1: points[1].cg, p2: points[2].cg, p3: points[3].cg)
                .boundingBox
            #expect(ours.min.isClose(to: Point(theirs.min.x, theirs.min.y), tolerance: 1e-6), "\(points)")
            #expect(ours.max.isClose(to: Point(theirs.max.x, theirs.max.y), tolerance: 1e-6), "\(points)")
        }
    }
    #endif
}

#if canImport(CoreGraphics) && canImport(BezierKit)
extension Point {
    var cg: CGPoint { CGPoint(x: x, y: y) }
}
#endif

extension Double {
    var rounded4: Double { (self * 10_000).rounded() / 10_000 }
}
