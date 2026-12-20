//
//  ArcTests.swift
//  swift-bezier-path
//
//  Created by Simon Whitty on 20/12/26.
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

@testable import SwiftDrawBezierPath
import Testing
#if canImport(CoreGraphics)
import CoreGraphics
#endif

struct ArcTests {

    typealias Arc = BezierPath.Arc

    static let radii: [Double] = [0.001, 1, 7.5, 100, 12345.678, 1e6]
    static let centers: [Point] = [
        Point(x: 0, y: 0), Point(x: 3.25, y: -7.5), Point(x: 100.3, y: 50.7), Point(x: -1e4, y: 2e3),
    ]
    static let quarter = Double.pi / 2

    /// The largest distance of the cubics from the ellipse, over its larger
    /// radius, measured in the ellipse's frame.
    private func ellipseError(_ curves: [Curve], _ arc: Arc) -> Double {
        let axis = Arc.direction(arc.rotation)
        let rx = abs(arc.radii.x), ry = abs(arc.radii.y)
        var worst = 0.0
        for curve in curves {
            for i in 0...64 {
                let p = curve.point(at: Double(i) / 64) - arc.center
                let x = (axis.x * p.x + axis.y * p.y) / rx
                let y = (axis.x * p.y - axis.y * p.x) / ry
                worst = max(worst, abs((x * x + y * y).squareRoot() - 1))
            }
        }
        return worst
    }

    private func kinds(_ path: borrowing BezierPath) -> String {
        var text = ""
        for segment in path.segments.array {
            switch segment {
            case .move: text += "M"
            case .line: text += "L"
            case .quadCurve: text += "Q"
            case .curve: text += "C"
            case .close: text += "Z"
            }
        }
        return text
    }

    private func curves(_ path: borrowing BezierPath) -> [Curve] {
        var curves: [Curve] = []
        path.forEachCurve { _, curve in curves.append(curve) }
        return curves
    }

    // MARK: Cubic counts

    @Test
    func eachQuarterTurnIsOneCubicWithExactEnds() {
        for r in Self.radii {
            for c in Self.centers {
                for k in -4...4 {
                    for sign in [1.0, -1.0] {
                        let arc = Arc(
                            center: c,
                            radius: r,
                            startAngle: Double(k) * Self.quarter,
                            sweep: sign * Self.quarter
                        )
                        let curves = arc.curves
                        #expect(curves.count == 1)
                        #expect(ellipseError(curves, arc) <= 2.73e-4)
                        // Both ends exactly on the axes through the centre.
                        for p in [curves[0].from, curves[0].to] {
                            let onX = p.y == c.y && (p.x == c.x + r || p.x == c.x - r)
                            let onY = p.x == c.x && (p.y == c.y + r || p.y == c.y - r)
                            #expect(onX || onY, "\(p) r \(r) c \(c) k \(k)")
                        }
                    }
                }
            }
        }
    }

    @Test(arguments: [
        (1.0, 0.0, 1), (1.0, 1e-12, 1), (1.0, 1e-9, 1), (1.0, 1e-6, 1), (1.0, 1e-3, 1), (1.0, 0.009, 1), (1.0, -0.2, 1),
        (1.0, 1.0 / 90, 2), (1.0, 0.011, 2), (1.0, 0.5, 2),
        (2.0, 1e-9, 2), (2.0, -1e-9, 2), (2.0, 0.009, 2), (3.0, 0.005, 3), (4.0, 1e-12, 4), (4.0, -1e-6, 4),
        (8.0, 0.009, 8), (8.0, 0.02, 9), (0.0, 1e-9, 1), (0.0, 0.5, 1),
    ])
    func sweepsRoundToWholeQuarters(quarters: Double, over: Double, count: Int) {
        for sign in [1.0, -1.0] {
            for r in Self.radii {
                let arc = Arc(
                    center: Point(x: 1, y: 2),
                    radius: r,
                    startAngle: 0.3,
                    sweep: sign * (quarters + over) * Self.quarter
                )
                #expect(arc.cubicCount == count, "\(quarters) + \(over) quarters")
                #expect(arc.curves.count == count)
            }
        }
    }

    @Test
    func countDependsOnlyOnTheSweep() {
        for sweep in [0.3, 1.0, 1.6, 2.5, 3.2, 4.7, 6.28, 9.0] {
            let expected = Arc(center: .zero, radius: 1, startAngle: 0, sweep: sweep).cubicCount
            for r in Self.radii {
                for start in [-7.0, -1.0, 0, 0.25, 1.5707963, 3.0, 100.0] {
                    for rotation in [0.0, 0.4, -2.0] {
                        let arc = Arc(
                            center: Point(x: 5, y: -3),
                            radii: Point(x: r, y: r * 0.4),
                            rotation: rotation,
                            startAngle: start,
                            sweep: sweep
                        )
                        #expect(arc.cubicCount == expected)
                    }
                }
            }
        }
    }

    @Test
    func zeroAndNonFiniteSweepsDrawNoCubics() {
        #expect(Arc(center: .zero, radius: 1, startAngle: 0, sweep: 0).cubicCount == 0)
        #expect(Arc(center: .zero, radius: 1, startAngle: 0, sweep: .nan).cubicCount == 0)
        #expect(Arc(center: .zero, radius: 1, startAngle: 0, sweep: .infinity).cubicCount == 0)
        #expect(Arc(center: .zero, radius: 1, startAngle: 0, sweep: 4 * Double.pi).cubicCount == 8)
    }

    // MARK: Accuracy

    @Test
    func arcsStayWithinTheQuarterError() {
        var random = SplitMix64(seed: 41)
        for _ in 0..<500 {
            let arc = Arc(
                center: Point(x: random.unit * 200 - 100, y: random.unit * 200 - 100),
                radii: Point(x: 0.1 + random.unit * 50, y: 0.1 + random.unit * 50),
                rotation: random.unit * 7 - 3.5,
                startAngle: random.unit * 13 - 6.5,
                sweep: random.unit * 15 - 7.5
            )
            let curves = arc.curves
            #expect(curves.count == arc.cubicCount)
            #expect(ellipseError(curves, arc) <= 3e-4)
            if let last = curves.last {
                #expect(last.to.distance(to: arc.end) <= 1e-12 * 200)
                #expect(curves[0].from.distance(to: arc.start) <= 1e-12 * 200)
            }
        }
    }

    // MARK: Coinciding arcs

    @Test
    func arcsRoundOneCentreCoincideExactly() {
        for c in Self.centers {
            for r in Self.radii {
                var circle = BezierPath()
                circle.circle(center: c, radius: r)
                let whole = curves(circle)
                #expect(whole.count == 4)
                for first in 0..<4 {
                    for length in 1...4 {
                        let up = Arc(
                            center: c,
                            radius: r,
                            startAngle: Double(first) * Self.quarter,
                            sweep: Double(length) * Self.quarter
                        ).curves
                        let down = Arc(
                            center: c,
                            radius: r,
                            startAngle: Double(first + length) * Self.quarter,
                            sweep: -Double(length) * Self.quarter
                        ).curves
                        for i in 0..<length {
                            #expect(up[i] == whole[(first + i) % 4])
                            #expect(down[length - 1 - i].reversed() == whole[(first + i) % 4])
                        }
                    }
                }
            }
        }
    }

    /// The same curve, given the other way round, as cubics matched in
    /// reverse: equal within `tolerance` of `scale`.
    private func sameCurveReversed(_ a: [Curve], _ b: [Curve], scale: Double, tolerance: Double = 1e-12) -> Bool {
        guard a.count == b.count else { return false }
        for (x, y) in zip(a, b.reversed().map { $0.reversed() }) {
            for (p, q) in [(x.from, y.from), (x.control1, y.control1), (x.control2, y.control2), (x.to, y.to)] {
                guard p.distance(to: q) <= tolerance * scale else { return false }
            }
        }
        return true
    }

    @Test
    func reversedArcIsTheSameCurve() {
        var random = SplitMix64(seed: 23)
        for _ in 0..<500 {
            let c = Point(x: random.unit * 200 - 100, y: random.unit * 200 - 100)
            let radii = Point(x: 0.1 + random.unit * 50, y: 0.1 + random.unit * 50)
            let rotation = random.unit * 7 - 3.5
            let start = random.unit * 13 - 6.5
            let sweep = random.unit * 15 - 7.5
            let forward = Arc(center: c, radii: radii, rotation: rotation, startAngle: start, sweep: sweep)
            let backward = Arc(center: c, radii: radii, rotation: rotation, startAngle: start + sweep, sweep: -sweep)
            #expect(forward.cubicCount == backward.cubicCount)
            #expect(sameCurveReversed(forward.curves, backward.curves, scale: 200))
        }
        // Whole quarters from an axis reverse exactly.
        for r in Self.radii {
            for k in 1...8 {
                let forward = Arc(
                    center: Point(x: 3.25, y: -7.5),
                    radius: r,
                    startAngle: -Self.quarter,
                    sweep: Double(k) * Self.quarter
                ).curves
                let backward = Arc(
                    center: Point(x: 3.25, y: -7.5),
                    radius: r,
                    startAngle: Double(k - 1) * Self.quarter,
                    sweep: -Double(k) * Self.quarter
                ).curves
                #expect(forward == backward.reversed().map { $0.reversed() })
            }
        }
    }

    @Test
    func reversedSvgArcIsTheSameCurve() {
        var random = SplitMix64(seed: 31)
        for _ in 0..<500 {
            let a = Point(x: random.unit * 100, y: random.unit * 100)
            let b = Point(x: random.unit * 100, y: random.unit * 100)
            let radii = Point(x: random.unit * 80, y: random.unit * 80)
            let rotation = random.unit * 6
            let large = random.unit < 0.5
            let sweep = random.unit < 0.5
            let forward = curves(svg(from: a, to: b, radii: radii, rotation: rotation, largeArc: large, sweep: sweep))
            let backward = curves(svg(from: b, to: a, radii: radii, rotation: rotation, largeArc: large, sweep: !sweep))
            // Both end exactly on their given points.
            #expect(forward.last?.to == b && backward.last?.to == a)
            #expect(sameCurveReversed(forward, backward, scale: 200, tolerance: 1e-11))
        }
        // A rounded corner and its reverse are the same exact quarter.
        var corner = BezierPath()
        corner.move(to: Point(x: 10, y: 0))
        corner.arc(to: Point(x: 0, y: 10), radii: Point(x: 10, y: 10), largeArc: false, sweep: true)
        var back = BezierPath()
        back.move(to: Point(x: 0, y: 10))
        back.arc(to: Point(x: 10, y: 0), radii: Point(x: 10, y: 10), largeArc: false, sweep: false)
        #expect(curves(corner) == curves(back).map { $0.reversed() })
    }

    @Test
    func roundCapsCoincideWithArcs() {
        // A round-capped stroke's end caps are the same cubics as the arcs
        // round each end.
        let r = 3.5
        var line = BezierPath()
        line.move(to: Point(x: 10, y: 20))
        line.line(to: Point(x: 40, y: 20))
        let outline = line.stroked(width: 2 * r, lineCap: .round)
        let pieces = curves(outline).filter { $0.order == .cubic }
        let arcs =
            Arc(center: Point(x: 40, y: 20), radius: r, startAngle: -Self.quarter, sweep: Double.pi).curves
            + Arc(center: Point(x: 10, y: 20), radius: r, startAngle: Self.quarter, sweep: Double.pi).curves
        for arc in arcs {
            #expect(pieces.contains { $0 == arc || $0.reversed() == arc }, "\(arc)")
        }
    }

    // MARK: Centre form on a path

    @Test
    func centreArcsJoinTheCurrentPoint() {
        var path = BezierPath()
        path.arc(center: .zero, radius: 2, startAngle: 0, sweep: Self.quarter)
        #expect(kinds(path) == "MC")
        path.arc(center: .zero, radius: 2, startAngle: Self.quarter, sweep: Self.quarter)
        #expect(kinds(path) == "MCLC")
        path.close()
        path.arc(center: Point(x: 9, y: 9), radius: 1, startAngle: 0, sweep: -3 * Self.quarter)
        #expect(kinds(path) == "MCLCZMCCC")
        path.arc(center: .zero, radius: 1, startAngle: 0, sweep: 0)
        #expect(kinds(path) == "MCLCZMCCCL")
        path.arc(center: .zero, radius: .nan, startAngle: 0, sweep: 1)
        #expect(kinds(path) == "MCLCZMCCCL")
    }

    // MARK: SVG endpoint form

    private func svg(
        from: Point = .zero,
        to: Point,
        radii: Point,
        rotation: Double = 0,
        largeArc: Bool = false,
        sweep: Bool = true
    ) -> BezierPath {
        var path = BezierPath()
        path.move(to: from)
        path.arc(to: to, radii: radii, rotation: rotation, largeArc: largeArc, sweep: sweep)
        return path
    }

    @Test
    func svgZeroRadiusDrawsALine() {
        #expect(
            svg(to: Point(x: 10, y: 0), radii: Point(x: 0, y: 5)).segments.array == [
                .move(to: .zero), .line(to: Point(x: 10, y: 0)),
            ]
        )
        #expect(
            svg(to: Point(x: 10, y: 0), radii: Point(x: 5, y: 0)).segments.array == [
                .move(to: .zero), .line(to: Point(x: 10, y: 0)),
            ]
        )
    }

    @Test
    func svgCoincidentEndsDrawNothing() {
        #expect(svg(from: Point(x: 3, y: 4), to: Point(x: 3, y: 4), radii: Point(x: 5, y: 5)).count == 1)
        #expect(
            Arc(from: Point(x: 3, y: 4), to: Point(x: 3, y: 4), radii: Point(x: 5, y: 5), largeArc: true, sweep: true)
                == nil
        )
    }

    @Test
    func svgNegativeRadiiActAsPositive() {
        let positive = svg(to: Point(x: 7, y: 3), radii: Point(x: 6, y: 4), rotation: 0.3, largeArc: true)
        let negative = svg(to: Point(x: 7, y: 3), radii: Point(x: -6, y: -4), rotation: 0.3, largeArc: true)
        #expect(positive.segments.array == negative.segments.array)
    }

    @Test
    func svgSmallRadiiScaleUp() {
        let arc = Arc(from: .zero, to: Point(x: 10, y: 0), radii: Point(x: 1, y: 1), largeArc: false, sweep: true)!
        #expect(arc.radii.x.isApproximatelyEqual(to: 5, tolerance: 1e-12))
        #expect(arc.center.distance(to: Point(x: 5, y: 0)) <= 1e-12)
        #expect(abs(abs(arc.sweep) - Double.pi) <= 1e-12)
        let path = svg(to: Point(x: 10, y: 0), radii: Point(x: 1, y: 1))
        #expect(kinds(path) == "MCC")
        // An elliptical arc too small keeps its proportions.
        let ellipse = Arc(from: .zero, to: Point(x: 0, y: 8), radii: Point(x: 1, y: 2), largeArc: false, sweep: true)!
        #expect(ellipse.radii.y.isApproximatelyEqual(to: 4, tolerance: 1e-12))
        #expect(ellipse.radii.x.isApproximatelyEqual(to: 2, tolerance: 1e-12))
    }

    @Test
    func svgFlagsPickTheArc() {
        let to = Point(x: 10, y: 0)
        let radii = Point(x: 8, y: 8)
        for large in [false, true] {
            for sweep in [false, true] {
                let arc = Arc(from: .zero, to: to, radii: radii, largeArc: large, sweep: sweep)!
                #expect((arc.sweep > 0) == sweep)
                #expect((abs(arc.sweep) > Double.pi) == large)
                #expect(arc.start.distance(to: .zero) <= 1e-12 * 10)
                #expect(arc.end.distance(to: to) <= 1e-12 * 10)
                let path = svg(to: to, radii: radii, largeArc: large, sweep: sweep)
                guard case let .curve(to: end, control1: _, control2: _) = path.segments.array.last else {
                    Issue.record("no curve")
                    continue
                }
                #expect(end == to)
            }
        }
    }

    @Test
    func svgRotationTurnsTheEllipse() {
        let from = Point(x: 1, y: 2)
        let to = Point(x: 9, y: 7)
        for degrees in [0.0, 30.0, 90.0, -45.0, 360.0, 390.0] {
            let rotation = degrees * Double.pi / 180
            let arc = Arc(
                from: from,
                to: to,
                radii: Point(x: 6, y: 3),
                rotation: rotation,
                largeArc: true,
                sweep: false
            )!
            #expect(arc.start.distance(to: from) <= 1e-12 * 10)
            #expect(arc.end.distance(to: to) <= 1e-12 * 10)
            #expect(ellipseError(arc.curves, arc) <= 2.73e-4)
        }
        // A full turn of rotation draws the same arc.
        let a = Arc(from: from, to: to, radii: Point(x: 6, y: 3), rotation: 0.5, largeArc: true, sweep: false)!
        let b = Arc(
            from: from,
            to: to,
            radii: Point(x: 6, y: 3),
            rotation: 0.5 + 2 * Double.pi,
            largeArc: true,
            sweep: false
        )!
        #expect(a.center.distance(to: b.center) <= 1e-12)
    }

    @Test
    func svgNonFiniteValues() {
        let to = Point(x: 10, y: 0)
        #expect(kinds(svg(to: to, radii: Point(x: .nan, y: 5))) == "ML")
        #expect(kinds(svg(to: to, radii: Point(x: .infinity, y: 5))) == "ML")
        #expect(kinds(svg(to: to, radii: Point(x: 5, y: 5), rotation: .nan)) == "ML")
        #expect(kinds(svg(to: Point(x: .nan, y: 0), radii: Point(x: 5, y: 5))) == "M")
        #expect(kinds(svg(to: Point(x: 0, y: .infinity), radii: Point(x: 5, y: 5))) == "M")
    }

    @Test
    func svgArcsEndExactlyOnTheirEndPoint() {
        var random = SplitMix64(seed: 9)
        for _ in 0..<500 {
            let from = Point(x: random.unit * 100, y: random.unit * 100)
            let to = Point(x: random.unit * 100, y: random.unit * 100)
            let radii = Point(x: random.unit * 80, y: random.unit * 80)
            let path = svg(
                from: from,
                to: to,
                radii: radii,
                rotation: random.unit * 6,
                largeArc: random.unit < 0.5,
                sweep: random.unit < 0.5
            )
            guard case let .curve(to: end, control1: _, control2: _) = path.segments.array.last else {
                Issue.record("no curve")
                continue
            }
            #expect(end == to)
            let arc = Arc(from: from, to: to, radii: radii, rotation: 0, largeArc: false, sweep: true)!
            #expect(arc.start.distance(to: from) <= 1e-9)
            #expect(arc.end.distance(to: to) <= 1e-9)
        }
    }

    @Test
    func svgRoundedCornersAreSingleExactQuarters() {
        // As icons draw them: an `a r r 0 0 1 r r` after a line.
        for r in Self.radii {
            for c in Self.centers {
                var path = BezierPath()
                path.move(to: c)
                path.arc(to: Point(x: c.x + r, y: c.y + r), radii: Point(x: r, y: r), largeArc: false, sweep: true)
                let pieces = curves(path)
                #expect(pieces.count == 1)
                let corner = Arc(
                    center: Point(x: c.x, y: c.y + r),
                    radius: r,
                    startAngle: -Self.quarter,
                    sweep: Self.quarter
                ).curves[0]
                #expect(pieces[0].to == corner.to)
                #expect(pieces[0].control1.distance(to: corner.control1) <= 1e-15 * max(1, abs(c.x), abs(c.y), r) * 16)
            }
        }
    }

    @Test
    func svgAfterCloseStartsAtTheSubpathStart() {
        var path = BezierPath()
        path.move(to: Point(x: 1, y: 1))
        path.line(to: Point(x: 5, y: 1))
        path.close()
        path.arc(to: Point(x: 1, y: 5), radii: Point(x: 4, y: 4), largeArc: false, sweep: true)
        #expect(kinds(path) == "MLZMC")
        #expect(path.segments.array[3] == .move(to: Point(x: 1, y: 1)))
    }

    // MARK: Tangent arcs

    @Test
    func tangentArcRoundsACorner() {
        var path = BezierPath()
        path.move(to: .zero)
        path.arc(tangent1End: Point(x: 10, y: 0), tangent2End: Point(x: 10, y: 10), radius: 3)
        #expect(kinds(path) == "MLC")
        let segments = path.segments.array
        #expect(segments[1] == .line(to: Point(x: 7, y: 0)))
        guard case let .curve(to: end, control1: c1, control2: c2) = segments[2] else {
            Issue.record("no curve")
            return
        }
        #expect(end == Point(x: 10, y: 3))
        #expect(c1.distance(to: Point(x: 7 + 3 * Arc.quarterHandle, y: 0)) <= 1e-14)
        #expect(c2.distance(to: Point(x: 10, y: 3 - 3 * Arc.quarterHandle)) <= 1e-14)

        // Turning the other way.
        var right = BezierPath()
        right.move(to: .zero)
        right.arc(tangent1End: Point(x: 10, y: 0), tangent2End: Point(x: 10, y: -10), radius: 3)
        #expect(
            right.segments.array.last
                == .curve(
                    to: Point(x: 10, y: -3),
                    control1: Point(x: 7 + 3 * Arc.quarterHandle, y: 0),
                    control2: Point(x: 10, y: -3 + 3 * Arc.quarterHandle)
                )
        )
    }

    @Test
    func tangentArcDegenerateCases() {
        func tangent(_ p1: Point, _ p2: Point, _ r: Double) -> BezierPath {
            var path = BezierPath()
            path.move(to: .zero)
            path.arc(tangent1End: p1, tangent2End: p2, radius: r)
            return path
        }
        #expect(tangent(Point(x: 10, y: 0), Point(x: 20, y: 0), 3).segments.array.last == .line(to: Point(x: 10, y: 0)))
        #expect(tangent(Point(x: 10, y: 0), Point(x: 5, y: 0), 3).segments.array.last == .line(to: Point(x: 10, y: 0)))
        #expect(
            tangent(Point(x: 10, y: 0), Point(x: 10, y: 10), 0).segments.array.last == .line(to: Point(x: 10, y: 0))
        )
        #expect(tangent(.zero, Point(x: 10, y: 10), 3).segments.array.last == .line(to: .zero))
        #expect(
            tangent(Point(x: 10, y: 0), Point(x: 10, y: 10), -3).segments.array
                == tangent(Point(x: 10, y: 0), Point(x: 10, y: 10), 3).segments.array
        )
        var empty = BezierPath()
        empty.arc(tangent1End: Point(x: 4, y: 4), tangent2End: Point(x: 8, y: 0), radius: 2)
        #expect(empty.segments.array == [.move(to: Point(x: 4, y: 4))])
    }

    @Test
    func tangentArcMeetsBothLegs() {
        var random = SplitMix64(seed: 5)
        for _ in 0..<300 {
            let p0 = Point(x: random.unit * 100, y: random.unit * 100)
            let p1 = Point(x: random.unit * 100, y: random.unit * 100)
            let p2 = Point(x: random.unit * 100, y: random.unit * 100)
            let r = random.unit * 10 + 0.1
            var path = BezierPath()
            path.move(to: p0)
            path.arc(tangent1End: p1, tangent2End: p2, radius: r)
            let pieces = curves(path)
            guard pieces.count >= 2 else { continue }
            let arcs = pieces.dropFirst()
            // The arc leaves along the first leg and arrives along the second.
            let first = arcs.first!, last = arcs.last!
            #expect(abs(first.tangent(at: 0).cross((p1 - p0).normalized)) <= 1e-9)
            #expect(abs(last.tangent(at: 1).cross((p2 - p1).normalized)) <= 1e-9)
            #expect(abs((last.to - p1).cross((p2 - p1).normalized)) <= 1e-9 * 100)
        }
    }

    // MARK: Shapes

    @Test
    func ellipseFillsItsRect() {
        var path = BezierPath()
        path.ellipse(in: Rect(min: Point(x: 1.1, y: -3.3), max: Point(x: 8.7, y: 2.9)))
        #expect(kinds(path) == "MCCCCZ")
        let ends = curves(path).map(\.to)
        let mid = Point(x: (1.1 + 8.7) / 2, y: (-3.3 + 2.9) / 2)
        #expect(path.segments.array[0] == .move(to: Point(x: 8.7, y: mid.y)))
        #expect(
            ends == [
                Point(x: mid.x, y: 2.9), Point(x: 1.1, y: mid.y), Point(x: mid.x, y: -3.3), Point(x: 8.7, y: mid.y),
            ]
        )
        let arc = Arc(center: mid, radii: Point(x: 3.8, y: 3.1), startAngle: 0, sweep: 2 * Double.pi)
        #expect(ellipseError(curves(path), arc) <= 2.73e-4)
    }

    @Test
    func circleIsAFullTurnOfArc() {
        var path = BezierPath()
        path.circle(center: Point(x: 2, y: 3), radius: 4)
        #expect(kinds(path) == "MCCCCZ")
        #expect(curves(path) == Arc(center: Point(x: 2, y: 3), radius: 4, startAngle: 0, sweep: 2 * Double.pi).curves)
    }

    @Test
    func roundedRectSegments() {
        let rect = Rect(min: Point(x: 0, y: 0), max: Point(x: 40, y: 20))
        var path = BezierPath()
        path.roundedRect(rect, radius: 5)
        #expect(kinds(path) == "MLCLCLCLCZ")
        let ends = path.segments.array.compactMap(\.endPoint)
        #expect(
            ends == [
                Point(x: 40, y: 10), Point(x: 40, y: 15), Point(x: 35, y: 20), Point(x: 5, y: 20), Point(x: 0, y: 15),
                Point(x: 0, y: 5), Point(x: 5, y: 0), Point(x: 35, y: 0), Point(x: 40, y: 5),
            ]
        )

        // Radii are clamped to half their side, one at a time.
        var clamped = BezierPath()
        clamped.roundedRect(rect, radii: Point(x: 25, y: 8))
        var expected = BezierPath()
        expected.roundedRect(rect, radii: Point(x: 20, y: 8))
        #expect(clamped.segments.array == expected.segments.array)

        // A zero or negative radius gives square corners.
        for radii in [Point(x: 0, y: 0), Point(x: 5, y: 0), Point(x: -3, y: 4), Point(x: .nan, y: 2)] {
            var square = BezierPath()
            square.roundedRect(rect, radii: radii)
            #expect(kinds(square) == "MLLLLZ")
        }

        // Each corner separately.
        var mixed = BezierPath()
        mixed.roundedRect(
            rect,
            cornerRadii: .init(
                minXMinY: Point(x: 2, y: 2),
                maxXMinY: .zero,
                maxXMaxY: Point(x: 6, y: 3),
                minXMaxY: .zero
            )
        )
        #expect(kinds(mixed) == "MLCLLCLZ")
    }

    #if canImport(CoreGraphics)
    @Test
    func shapesMatchCoreGraphics() {
        let rects = [
            CGRect(x: 0, y: 0, width: 40, height: 20), CGRect(x: 3.3, y: -7.1, width: 11.9, height: 29.5),
            CGRect(x: 100.3, y: 50.7, width: 0.5, height: 0.25),
        ]
        for rect in rects {
            let ours = Rect(min: Point(x: rect.minX, y: rect.minY), max: Point(x: rect.maxX, y: rect.maxY))
            var ellipse = BezierPath()
            ellipse.ellipse(in: ours)
            let theirs = unsafe BezierPath(CGPath(ellipseIn: rect, transform: nil))
            #expect(kinds(ellipse) == kinds(theirs))
            for (a, b) in zip(ellipse.segments.array, theirs.segments.array) {
                #expect(a.endPoint == b.endPoint || a.endPoint!.distance(to: b.endPoint!) <= 1e-12 * 200)
            }
            for radius in [1.0, 3.0, 100.0] {
                var rounded = BezierPath()
                rounded.roundedRect(ours, radius: radius)
                let cw = min(radius, rect.width / 2), ch = min(radius, rect.height / 2)
                let cg = unsafe BezierPath(CGPath(roundedRect: rect, cornerWidth: cw, cornerHeight: ch, transform: nil))
                #expect(kinds(rounded) == kinds(cg))
                for (a, b) in zip(rounded.segments.array, cg.segments.array) {
                    if let p = a.endPoint, let q = b.endPoint {
                        #expect(p.distance(to: q) <= 1e-12 * 200, "\(p) vs \(q)")
                    }
                }
            }
        }
    }

    @Test
    func centreArcsMatchCoreGraphics() {
        // CoreGraphics also cuts whole quarters from axis starts, so a whole
        // number of quarters agrees with it to rounding.
        for r in [1.0, 7.5, 100.0] {
            for k in 1...4 {
                let path = CGMutablePath()
                path.addRelativeArc(
                    center: CGPoint(x: 3, y: 4),
                    radius: r,
                    startAngle: 0,
                    delta: Double(k) * Self.quarter
                )
                let theirs = curves(BezierPath(path))
                let ours = Arc(center: Point(x: 3, y: 4), radius: r, startAngle: 0, sweep: Double(k) * Self.quarter)
                    .curves
                #expect(theirs.count == ours.count)
                for (a, b) in zip(ours, theirs) {
                    #expect(a.to.distance(to: b.to) <= 1e-12 * r)
                    #expect(a.control1.distance(to: b.control1) <= 1e-9 * r)
                }
            }
        }
    }
    #endif
}

private extension SplitMix64 {
    var unit: Double {
        mutating get { Double(next() >> 11) / Double(1 << 53) }
    }
}

private extension Double {
    func isApproximatelyEqual(to other: Double, tolerance: Double) -> Bool {
        abs(self - other) <= tolerance * Swift.max(1, abs(other))
    }
}
