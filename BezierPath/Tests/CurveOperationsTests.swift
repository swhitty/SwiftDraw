//
//  CurveOperationsTests.swift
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

//  Evaluation, splitting, length, projection, flattening and the path
//  utilities built on them.

import Testing
@testable import SwiftDrawBezierPath

#if canImport(CoreGraphics) && canImport(BezierKit)
import BezierKit
import CoreFoundation
import CoreGraphics
#endif

struct CurveOperationsTests {

    // MARK: Random curves

    /// Random curves of every order, reproducible from the seed.
    static func randomCurves(count: Int, seed: UInt64) -> [Curve] {
        var rng = SplitMix64(seed: seed)
        func random() -> Point {
            Point(Double.random(in: -300...300, using: &rng), Double.random(in: -300...300, using: &rng))
        }
        return (0..<count).map { i in
            switch i % 3 {
            case 0: Curve(from: random(), to: random())
            case 1: Curve(from: random(), control: random(), to: random())
            default: Curve(from: random(), control1: random(), control2: random(), to: random())
            }
        }
    }

    static let curves = randomCurves(count: 300, seed: 3)

    // MARK: Evaluation

    /// Points and derivatives agree with the textbook formulas of each order,
    /// written independently in the test geometry.
    @Test
    func evaluationMatchesFormulas() {
        var rng = SplitMix64(seed: 5)
        for _ in 0..<500 {
            let p = (0..<4).map { _ in
                Point(Double.random(in: -100...100, using: &rng), Double.random(in: -100...100, using: &rng))
            }
            let t = Double.random(in: 0...1, using: &rng)

            let line = WalkedSegment.line(from: p[0], to: p[1])
            let quad = WalkedSegment.quad(from: p[0], control: p[1], to: p[2])
            let cubic = WalkedSegment.cubic(from: p[0], control1: p[1], control2: p[2], to: p[3])

            for (curve, reference) in [
                (Curve(from: p[0], to: p[1]), line),
                (Curve(from: p[0], control: p[1], to: p[2]), quad),
                (Curve(from: p[0], control1: p[1], control2: p[2], to: p[3]), cubic),
            ] {
                #expect(curve.point(at: t).isClose(to: reference.point(at: t), tolerance: 1e-9))
                #expect(curve.derivative(at: t).isClose(to: reference.tangent(at: t), tolerance: 1e-9))
            }
        }
    }

    @Test
    func quadraticControlSurvivesElevation() {
        var rng = SplitMix64(seed: 9)
        for _ in 0..<500 {
            let p = (0..<3).map { _ in
                Point(Double.random(in: -1e4...1e4, using: &rng), Double.random(in: -1e4...1e4, using: &rng))
            }
            let curve = Curve(from: p[0], control: p[1], to: p[2])
            #expect(curve.quadraticControl.isClose(to: p[1], tolerance: 1e-9))
            #expect(curve.segment == .quadCurve(to: p[2], control: curve.quadraticControl))
        }
    }

    /// Where a control point sits on its end, B′ vanishes there; the tangent
    /// must still point the way the curve leaves.
    @Test
    func tangentAtCoincidentControlPoint() {
        let curve = Curve(from: Point(0, 0), control1: Point(0, 0), control2: Point(100, 0), to: Point(100, 100))
        #expect(curve.tangent(at: 0).isClose(to: Point(1, 0), tolerance: 1e-9))
        let end = Curve(from: Point(0, 0), control1: Point(0, 100), control2: Point(100, 100), to: Point(100, 100))
        #expect(end.tangent(at: 1).isClose(to: Point(1, 0), tolerance: 1e-9))
    }

    @Test
    func normalIsTangentTurnedQuarter() {
        for curve in Self.curves.prefix(50) {
            let t = 0.37
            let tangent = curve.tangent(at: t)
            let normal = curve.normal(at: t)
            #expect(abs(tangent.dot(normal)) < 1e-12)
            #expect(abs(tangent.cross(normal) - 1) < 1e-12)
        }
    }

    @Test
    func curvatureOfCircularArc() {
        // A quarter circle of radius 100 from cubics: curvature ≈ 1/100.
        let k = 0.5522847498 * 100
        let arc = Curve(from: Point(100, 0), control1: Point(100, k), control2: Point(k, 100), to: Point(0, 100))
        // The kappa approximation's curvature dips 0.6% at its midpoint.
        #expect(abs(arc.curvature(at: 0.5) - 0.01) < 0.01 * 0.01)
        #expect(Curve(from: Point(0, 0), to: Point(5, 5)).curvature(at: 0.5) == 0)
    }

    // MARK: Splitting

    @Test
    func splitHalvesTraceTheCurve() {
        for (i, curve) in Self.curves.enumerated() {
            let t = 0.05 + 0.9 * Double(i % 17) / 16
            let (left, right) = curve.split(at: t)
            #expect(left.order == curve.order && right.order == curve.order)
            #expect(left.to == right.from)
            #expect(left.from == curve.from && right.to == curve.to)
            for s in stride(from: 0.0, through: 1.0, by: 0.125) {
                #expect(left.point(at: s).isClose(to: curve.point(at: s * t), tolerance: 1e-9))
                #expect(right.point(at: s).isClose(to: curve.point(at: t + s * (1 - t)), tolerance: 1e-9))
            }
        }
    }

    @Test
    func splitRangeTracesTheCurve() {
        for (i, curve) in Self.curves.enumerated() {
            let t0 = Double(i % 7) / 10
            let t1 = 1 - Double(i % 5) / 10
            for (a, b) in [(t0, t1), (t1, t0)] {
                let piece = curve.split(from: a, to: b)
                #expect(piece.order == curve.order)
                for s in stride(from: 0.0, through: 1.0, by: 0.125) {
                    #expect(piece.point(at: s).isClose(to: curve.point(at: a + s * (b - a)), tolerance: 1e-9))
                }
            }
        }
        let curve = Self.curves[2]
        #expect(curve.split(from: 0, to: 1) == curve)
    }

    @Test
    func splitGallery() {
        let fixtures = ["s-curve", "arch", "quad-wave", "cubic-loop"]
        for name in fixtures {
            let path = PathFixture.named(name).path
            var svg = SVGDocument("split · \(name)")
            svg.note("Each curve split at t = 0.3 and t = 0.7; the middle piece is highlighted.")
            svg.path(path, style: .outline, anatomy: false)
            path.forEachCurve { _, curve in
                let middle = curve.split(from: 0.3, to: 0.7)
                svg.path(BezierPath(segments: [.move(to: middle.from), middle.segment]), style: .result)
                svg.point(middle.from, label: "0.3")
                svg.point(middle.to, label: "0.7")
            }
            SVGOutput.write(svg, to: "curves/split-\(name)")
        }
    }

    // MARK: Transforms

    @Test
    func reversedRunsBackwards() {
        for curve in Self.curves.prefix(60) {
            let reversed = curve.reversed()
            for s in stride(from: 0.0, through: 1.0, by: 0.25) {
                #expect(reversed.point(at: s).isClose(to: curve.point(at: 1 - s), tolerance: 1e-9))
            }
        }
    }

    @Test
    func transformCommutesWithEvaluation() {
        let transform = AffineTransform.rotation(cos: 0.6, sin: 0.8)
            .concatenating(.scale(x: 2, y: 0.5))
            .concatenating(.translation(x: 30, y: -12))
        for curve in Self.curves.prefix(60) {
            let moved = curve.applying(transform)
            #expect(moved.order == curve.order)
            for s in stride(from: 0.0, through: 1.0, by: 0.25) {
                #expect(moved.point(at: s).isClose(to: curve.point(at: s).applying(transform), tolerance: 1e-9))
            }
        }
        let inverse = try! #require(transform.inverted())
        let p = Point(12, 34)
        #expect(p.applying(transform).applying(inverse).isClose(to: p, tolerance: 1e-12))
    }

    // MARK: Length

    @Test
    func lengthMatchesFinePolyline() {
        for curve in Self.curves.prefix(90) {
            let steps = 20_000
            var polyline = 0.0
            var previous = curve.from
            for i in 1...steps {
                let next = curve.point(at: Double(i) / Double(steps))
                polyline += previous.distance(to: next)
                previous = next
            }
            let length = curve.length()
            // The polyline is always a little short; 20k steps is within 1e-6.
            #expect(length >= polyline - 1e-9)
            #expect(abs(length - polyline) <= max(1e-6 * length, 1e-9), "\(curve)")
        }
    }

    @Test
    func circleLength() {
        let length = PathFixture.named("circle").path.length()
        let radius = 70.0
        // Four kappa cubics run 0.027% outside the circle at most.
        #expect(abs(length - 2 * .pi * radius) < 2 * .pi * radius * 0.0003)
    }

    @Test
    func parameterAtLength() {
        for curve in Self.curves.prefix(60) where curve.length() > 1 {
            let total = curve.length()
            for fraction in [0.1, 0.5, 0.9] {
                let t = curve.parameter(atLength: total * fraction)
                #expect(abs(curve.split(from: 0, to: t).length() - total * fraction) < 1e-6 * total)
            }
        }
    }

    /// Lookups along random cubics, as dashing makes them, against a fine
    /// reference; one table measuring curve after curve answers as fresh
    /// ones do.
    @Test
    func arcTableLookupsStayWithinTolerance() {
        var rng = SplitMix64(seed: 77)
        func r() -> Double { Double.random(in: -40...40, using: &rng) }
        var reused = ArcTable()
        var worst = 0.0
        for _ in 0..<400 {
            let to = Point(50 + r(), 50 + r())
            let curve = Curve(
                from: Point(50, 50),
                control1: Point(50 + r(), 50 + r()),
                control2: Point(to.x + r(), to.y + r()),
                to: to
            )
            let speed = SpeedPolynomial(curve)
            let polygon =
                curve.from.distance(to: curve.control1) + curve.control1.distance(to: curve.control2)
                + curve.control2.distance(to: curve.to)
            // The reference: 2,000 Gauss panels.
            let panels = 2_000
            var prefix = [0.0]
            for j in 0..<panels {
                prefix.append(prefix[j] + speed.gaussLength(Double(j) / Double(panels), Double(j + 1) / Double(panels)))
            }
            var fresh = ArcTable(curve)
            reused.measure(curve)
            #expect(reused.total == fresh.total)
            worst = max(worst, abs(fresh.total - prefix[panels]) / polygon)
            for k in 1..<40 {
                let target = fresh.total * Double(k) / 40
                let t = fresh.parameter(atLength: target)
                #expect(reused.parameter(atLength: target) == t)
                let j = min(panels - 1, Int(t * Double(panels)))
                let length = prefix[j] + speed.gaussLength(Double(j) / Double(panels), t)
                worst = max(worst, abs(length - target) / polygon)
            }
        }
        #expect(worst <= 3e-8)
    }

    /// The cheap test that rules out stops never rules out one that solving
    /// finds, on random cubics and on ones that pass close to a cusp.
    @Test
    func stopTestNeverMissesAStop() {
        var rng = SplitMix64(seed: 41)
        func r() -> Double { Double.random(in: -40...40, using: &rng) }
        var ruledOut = 0
        for k in 0..<20_000 {
            let curve: Curve
            if k.isMultiple(of: 2) {
                curve = Curve(
                    from: Point(r(), r()),
                    control1: Point(r(), r()),
                    control2: Point(r(), r()),
                    to: Point(r(), r())
                )
            } else {
                // Crossed handles of nearly equal length: a cusp, or nearly.
                let a = Point(r(), r())
                let b = Point(r(), r())
                let shift = Point(r(), r()) * 0.01
                curve = Curve(from: a, control1: b + shift, control2: a, to: b)
            }
            let speed = SpeedPolynomial(curve)
            if !speed.mayStop {
                ruledOut += 1
                #expect(speed.stops.count == 0, "\(curve)")
            }
        }
        // It does rule out many.
        #expect(ruledOut > 2_000)
    }

    /// A curve that almost stops needs more stretches than the table keeps,
    /// so its lookups each advance from the last: the errors must not add
    /// up along the curve.
    @Test
    func arcTableLookupsStayWithinToleranceNearAStop() {
        let curve = BezierCurve(
            from: Point(85.70078641443486, 4.90802316813933),
            control1: Point(70.85991669305577, 53.32788259257012),
            control2: Point(68.39506129688665, 31.810343159716624),
            to: Point(90.90343420378021, 21.897176033377473)
        )
        let speed = SpeedPolynomial(curve)
        let polygon =
            curve.from.distance(to: curve.control1) + curve.control1.distance(to: curve.control2)
            + curve.control2.distance(to: curve.to)
        // The reference: 4,000 Gauss panels.
        let panels = 4_000
        func reference(_ t: Double) -> Double {
            let k = min(panels - 1, Int(t * Double(panels)))
            var length = speed.gaussLength(Double(k) / Double(panels), t)
            for j in 0..<k { length += speed.gaussLength(Double(j) / Double(panels), Double(j + 1) / Double(panels)) }
            return length
        }
        var table = ArcTable(curve)
        let total = table.total
        var worst = 0.0
        for k in stride(from: 1, to: 200, by: 1) {
            let target = total * Double(k) / 200
            let t = table.parameter(atLength: target)
            if k % 10 == 0 { worst = max(worst, abs(reference(t) - target) / polygon) }
        }
        #expect(worst <= 2e-8)
    }

    // MARK: Projection

    @Test
    func projectionFindsTheNearestPoint() {
        var rng = SplitMix64(seed: 21)
        for curve in Self.curves.prefix(150) {
            let query = Point(Double.random(in: -350...350, using: &rng), Double.random(in: -350...350, using: &rng))
            let projection = curve.project(query)
            #expect(curve.point(at: projection.t).isClose(to: projection.point, tolerance: 1e-9))

            var bruteForce = Double.infinity
            for i in 0...10_000 {
                bruteForce = min(bruteForce, curve.point(at: Double(i) / 10_000).distance(to: query))
            }
            // Never worse than dense sampling, and sampling is never far off.
            #expect(projection.distance <= bruteForce + 1e-9, "\(curve) \(query)")
            #expect(projection.distance >= bruteForce - 0.1)

            // With a limit, it gives up only when the curve stays beyond it.
            for factor in [0.5, 0.9, 0.999, 1.001, 1.5] {
                let limit = bruteForce * factor
                let within = curve.project(query, within: limit * limit)
                if bruteForce <= limit - 1e-6 {
                    #expect(within != nil, "\(curve) \(query) within \(limit)")
                    #expect(abs((within?.distance ?? 0) - projection.distance) <= 1e-9)
                }
                if bruteForce - 0.1 > limit { #expect(within == nil) }
            }
        }
    }

    @Test(arguments: PathFixture.drawable)
    func pathProjection(_ fixture: PathFixture) throws {
        let path = fixture.path
        let controlBox = path.controlBox
        let box = try #require(controlBox)
        var svg = SVGDocument("project · \(fixture.name)")
        svg.note("Grid points joined to their nearest point on the path.")
        svg.path(path, style: .subject, anatomy: false)
        for i in 0...6 {
            for j in 0...6 {
                let query = Point(
                    box.min.x - 20 + (box.max.x - box.min.x + 40) * Double(i) / 6,
                    box.min.y - 20 + (box.max.y - box.min.y + 40) * Double(j) / 6
                )
                let found = path.project(query)
                let projection = try #require(found)
                #expect(path.point(at: projection.location).isClose(to: projection.point, tolerance: 1e-9))
                // Sampling joins points with chords, which cut inside curves by
                // up to their sag, so the sampled distance can be slightly less.
                #expect(projection.distance <= path.approximateDistance(to: query, perSegment: 4000) + 1e-4)
                svg.line(from: query, to: projection.point)
                svg.point(projection.point, style: .marker)
            }
        }
        SVGOutput.write(svg, to: "project/\(fixture.name)")
    }

    // MARK: Flattening

    @Test(arguments: PathFixture.drawable)
    func flatteningStaysWithinTolerance(_ fixture: PathFixture) {
        let path = fixture.path
        let tolerance = 0.5
        let flat = path.flattened(tolerance: tolerance)

        var onlyLines = true
        for segment in flat.segmentArray {
            if case .curve = segment { onlyLines = false }
            if case .quadCurve = segment { onlyLines = false }
        }
        #expect(onlyLines)

        // Every point of the original lies within tolerance of the polyline.
        for point in path.sampledPoints(perSegment: 200) {
            #expect(flat.approximateDistance(to: point, perSegment: 1) <= tolerance + 1e-9)
        }

        var svg = SVGDocument("flatten · \(fixture.name)")
        svg.note("Tolerance \(svgNumber(tolerance)): \(flat.count) segments from \(path.count).")
        svg.path(path, style: .outline, anatomy: false)
        svg.path(flat, style: .result, anatomy: false)
        for p in flat.walked.compactMap(\.endpoints).map(\.to) {
            svg.point(p, style: .marker)
        }
        SVGOutput.write(svg, to: "flatten/\(fixture.name)")
    }

    // MARK: Path utilities

    @Test(arguments: PathFixture.all)
    func curveAtIndexMatchesWalk(_ fixture: PathFixture) {
        let path = fixture.path
        var walked: [(Int, Curve)] = []
        path.forEachCurve { index, curve in walked.append((index, curve)) }
        for (index, curve) in walked {
            #expect(path.curve(at: index) == curve)
        }
    }

    @Test(arguments: PathFixture.drawable)
    func reversedPath(_ fixture: PathFixture) {
        let path = fixture.path
        let reversed = path.reversed()

        // Same edges, each traversed the other way.
        let edges = path.curves.array.filter { !$0.isPoint }
        let reversedEdges = reversed.curves.array.filter { !$0.isPoint }
        #expect(edges.count == reversedEdges.count)
        for edge in edges {
            #expect(reversedEdges.contains { $0.from == edge.to && $0.to == edge.from }, "\(edge)")
        }
        #expect(abs(reversed.length() - path.length()) < 1e-9 * max(1, path.length()))
        // Twice reversed is the original, up to rounding in quadratic controls.
        let twice = reversed.reversed().curves.array.filter { !$0.isPoint }
        #expect(twice.count == edges.count)
        for (a, b) in zip(twice, edges) {
            #expect(a.order == b.order)
            #expect(
                a.control1.isClose(to: b.control1, tolerance: 1e-9)
                    && a.control2.isClose(to: b.control2, tolerance: 1e-9)
            )
            #expect(a.from == b.from && a.to == b.to)
        }

        var svg = SVGDocument("reversed · \(fixture.name)")
        svg.note("Arrows show the reversed direction; filled dots mark each subpath's new start.")
        svg.path(reversed, style: .subject)
        SVGOutput.write(svg, to: "reversed/\(fixture.name)")
    }

    @Test(arguments: PathFixture.drawable)
    func subpathsReassembleThePath(_ fixture: PathFixture) {
        let path = fixture.path
        let parts = path.subpaths
        var edges: [Curve] = []
        for i in parts.indices {
            let part = parts[i].curves.array
            edges += part
        }
        let same = edges == path.curves.array
        #expect(same)
    }

    @Test(arguments: PathFixture.drawable)
    func tangentsAndNormals(_ fixture: PathFixture) {
        let path = fixture.path
        var svg = SVGDocument("tangents · \(fixture.name)")
        svg.note("Red ticks: tangents. Blue ticks: normals, (-y, x) of the tangent.")
        svg.path(path, style: .outline, anatomy: false)
        path.forEachCurve { index, curve in
            for t in stride(from: 0.0, through: 1.0, by: 0.25) {
                let p = curve.point(at: t)
                svg.line(from: p, to: p + curve.tangent(at: t) * 12, style: .result)
                svg.line(from: p, to: p + curve.normal(at: t) * 12, style: .other)
                #expect(abs(curve.tangent(at: t).length - 1) < 1e-9 || curve.isPoint)
            }
        }
        SVGOutput.write(svg, to: "tangents/\(fixture.name)")
    }

    // MARK: Cross-checks

    #if canImport(CoreGraphics) && canImport(BezierKit)
    private func bezierKitCurve(_ curve: Curve) -> any BezierKit.BezierCurve {
        switch curve.order {
        case .line: BezierKit.LineSegment(p0: curve.from.cg, p1: curve.to.cg)
        case .quadratic: BezierKit.QuadraticCurve(p0: curve.from.cg, p1: curve.quadraticControl.cg, p2: curve.to.cg)
        case .cubic:
            BezierKit.CubicCurve(p0: curve.from.cg, p1: curve.control1.cg, p2: curve.control2.cg, p3: curve.to.cg)
        }
    }

    @Test
    func lengthAndProjectionMatchBezierKit() {
        var rng = SplitMix64(seed: 33)
        for curve in Self.curves {
            let theirs = bezierKitCurve(curve)
            // BezierKit uses fixed-order quadrature, off by up to 0.2 on sharp
            // curves: ours must be at least as close to a dense polyline.
            var polyline = 0.0
            var previous = curve.from
            for i in 1...20_000 {
                let next = curve.point(at: Double(i) / 20_000)
                polyline += previous.distance(to: next)
                previous = next
            }
            let ourError = abs(curve.length() - polyline)
            let theirError = abs(Double(theirs.length()) - polyline)
            #expect(ourError <= theirError + 1e-6, "\(curve)")

            let query = Point(Double.random(in: -350...350, using: &rng), Double.random(in: -350...350, using: &rng))
            let ours = curve.project(query).distance
            let projection = theirs.project(query.cg)
            let theirDistance = Point(projection.point.x, projection.point.y).distance(to: query)
            // BezierKit's projection is approximate; ours must be at least as close.
            #expect(ours <= theirDistance + 1e-6, "\(curve) \(query)")
        }
    }
    #endif
}
