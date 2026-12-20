//
//  StrokeTests.swift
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

//  Offsets and stroke outlines. With round caps and joins a stroke covers
//  exactly the points within half its width of the path, which checks the
//  outline exactly; other caps and joins are checked against CoreGraphics.

@testable import SwiftDrawBezierPath
import Testing

#if canImport(CoreGraphics)
import CoreGraphics
#endif

struct StrokeTests {

    /// Random points around a path's box, grown by `margin`.
    private func points(around path: borrowing BezierPath, margin: Double, count: Int, seed: UInt64) -> [Point] {
        guard let box = path.controlBox else { return [] }
        var rng = SplitMix64(seed: seed)
        return (0..<count).map { _ in
            Point(
                Double.random(in: (box.min.x - margin)...(box.max.x + margin), using: &rng),
                Double.random(in: (box.min.y - margin)...(box.max.y + margin), using: &rng)
            )
        }
    }

    private func distance(_ point: Point, to path: borrowing BezierPath) -> Double {
        path.project(point)?.distance ?? .infinity
    }

    // MARK: Offsets

    static let curves: [BezierCurve] = [
        BezierCurve(from: Point(0, 0), control1: Point(30, 60), control2: Point(70, 60), to: Point(100, 0)),
        BezierCurve(from: Point(0, 0), control1: Point(60, 80), control2: Point(40, -80), to: Point(100, 0)),
        BezierCurve(from: Point(0, 0), control1: Point(100, 0), control2: Point(100, 100), to: Point(0, 100)),
        BezierCurve(from: Point(0, 0), control: Point(50, 100), to: Point(100, 0)),
        BezierCurve(from: Point(0, 0), control1: Point(0, 0), control2: Point(50, 50), to: Point(100, 0)),
    ]

    @Test(arguments: [3.0, -3.0, 12.0])
    func offsetsStayWithinAccuracy(_ d: Double) {
        let accuracy = 0.01
        for curve in Self.curves {
            let offsets = curve.offset(by: d, accuracy: accuracy)
            #expect(!offsets.isEmpty)
            // Joined end to end, from the offset start to the offset end.
            #expect(offsets.first!.from.distance(to: curve.from + curve.normal(at: 0) * d) < 1e-9)
            #expect(offsets.last!.to.distance(to: curve.to + curve.normal(at: 1) * d) < 1e-9)
            for k in 1..<offsets.count {
                #expect(offsets[k - 1].to.distance(to: offsets[k].from) < 1e-9)
            }
            // Where the bend is gentler than the offset, every point lies |d|
            // from the curve; inside tighter bends the offset loops back and
            // only gets nearer.
            var path = BezierPath()
            path.move(to: curve.from)
            path.append(curve.segment)
            for offset in offsets {
                for i in 0...16 {
                    let p = offset.point(at: Double(i) / 16)
                    let gap = distance(p, to: path)
                    #expect(gap <= abs(d) + 2 * accuracy, "\(curve) \(p)")
                }
            }
        }
    }

    /// Curves that all but stop and turn back, bending far tighter than the
    /// offset: a piece smaller than the accuracy still turns through nearly
    /// a half turn, and its offset swings round it on an arc.
    @Test(arguments: [0.25, 0.01])
    func nearCuspOffsetsStayWithinAccuracy(_ accuracy: Double) {
        let curves = [
            BezierCurve(
                from: Point(342.9159856016082, 779.3469901695147),
                control1: Point(372.7057515105597, 786.2418547296136),
                control2: Point(299.07356137149435, 818.1948545866275),
                to: Point(323.74121307795315, 808.2333009727381)
            ),
            BezierCurve(
                from: Point(192.0106006597571, 350.90796263527346),
                control1: Point(195.1523830564079, 327.9491066254969),
                control2: Point(184.0625968971966, 375.7435088931608),
                to: Point(222.27547659412406, 337.46574333535347)
            ),
        ]
        for curve in curves {
            var path = BezierPath()
            path.move(to: curve.from)
            path.append(curve.segment)
            for d in [3.0, -3.0] {
                let offsets = curve.offset(by: d, accuracy: accuracy)
                for k in 1..<offsets.count {
                    #expect(offsets[k - 1].to.distance(to: offsets[k].from) < 1e-9)
                }
                for offset in offsets {
                    for i in 0...32 {
                        let gap = distance(offset.point(at: Double(i) / 32), to: path)
                        #expect(gap <= abs(d) + 1.1 * accuracy, "\(d) \(offset)")
                    }
                }
            }
        }
    }

    @Test(arguments: PathFixture.drawable)
    func strokeOutlineFillsTheStroke(_ fixture: PathFixture) {
        let path = fixture.path
        let outline = path.strokeOutline(width: 8, lineCap: .round, lineJoin: .round, accuracy: 0.005)
        let stroke = path.stroked(width: 8, lineCap: .round, lineJoin: .round, accuracy: 0.005)
        for p in points(around: path, margin: 15, count: 300, seed: 5) {
            let gap = distance(p, to: path)
            guard abs(gap - 4) > 0.02 else { continue }
            #expect((outline.windingNumber(at: p) != 0) == (stroke.windingNumber(at: p) == 1), "\(p)")
        }
    }

    @Test
    func gentleOffsetsAreExactDistance() {
        // The first curve bends with radius well over 12 everywhere.
        let curve = Self.curves[0]
        var path = BezierPath()
        path.move(to: curve.from)
        path.append(curve.segment)
        for d in [3.0, -3.0, 12.0, -12.0] {
            for offset in curve.offset(by: d, accuracy: 0.001) {
                for i in 0...16 {
                    let gap = distance(offset.point(at: Double(i) / 16), to: path)
                    #expect(abs(gap - abs(d)) <= 0.002)
                }
            }
        }
    }

    // MARK: Strokes

    @Test(arguments: PathFixture.drawable)
    func roundStrokesCoverTheNearbyPoints(_ fixture: PathFixture) {
        let path = fixture.path
        let half = 6.0
        let stroke = path.stroked(width: 2 * half, lineCap: .round, lineJoin: .round, accuracy: 0.005)
        var checked = 0
        for p in points(around: path, margin: 20, count: 400, seed: 3) {
            let gap = distance(p, to: path)
            guard abs(gap - half) > 0.02 else { continue }
            #expect(stroke.windingNumber(at: p) == (gap < half ? 1 : 0), "\(p) \(gap)")
            checked += 1
        }
        if fixture.path.controlBox != nil { #expect(checked > 300) }
    }

    /// Tangles of lines, quadratics and cubics, stroked round: overlaps,
    /// sharp turns and cusps everywhere.
    @Test(arguments: Array(1...12) as [UInt64])
    func roundStrokesOfRandomWalks(_ seed: UInt64) {
        var rng = SplitMix64(seed: seed)
        func random() -> Point {
            Point(Double.random(in: 0...200, using: &rng), Double.random(in: 0...200, using: &rng))
        }
        var path = BezierPath()
        path.move(to: random())
        for i in 0..<24 {
            switch i % 3 {
            case 0: path.line(to: random())
            case 1: path.quadCurve(to: random(), control: random())
            default: path.curve(to: random(), control1: random(), control2: random())
            }
            if i == 12 { path.close() }
        }
        let half = 5.0
        let stroke = path.stroked(width: 2 * half, lineCap: .round, lineJoin: .round, accuracy: 0.005)
        var wrong: [Point] = []
        for p in points(around: path, margin: 15, count: 600, seed: seed) {
            let gap = distance(p, to: path)
            guard abs(gap - half) > 0.02 else { continue }
            if stroke.windingNumber(at: p) != (gap < half ? 1 : 0) { wrong.append(p) }
        }
        #expect(wrong.isEmpty, "\(wrong.prefix(5))")
    }

    static let styles: [(BezierPath.LineCap, BezierPath.LineJoin)] = [
        (.butt, .miter), (.square, .bevel), (.butt, .bevel), (.square, .miter), (.round, .miter),
    ]

    #if canImport(CoreGraphics)
    @Test(arguments: PathFixture.drawable)
    func strokesMatchCoreGraphics(_ fixture: PathFixture) {
        let path = fixture.path
        let cgPath = path.cgPath
        for (cap, join) in Self.styles {
            // CoreGraphics draws a zero-length subpath's square cap as a
            // diamond; ours is square to the axes.
            if cap == .square && fixture.kinds.contains(.degenerate) { continue }
            let stroke = path.stroked(width: 12, lineCap: cap, lineJoin: join, miterLimit: 4, accuracy: 0.005)
            let reference = cgPath.copy(
                strokingWithWidth: 12,
                lineCap: CGLineCap(cap),
                lineJoin: CGLineJoin(join),
                miterLimit: 4
            )
            let referenceOutline = closedOutline(BezierPath(reference))
            let outline = closedOutline(stroke)
            for p in points(around: path, margin: 20, count: 300, seed: 9) {
                // Away from both outlines, where CoreGraphics' flattening and
                // ours may fairly differ.
                guard distance(p, to: referenceOutline) > 0.05, distance(p, to: outline) > 0.05 else { continue }
                #expect(stroke.contains(p) == reference.contains(p.cgPoint, using: .winding), "\(p) \(cap) \(join)")
            }
        }
    }
    #endif

    @Test
    func miterLimitBevelsSharpCorners() {
        var path = BezierPath()
        path.move(to: Point(0, 0))
        path.line(to: Point(100, 10))
        path.line(to: Point(0, 30))
        // The corner at (100, 10) is about 17° across: its miter reaches
        // 1 / sin(8.5°) ≈ 6.8 widths, past a limit of 4 but within 10.
        let beveled = path.stroked(width: 4, lineJoin: .miter, miterLimit: 4)
        let mitered = path.stroked(width: 4, lineJoin: .miter, miterLimit: 10)
        let tip = Point(108, 9.6)
        let bevelTip = beveled.contains(tip)
        let miterTip = mitered.contains(tip)
        #expect(!bevelTip)
        #expect(miterTip)
    }

    // MARK: Offsetting fills

    @Test(arguments: PathFixture.drawable)
    func growingAndShrinkingMatchDistance(_ fixture: PathFixture) {
        let path = fixture.path
        let d = 5.0
        let grown = path.offset(by: d, accuracy: 0.005)
        let shrunk = path.offset(by: -d, accuracy: 0.005)
        // The fill's own boundary, without edges inside it or crossings.
        let outline = closedOutline(path.normalized())
        for p in points(around: path, margin: 20, count: 300, seed: 21) {
            let gap = distance(p, to: outline)
            guard abs(gap - d) > 0.02 else { continue }
            let inside = path.contains(p)
            // Grown: inside, or within d of the outline. Shrunk: inside and
            // further than d from it.
            #expect(grown.windingNumber(at: p) == ((inside || gap < d) ? 1 : 0), "\(p)")
            #expect(shrunk.windingNumber(at: p) == ((inside && gap > d) ? 1 : 0), "\(p)")
        }
    }

    /// A grid of circles, apart, whose grown offsets overlap their
    /// neighbours' and whose shrunk ones stay apart: every point's winding
    /// matches its distance from the nearest centre (circles are cubics
    /// within 0.03% of their radius).
    @Test(arguments: [3.0, -1.5])
    func offsetsOfACircleGrid(_ d: Double) throws {
        let r = 4.5
        var data = ""
        for row in 0..<6 {
            for column in 0..<6 {
                data += Shapes.circle(cx: Double(column) * 10, cy: Double(row) * 10, r: r) + " "
            }
        }
        let path = try BezierPath(svgPathData: data)
        let offset = path.offset(by: d, accuracy: 0.001)
        #expect(offset.subpaths.count == (d > 0 ? 1 : 36))
        var rng = SplitMix64(seed: 4)
        for _ in 0..<2000 {
            let p = Point(Double.random(in: -12...62, using: &rng), Double.random(in: -12...62, using: &rng))
            var nearest = Double.infinity
            for row in 0..<6 {
                for column in 0..<6 {
                    nearest = min(nearest, p.distance(to: Point(Double(column) * 10, Double(row) * 10)))
                }
            }
            guard abs(nearest - (r + d)) > 0.01 else { continue }
            #expect(offset.windingNumber(at: p) == (nearest < r + d ? 1 : 0), "\(p)")
        }
    }

    // MARK: Gallery

    @Test(arguments: PathFixture.drawable)
    func gallery(_ fixture: PathFixture) {
        let path = fixture.path
        var svg = SVGDocument("stroke · \(fixture.name)")
        svg.note("Width 12, miter joins (limit 4), butt caps: the outline (green) around the path (blue).")
        svg.path(path.stroked(width: 12, miterLimit: 4), style: .result)
        svg.path(path, style: .outline, anatomy: false)
        SVGOutput.write(svg, to: "stroke/\(fixture.name)-miter")

        var round = SVGDocument("stroke · \(fixture.name) · round")
        round.note("Width 12, round joins and caps.")
        round.path(path.stroked(width: 12, lineCap: .round, lineJoin: .round), style: .result)
        round.path(path, style: .outline, anatomy: false)
        SVGOutput.write(round, to: "stroke/\(fixture.name)-round")

        var offset = SVGDocument("offset · \(fixture.name)")
        offset.note("The fill (blue) grown by 8 (green) and shrunk by 8 (orange).")
        offset.path(path.offset(by: 8), style: .result, anatomy: false)
        offset.path(path, style: .subject, anatomy: false)
        offset.path(path.offset(by: -8), style: .other, anatomy: false)
        SVGOutput.write(offset, to: "offset/\(fixture.name)")
    }
}

#if canImport(CoreGraphics)
extension CGLineCap {
    init(_ cap: BezierPath.LineCap) {
        switch cap {
        case .butt: self = .butt
        case .round: self = .round
        case .square: self = .square
        }
    }
}

extension CGLineJoin {
    init(_ join: BezierPath.LineJoin) {
        switch join {
        case .miter: self = .miter
        case .round: self = .round
        case .bevel: self = .bevel
        }
    }
}
#endif
