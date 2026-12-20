//
//  IntersectionTests.swift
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

//  Curve–curve, self and path intersections, checked against independent
//  sampling, closed forms and BezierKit, with an SVG for each fixture.

@testable import SwiftDrawBezierPath
import Testing

#if canImport(CoreGraphics) && canImport(BezierKit)
import BezierKit
import CoreFoundation
import CoreGraphics
#endif

struct IntersectionTests {

    static let curves = CurveOperationsTests.randomCurves(count: 300, seed: 41)

    /// Every reported point lies on both curves at the reported parameters.
    private func expectOnBoth(
        _ a: Curve,
        _ b: Curve,
        _ hits: [CurveIntersection],
        tolerance: Double = 1e-6,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        for hit in hits {
            #expect(
                a.point(at: hit.t1).isClose(to: hit.point, tolerance: tolerance),
                "\(a) \(b) \(hit)",
                sourceLocation: sourceLocation
            )
            #expect(
                b.point(at: hit.t2).isClose(to: hit.point, tolerance: tolerance),
                "\(a) \(b) \(hit)",
                sourceLocation: sourceLocation
            )
        }
        let ts = hits.map(\.t1)
        #expect(ts == ts.sorted(), sourceLocation: sourceLocation)
    }

    // MARK: Curves

    @Test
    func lineLineMatchesClosedForm() {
        var rng = SplitMix64(seed: 7)
        func random() -> Point {
            Point(Double.random(in: 0...100, using: &rng), Double.random(in: 0...100, using: &rng))
        }
        for _ in 0..<2_000 {
            let (a, b, c, d) = (random(), random(), random(), random())
            let hits = Curve(from: a, to: b).intersections(with: Curve(from: c, to: d))
            // Independent: solve a + t(b - a) = c + u(d - c) by Cramer's rule.
            let det = (b.x - a.x) * (c.y - d.y) - (b.y - a.y) * (c.x - d.x)
            let t = ((c.x - a.x) * (c.y - d.y) - (c.y - a.y) * (c.x - d.x)) / det
            let u = ((b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)) / det
            let crosses = t > 1e-9 && t < 1 - 1e-9 && u > 1e-9 && u < 1 - 1e-9
            let clear = t < -1e-9 || t > 1 + 1e-9 || u < -1e-9 || u > 1 + 1e-9
            if crosses {
                #expect(hits.count == 1)
                #expect(abs((hits.first?.t1 ?? -1) - t) < 1e-9)
                #expect(abs((hits.first?.t2 ?? -1) - u) < 1e-9)
            } else if clear {
                #expect(hits.isEmpty)
            }
        }
    }

    @Test
    func collinearLinesReportTheSharedStretch() {
        let a = Curve(from: Point(0, 0), to: Point(100, 50))
        let b = Curve(from: Point(80, 40), to: Point(20, 10))
        let hits = a.intersections(with: b)
        #expect(hits.count == 2)
        #expect(hits.map(\.t1).map { ($0 * 1e9).rounded() / 1e9 } == [0.2, 0.8])
        #expect(hits.map(\.t2).map { ($0 * 1e9).rounded() / 1e9 } == [1, 0])
        // Collinear but apart.
        #expect(a.intersections(with: Curve(from: Point(120, 60), to: Point(140, 70))).isEmpty)
    }

    /// Line–curve: as many crossings as the curve's signed distance from the
    /// line changes sign, sampled densely.
    @Test
    func lineCurveMatchesSignChanges() {
        var rng = SplitMix64(seed: 11)
        var checked = 0
        for curve in Self.curves where curve.order != .line {
            let a = Point(Double.random(in: -300...300, using: &rng), Double.random(in: -300...300, using: &rng))
            let b = Point(Double.random(in: -300...300, using: &rng), Double.random(in: -300...300, using: &rng))
            // Make the segment long enough to cover the curve, so every
            // crossing of the line counts.
            let mid = (a + b) * 0.5
            let direction = (b - a).normalized
            let line = Curve(from: mid - direction * 2_000, to: mid + direction * 2_000)
            let hits = curve.intersections(with: line)
            expectOnBoth(curve, line, hits)

            var changes = 0
            var nearTangent = false
            var previous = direction.cross(curve.from - mid)
            for i in 1...20_000 {
                let value = direction.cross(curve.point(at: Double(i) / 20_000) - mid)
                if (value > 0) != (previous > 0) { changes += 1 }
                if abs(value) < 1e-3 { nearTangent = true }
                previous = value
            }
            if !nearTangent {
                #expect(hits.count == changes, "\(curve) \(line)")
                checked += 1
            }
        }
        #expect(checked > 150)
    }

    /// Curve–curve against BezierKit: every crossing it finds, we find, and
    /// every one we report lies on both curves.
    @Test
    func curveCurveMatchesBezierKit() {
        var total = 0
        for i in stride(from: 0, to: Self.curves.count - 1, by: 2) {
            let (a, b) = (Self.curves[i], Self.curves[i + 1])
            let ours = a.intersections(with: b)
            expectOnBoth(a, b, ours)
            total += ours.count

            #if canImport(CoreGraphics) && canImport(BezierKit)
            let theirs = a.bezierKit.intersections(with: b.bezierKit, accuracy: 1e-6)
            for hit in theirs {
                let p = a.point(at: Double(hit.t1))
                #expect(ours.contains { $0.point.isClose(to: p, tolerance: 1e-3) }, "missed \(p): \(a) \(b)")
            }
            #endif
            // Distinct crossings of two cubics: at most nine.
            #expect(ours.count <= 9)
        }
        #expect(total > 50)
    }

    @Test
    func overlappingCurvesReportTheSharedStretch() {
        for curve in Self.curves.prefix(60) where !curve.isPoint {
            let piece = curve.split(from: 0.2, to: 0.7)
            let hits = curve.intersections(with: piece)
            #expect(hits.count == 2, "\(curve)")
            if hits.count == 2 {
                #expect(abs(hits[0].t1 - 0.2) < 1e-6 && abs(hits[1].t1 - 0.7) < 1e-6, "\(curve) \(hits)")
                #expect(abs(hits[0].t2) < 1e-6 && abs(hits[1].t2 - 1) < 1e-6, "\(curve) \(hits)")
            }
            let same = curve.intersections(with: curve)
            #expect(same.count == 2 && same.first?.t1 == 0 && same.last?.t1 == 1, "\(curve)")
        }
    }

    @Test
    func sharedEndPointsAreExact() {
        let a = Curve(from: Point(0, 0), control1: Point(30, 60), control2: Point(70, 60), to: Point(100, 0))
        let b = Curve(from: Point(100, 0), control1: Point(130, -60), control2: Point(170, -60), to: Point(200, 0))
        let hits = a.intersections(with: b)
        #expect(hits.count == 1)
        #expect(hits.first?.t1 == 1 && hits.first?.t2 == 0)
    }

    @Test
    func crossingCirclesMatchGeometry() throws {
        let pair = try #require(PathPair.all.first { $0.name == "overlapping-circles" })
        let a = pair.pathA
        let b = pair.pathB
        let hits = a.intersections(with: b)
        // Circles at (80, 100) and (120, 100), radius 50, meet at x = 100,
        // y = 100 ± √2100. The cubic circle strays from the true one by up
        // to 0.027% of the radius.
        #expect(hits.count == 2)
        let ys = hits.map(\.point.y).sorted()
        let offset = (2_100.0).squareRoot()
        #expect(abs(ys.first! - (100 - offset)) < 0.02 && abs(ys.last! - (100 + offset)) < 0.02, "\(hits)")
        for hit in hits {
            #expect(abs(hit.point.x - 100) < 0.02)
            #expect(a.point(at: hit.location1).isClose(to: hit.point, tolerance: 1e-9))
            #expect(b.point(at: hit.location2).isClose(to: hit.point, tolerance: 1e-9))
        }
    }

    // MARK: Self-intersection of one curve

    @Test
    func cubicLoopMatchesSampling() throws {
        let fixture = try #require(PathFixture.all.first { $0.name == "cubic-loop" })
        let path = fixture.path
        let found = path.curve(at: 1)
        let curve = try #require(found)
        let loop = try #require(curve.selfIntersection)
        #expect(curve.point(at: loop.t1).isClose(to: curve.point(at: loop.t2), tolerance: 1e-9))
        #expect(loop.t1 < loop.t2)

        // Closest pair of samples at least 0.05 apart in t.
        let n = 2_000
        let points = (0...n).map { curve.point(at: Double($0) / Double(n)) }
        var best = (Double.infinity, 0, 0)
        for i in 0...n {
            for j in stride(from: i + 100, through: n, by: 1) {
                let d = points[i].distance(to: points[j])
                if d < best.0 { best = (d, i, j) }
            }
        }
        #expect(abs(Double(best.1) / Double(n) - loop.t1) < 2e-3)
        #expect(abs(Double(best.2) / Double(n) - loop.t2) < 2e-3)
    }

    #if canImport(CoreGraphics) && canImport(BezierKit)
    @Test
    func selfIntersectionMatchesBezierKit() {
        var loops = 0
        for curve in Self.curves where curve.order == .cubic {
            let ours = curve.selfIntersection
            let theirs = curve.bezierKit.selfIntersection
            if let ours {
                loops += 1
                #expect(curve.point(at: ours.t1).isClose(to: curve.point(at: ours.t2), tolerance: 1e-7))
                let ts = theirs.map { [Double($0.t1), Double($0.t2)].sorted() } ?? []
                #expect(
                    ts.count == 2 && abs(ts[0] - ours.t1) < 1e-6 && abs(ts[1] - ours.t2) < 1e-6,
                    "\(curve) \(ours) \(String(describing: theirs))"
                )
            } else {
                #expect(theirs == nil, "\(curve) \(String(describing: theirs))")
            }
        }
        #expect(loops > 5)
    }
    #endif

    // MARK: Paths

    static let expectedPairPoints: [String: Int] = [
        "overlapping-squares": 2,
        "shared-edge-squares": 2,
        "overlapping-circles": 2,
        "tangent-circles": 1,
        "identical-squares": 4,
        "contained-squares": 0,
        "disjoint-squares": 0,
        "circle-over-square-corner": 2,
        "opposite-winding-overlap": 2,
    ]

    @Test(arguments: PathPair.all)
    func pathPairs(_ pair: PathPair) {
        let a = pair.pathA
        let b = pair.pathB
        let hits = a.intersections(with: b)
        for hit in hits {
            #expect(a.point(at: hit.location1).isClose(to: hit.point, tolerance: 1e-7), "\(hit)")
            #expect(b.point(at: hit.location2).isClose(to: hit.point, tolerance: 1e-7), "\(hit)")
        }
        let points = distinct(hits.map(\.point))
        #expect(points.count == Self.expectedPairPoints[pair.name], "\(points)")

        // Swapping the operands finds the same points.
        let swapped = b.intersections(with: a)
        #expect(distinct(swapped.map(\.point)).count == points.count)

        var svg = SVGDocument("intersections · \(pair.name)")
        svg.note(pair.notes)
        svg.note("\(points.count) points from \(hits.count) intersections.")
        svg.path(a, style: .subject, anatomy: false)
        svg.path(b, style: .other, anatomy: false)
        for p in points { svg.point(p) }
        SVGOutput.write(svg, to: "intersections/\(pair.name)")
    }

    static let expectedSelfPoints: [String: Int] = [
        "square": 0, "circle": 0, "rounded-rect": 0, "heart": 0, "donut": 0,
        "pentagram": 5, "bowtie": 1, "cubic-loop": 1, "zigzag": 0, "s-curve": 0,
    ]

    @Test(arguments: PathFixture.drawable)
    func selfIntersections(_ fixture: PathFixture) {
        let path = fixture.path
        let hits = path.selfIntersections()
        for hit in hits {
            #expect(hit.location1 < hit.location2)
            #expect(path.point(at: hit.location1).isClose(to: hit.point, tolerance: 1e-7), "\(hit)")
            #expect(path.point(at: hit.location2).isClose(to: hit.point, tolerance: 1e-7), "\(hit)")
        }
        let points = distinct(hits.map(\.point))
        if let expected = Self.expectedSelfPoints[fixture.name] {
            #expect(points.count == expected, "\(points)")
        }

        var svg = SVGDocument("self-intersections · \(fixture.name)")
        svg.note("\(points.count) points where the path crosses or touches itself.")
        svg.path(path, style: .subject, anatomy: false)
        for p in points { svg.point(p) }
        SVGOutput.write(svg, to: "self-intersections/\(fixture.name)")
    }

    /// The sweep finds what testing every pair of curves finds.
    @Test
    func sweepMatchesBruteForce() {
        for seed in [1, 2, 3] as [UInt64] {
            let a = randomWalk(segments: 40, seed: seed)
            let b = randomWalk(segments: 40, seed: seed + 100)
            let swept = distinct(a.intersections(with: b).map(\.point))
            let curvesA = a.curves.array
            let curvesB = b.curves.array
            var all: [Point] = []
            for ca in curvesA {
                for cb in curvesB { all += ca.intersections(with: cb).map(\.point) }
            }
            let brute = distinct(all)
            #expect(swept.count == brute.count)
            #expect(swept.count > 10)
            for p in brute {
                #expect(swept.contains { $0.isClose(to: p, tolerance: 1e-9) })
            }

            let selfSwept = distinct(a.selfIntersections().map(\.point))
            var selfAll: [Point] = []
            for i in curvesA.indices {
                if let loop = curvesA[i].selfIntersection { selfAll.append(loop.point) }
                for j in curvesA.indices where j > i {
                    for hit in curvesA[i].intersections(with: curvesA[j]) {
                        // Skip the joint between consecutive segments.
                        if j == i + 1 && hit.t1 == 1 && hit.t2 == 0 { continue }
                        selfAll.append(hit.point)
                    }
                }
            }
            #expect(selfSwept.count == distinct(selfAll).count)
        }
    }

    #if canImport(CoreGraphics) && canImport(BezierKit)
    /// Path intersections against BezierKit on random walks.
    @Test
    func pathIntersectionsMatchBezierKit() {
        for seed in [5, 6] as [UInt64] {
            let a = randomWalk(segments: 40, seed: seed)
            let b = randomWalk(segments: 40, seed: seed + 50)
            let ours = distinct(a.intersections(with: b).map(\.point))
            // BezierKit's default accuracy (0.5) leaves its points up to about
            // 1e-3 out; ask it for more.
            let theirs = BezierKit.Path(cgPath: a.cgPath).intersections(
                with: BezierKit.Path(cgPath: b.cgPath),
                accuracy: 1e-6
            )
            let theirPoints = theirs.map { BezierKit.Path(cgPath: a.cgPath).point(at: $0.indexedPathLocation1) }
            for p in theirPoints {
                #expect(ours.contains { $0.isClose(to: Point(p.x, p.y), tolerance: 1e-5) }, "missed \(p)")
            }
            #expect(abs(ours.count - distinct(theirPoints.map { Point($0.x, $0.y) }).count) <= 1)

            let selfOurs = distinct(a.selfIntersections().map(\.point))
            let selfTheirs = BezierKit.Path(cgPath: a.cgPath).selfIntersections(accuracy: 1e-6)
            #expect(abs(selfOurs.count - selfTheirs.count) <= 1, "\(selfOurs.count) vs \(selfTheirs.count)")
        }
    }
    #endif

    // MARK: Helpers

    /// Points with near-duplicates removed.
    private func distinct(_ points: [Point], tolerance: Double = 1e-6) -> [Point] {
        var result: [Point] = []
        for p in points where !result.contains(where: { $0.isClose(to: p, tolerance: tolerance) }) {
            result.append(p)
        }
        return result
    }

    /// A random walk of cubics and lines, which crosses itself often.
    private func randomWalk(segments: Int, seed: UInt64) -> BezierPath {
        var rng = SplitMix64(seed: seed)
        func random() -> Point {
            Point(Double.random(in: 0...400, using: &rng), Double.random(in: 0...400, using: &rng))
        }
        var path = BezierPath()
        path.move(to: random())
        for i in 0..<segments {
            if i % 4 == 0 {
                path.line(to: random())
            } else {
                path.curve(to: random(), control1: random(), control2: random())
            }
        }
        return path
    }
}

#if canImport(CoreGraphics) && canImport(BezierKit)
extension Curve {
    var bezierKit: any BezierKit.BezierCurve {
        switch order {
        case .line: BezierKit.LineSegment(p0: from.cg, p1: to.cg)
        case .quadratic: BezierKit.QuadraticCurve(p0: from.cg, p1: quadraticControl.cg, p2: to.cg)
        case .cubic: BezierKit.CubicCurve(p0: from.cg, p1: control1.cg, p2: control2.cg, p3: to.cg)
        }
    }
}
#endif

/// Curves running on from one another that the intersection pass can skip
/// because they meet only at their joint.
struct JointTests {

    private func chained(_ first: Curve, _ next: Curve) -> Curve {
        switch next.order {
        case .line: Curve(from: first.to, to: next.to)
        case .quadratic: Curve(from: first.to, control: next.quadraticControl, to: next.to)
        case .cubic: Curve(from: first.to, control1: next.control1, control2: next.control2, to: next.to)
        }
    }

    @Test func smoothJoint() {
        let first = Curve(from: Point(0, 0), control1: Point(10, 20), control2: Point(30, 20), to: Point(40, 0))
        let second = Curve(from: Point(40, 0), control1: Point(50, -20), control2: Point(70, -20), to: Point(80, 0))
        #expect(CurveTable.onlyMeetAtJoint(first, second))
        #expect(CurveTable.onlyMeetAtJoint(Curve(from: Point(-40, 0), to: Point(0, 0)), first))
    }

    @Test func cusp() {
        // The second leaves the joint the way the first came in.
        let first = Curve(from: Point(0, 0), control1: Point(10, 20), control2: Point(30, 20), to: Point(40, 0))
        let second = Curve(from: Point(40, 0), control1: Point(30, 20), control2: Point(10, 30), to: Point(0, 10))
        #expect(!CurveTable.onlyMeetAtJoint(first, second))
    }

    @Test func curveCrossingTheLineBefore() {
        let first = Curve(from: Point(0, 0), to: Point(40, 0))
        let second = Curve(from: Point(40, 0), control1: Point(60, 30), control2: Point(-20, 30), to: Point(20, -20))
        #expect(!CurveTable.onlyMeetAtJoint(first, second))
        #expect(first.intersections(with: second).contains { $0.t1 < 0.99 })
    }

    @Test func separatedCurvesMeetOnlyAtTheJoint() {
        let curves = CurveOperationsTests.randomCurves(count: 2000, seed: 7)
        var separated = 0
        for k in stride(from: 0, to: curves.count - 1, by: 2) {
            let first = curves[k]
            let second = chained(first, curves[k + 1])
            guard CurveTable.onlyMeetAtJoint(first, second) else { continue }
            separated += 1
            for hit in first.intersections(with: second) {
                #expect(hit.point.isClose(to: first.to, tolerance: 1e-6), "\(first) \(second) \(hit)")
            }
        }
        #expect(separated > 100)
    }
}

struct CurveAreaTests {

    /// ½∮(x dy − y dx) along each curve, in closed form, against Simpson's rule.
    @Test func signedAreaContribution() {
        for curve in CurveOperationsTests.randomCurves(count: 300, seed: 11) {
            let steps = 2000
            var sum = 0.0
            for i in 0...steps {
                let t = Double(i) / Double(steps)
                let weight: Double = i == 0 || i == steps ? 1 : i % 2 == 1 ? 4 : 2
                sum += weight * curve.point(at: t).cross(curve.derivative(at: t))
            }
            let expected = sum / Double(3 * steps) / 2
            let scale = max(abs(expected), 1)
            #expect(abs(curve.signedAreaContribution - expected) <= scale * 1e-9, "\(curve)")
        }
    }
}
