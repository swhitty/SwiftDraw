//
//  LayerTree.Path+PathOperationsTests.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 19/12/26.
//  Copyright 2026 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/SwiftDraw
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

@testable import SwiftDraw
import SwiftDrawBezierPath
import SwiftDrawDOM
import Testing

#if canImport(CoreGraphics)
import CoreGraphics
#endif

struct LayerTreePathOperationsTests {

    typealias Point = LayerTree.Point
    typealias Path = LayerTree.Path
    typealias Segment = LayerTree.Path.Segment

    @Test func containsFollowsTheFillRule() {
        let path = Path(square(0, 0, 10) + square(2, 2, 6))
        #expect(path.contains([Point(5, 5), Point(1, 1)]) == [true, true])
        #expect(path.contains([Point(5, 5), Point(1, 1)], rule: .evenodd) == [false, true])
    }

    @Test func strokeOutlineCoversTheStroke() {
        let line = Path([.move(to: Point(0, 0)), .line(to: Point(10, 0))])
        let outline = line.strokeOutline(width: 2, cap: .butt, join: .miter, miterLimit: 10)
        let points = [Point(5, 0.9), Point(5, -0.9), Point(5, 1.1), Point(-0.1, 0), Point(10.1, 0)]
        #expect(outline.contains(points) == [true, true, false, false, false])
    }

    @Test func roundCapsExtendTheStroke() {
        let line = Path([.move(to: Point(0, 0)), .line(to: Point(10, 0))])
        let outline = line.strokeOutline(width: 2, cap: .round, join: .miter, miterLimit: 10)
        #expect(outline.contains([Point(-0.9, 0), Point(10.9, 0), Point(-0.9, 0.9)]) == [true, true, false])
    }

    @Test func halvingCurvesLeavesLinesWhole() {
        let path = Path([
            .move(to: Point(0, 0)),
            .line(to: Point(8, 0)),
            .quadCurve(to: Point(8, 8), control: Point(16, 4)),
            .curve(to: Point(0, 8), control1: Point(8, 16), control2: Point(0, 16)),
            .close,
        ])
        #expect(
            path.halvingCurves().segments == [
                .move(to: Point(0, 0)),
                .line(to: Point(8, 0)),
                .quadCurve(to: Point(12, 4), control: Point(12, 2)),
                .quadCurve(to: Point(8, 8), control: Point(12, 6)),
                .curve(to: Point(4, 14), control1: Point(8, 12), control2: Point(6, 14)),
                .curve(to: Point(0, 8), control1: Point(2, 14), control2: Point(0, 12)),
                .close,
            ]
        )
    }

    @Test func unionAndIntersection() {
        let a = Path(square(0, 0, 10))
        let b = Path(square(5, 5, 10))
        let points = [Point(2, 2), Point(12, 12), Point(7, 7), Point(12, 2)]
        #expect(a.union(b).contains(points) == [true, true, true, false])
        #expect(a.intersection(b).contains(points) == [false, false, true, false])
    }

    // a marker clipped to its viewport: its tip lies a Float step from the clip's edge
    @Test func intersectionLeavesNoSliverAlongAnEdge() {
        let triangle = Path([
            .move(to: Point(35, 30)),
            .line(to: Point(25, Double(Float(25.000002)))),
            .line(to: Point(35, 20)),
            .close,
        ])
        let clip = Path([
            .move(to: Point(25, Double(Float(30.000002)))),
            .line(to: Point(Double(Float(24.999998)), Double(Float(20.000002)))),
            .line(to: Point(35, 20)),
            .line(to: Point(35, 30)),
            .close,
        ])
        #expect(triangle.intersection(clip).segments.count(where: \.isClose) == 1)
    }

    @Test func normalizedRemovesTheOverlap() {
        // a square wound twice is filled once
        let path = Path(square(0, 0, 10) + square(0, 0, 10)).normalized(rule: .nonzero)
        #expect(path.segments.count(where: \.isClose) == 1)
        #expect(path.contains([Point(5, 5)]) == [true])
    }

    @Test func quadraticCurvesComeBackAsCubics() {
        let path = Path([.move(to: Point(0, 0)), .quadCurve(to: Point(30, 0), control: Point(15, 30)), .close])
        let normalized = path.normalized(rule: .nonzero)
        #expect(!normalized.segments.contains { if case .quadCurve = $0 { true } else { false } })
        #expect(normalized.contains([Point(15, 10), Point(15, 20)]) == [true, false])
    }

    @Test(arguments: [true, false])
    func signedAreaIsPositiveClockwise(clockwise: Bool) {
        let circle = Path(halfCircles(radius: 10, clockwise: clockwise))
        // two cubic half circles enclose 16/5 r², a little more than the circle's πr²
        let expected = 320.0
        #expect(circle.path.signedArea.isApproximately(clockwise ? expected : -expected, tolerance: 1e-9))
        #expect(circle.direction == (clockwise ? .clockwise : .anticlockwise))
        #expect(Path(square(0, 0, 10)).path.signedArea.isApproximately(100, tolerance: 1e-9))
    }

    @Test func signedAreaClosesSubpaths() {
        // an open L and its closed triangle enclose the same area
        let open: [Segment] = [.move(to: Point(0, 0)), .line(to: Point(10, 0)), .line(to: Point(10, 10))]
        #expect(Path(open).path.signedArea.isApproximately(50, tolerance: 1e-9))
        #expect(Path(open + [.close] + square(20, 0, 2)).path.signedArea.isApproximately(54, tolerance: 1e-9))
    }

    // the closed form, ½∮(x dy − y dx), exact for lines and cubics
    @Test func signedAreaMatchesClosedForm() {
        let segments: [Segment] = [
            .move(to: Point(2, 2)),
            .curve(to: Point(18, 4), control1: Point(6, 18), control2: Point(12, -6)),
            .line(to: Point(10, 18)),
            .close,
            .move(to: Point(30, 30)),
            .curve(to: Point(40, 30), control1: Point(50, 50), control2: Point(20, 50)),
        ]
        let area = Path(segments).path.signedArea
        #expect(area.isApproximately(closedFormArea(of: segments), tolerance: 1e-9))
        #expect(area != 0)
    }

    #if canImport(CoreGraphics)
    // the outline BezierPath strokes covers what CoreGraphics' does
    @Test(arguments: [LayerTree.LineJoin.miter, .round, .bevel])
    func strokeCoversWhatCoreGraphicsStrokes(join: LayerTree.LineJoin) {
        let path = Path([
            .move(to: Point(2, 2)),
            .curve(to: Point(18, 4), control1: Point(6, 18), control2: Point(12, -6)),
            .line(to: Point(10, 18)),
            .close,
        ])
        let outline = path.strokeOutline(width: 3, cap: .butt, join: join, miterLimit: 4)
        let cgOutline = path.path.cgPath.copy(
            strokingWithWidth: 3,
            lineCap: .butt,
            lineJoin: CGLineJoin(BezierPath.LineJoin(join)),
            miterLimit: 4
        )

        var points = [Point]()
        for x in stride(from: -2.0, through: 22, by: 0.25) {
            for y in stride(from: -4.0, through: 22, by: 0.25) {
                points.append(Point(x, y))
            }
        }
        let a = outline.contains(points)
        let b = points.map { cgOutline.contains(CGPoint(x: $0.x, y: $0.y), using: .winding) }
        // points on the outline may go either way
        let differing = zip(a, b).filter { $0 != $1 }.count
        #expect(differing <= points.count / 200)
    }
    #endif

    private func closedFormArea(of segments: [Segment]) -> Double {
        func c(_ a: Point, _ b: Point) -> Double { a.x * b.y - b.x * a.y }
        var area = 0.0
        var start = Point(0, 0)
        var current = Point(0, 0)
        for segment in segments {
            switch segment {
            case let .move(to: p):
                area += c(current, start) / 2
                start = p
                current = p
            case let .line(to: p):
                area += c(current, p) / 2
                current = p
            case let .curve(to: p3, control1: p1, control2: p2):
                let p0 = current
                area += 3 / 10 * c(p0, p1) + 3 / 20 * c(p0, p2) + 1 / 20 * c(p0, p3)
                area += 3 / 20 * c(p1, p2) + 3 / 20 * c(p1, p3) + 3 / 10 * c(p2, p3)
                current = p3
            case .quadCurve:
                Issue.record("only lines and cubics have a closed form here")
            case .close:
                area += c(current, start) / 2
                current = start
            }
        }
        return area + c(current, start) / 2
    }

    /// A circle about (0, 0) of two cubics: clockwise on screen (y down) through (0, -radius) first.
    private func halfCircles(radius r: Double, clockwise: Bool) -> [Segment] {
        let k = r * 4 / 3
        let y: Double = clockwise ? -1 : 1
        return [
            .move(to: Point(-r, 0)),
            .curve(to: Point(r, 0), control1: Point(-r, y * k), control2: Point(r, y * k)),
            .curve(to: Point(-r, 0), control1: Point(r, -y * k), control2: Point(-r, -y * k)),
            .close,
        ]
    }

    private func square(_ x: Double, _ y: Double, _ size: Double) -> [Segment] {
        [
            .move(to: Point(x, y)),
            .line(to: Point(x + size, y)),
            .line(to: Point(x + size, y + size)),
            .line(to: Point(x, y + size)),
            .close,
        ]
    }
}
