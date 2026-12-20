//
//  PathOperationsTests.swift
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
//

import Testing
@testable import SwiftDrawBezierPath

#if canImport(CoreGraphics)
import CoreGraphics
#endif

struct PathOperationsTests {

    @Test func containsFollowsTheFillRule() {
        let path = square(0, 0, 10) + square(2, 2, 6)
        #expect(PathOperations.contains([PathPoint(5, 5), PathPoint(1, 1)], in: path) == [true, true])
        #expect(
            PathOperations.contains([PathPoint(5, 5), PathPoint(1, 1)], in: path, fillRule: .evenOdd)
                == [false, true]
        )
    }

    @Test func strokeOutlineCoversTheStroke() {
        let line: [PathSegment] = [.move(to: PathPoint(0, 0)), .line(to: PathPoint(10, 0))]
        let outline = PathOperations.strokeOutline(of: line, style: .init(width: 2))
        let points = [PathPoint(5, 0.9), PathPoint(5, -0.9), PathPoint(5, 1.1), PathPoint(-0.1, 0), PathPoint(10.1, 0)]
        #expect(PathOperations.contains(points, in: outline) == [true, true, false, false, false])
    }

    @Test func roundCapsExtendTheStroke() {
        let line: [PathSegment] = [.move(to: PathPoint(0, 0)), .line(to: PathPoint(10, 0))]
        let outline = PathOperations.strokeOutline(of: line, style: .init(width: 2, cap: .round))
        let points = [PathPoint(-0.9, 0), PathPoint(10.9, 0), PathPoint(-0.9, 0.9)]
        #expect(PathOperations.contains(points, in: outline) == [true, true, false])
    }

    @Test func unionAndIntersection() {
        let a = square(0, 0, 10)
        let b = square(5, 5, 10)
        let points = [PathPoint(2, 2), PathPoint(12, 12), PathPoint(7, 7), PathPoint(12, 2)]
        let union = PathOperations.union(a, b)
        #expect(PathOperations.contains(points, in: union) == [true, true, true, false])
        let intersection = PathOperations.intersection(a, b)
        #expect(PathOperations.contains(points, in: intersection) == [false, false, true, false])
    }

    // a marker clipped to its viewport: its tip lies a Float step from the clip's edge
    @Test func intersectionLeavesNoSliverAlongAnEdge() {
        let triangle: [PathSegment] = [
            .move(to: PathPoint(35, 30)),
            .line(to: PathPoint(25, Double(Float(25.000002)))),
            .line(to: PathPoint(35, 20)),
            .close,
        ]
        let clip: [PathSegment] = [
            .move(to: PathPoint(25, Double(Float(30.000002)))),
            .line(to: PathPoint(Double(Float(24.999998)), Double(Float(20.000002)))),
            .line(to: PathPoint(35, 20)),
            .line(to: PathPoint(35, 30)),
            .close,
        ]
        let intersection = PathOperations.intersection(triangle, clip)
        #expect(intersection.filter { $0 == .close }.count == 1)
    }

    @Test func normalizedRemovesTheOverlap() {
        // a square wound twice is filled once
        let path = PathOperations.normalized(square(0, 0, 10) + square(0, 0, 10), fillRule: .nonZero)
        #expect(path.filter { $0 == .close }.count == 1)
        #expect(PathOperations.contains([PathPoint(5, 5)], in: path) == [true])
    }

    @Test(arguments: [true, false])
    func signedAreaIsPositiveClockwise(clockwise: Bool) {
        let circle = halfCircles(radius: 10, clockwise: clockwise)
        // two cubic half circles enclose 16/5 r², a little more than the circle's πr²
        let expected = 320.0
        #expect(
            PathOperations.signedArea(of: circle).isApproximately(clockwise ? expected : -expected, tolerance: 1e-9)
        )
        #expect(PathOperations.signedArea(of: square(0, 0, 10)).isApproximately(100, tolerance: 1e-9))
    }

    @Test func signedAreaClosesSubpaths() {
        // an open L and its closed triangle enclose the same area
        let open: [PathSegment] = [
            .move(to: PathPoint(0, 0)), .line(to: PathPoint(10, 0)), .line(to: PathPoint(10, 10)),
        ]
        #expect(PathOperations.signedArea(of: open).isApproximately(50, tolerance: 1e-9))
        #expect(PathOperations.signedArea(of: open + [.close] + square(20, 0, 2)).isApproximately(54, tolerance: 1e-9))
    }

    // BezierPath's integration agrees with the closed form, ½∮(x dy − y dx), exact for lines and cubics
    @Test func signedAreaMatchesClosedForm() {
        let path: [PathSegment] = [
            .move(to: PathPoint(2, 2)),
            .cubic(to: PathPoint(18, 4), control1: PathPoint(6, 18), control2: PathPoint(12, -6)),
            .line(to: PathPoint(10, 18)),
            .close,
            .move(to: PathPoint(30, 30)),
            .cubic(to: PathPoint(40, 30), control1: PathPoint(50, 50), control2: PathPoint(20, 50)),
        ]
        let area = PathOperations.signedArea(of: path)
        #expect(area.isApproximately(closedFormArea(of: path), tolerance: 1e-9))
        #expect(area != 0)
    }

    #if canImport(CoreGraphics)
    // the outline BezierPath strokes covers what CoreGraphics' does
    @Test(arguments: [PathOperations.LineJoin.miter, .round, .bevel])
    func strokeCoversWhatCoreGraphicsStrokes(join: PathOperations.LineJoin) {
        let path: [PathSegment] = [
            .move(to: PathPoint(2, 2)),
            .cubic(to: PathPoint(18, 4), control1: PathPoint(6, 18), control2: PathPoint(12, -6)),
            .line(to: PathPoint(10, 18)),
            .close,
        ]
        let style = PathOperations.StrokeStyle(width: 3, cap: .butt, join: join, miterLimit: 4)
        let outline = PathOperations.strokeOutline(of: path, style: style)
        let cgOutline = makeCGPath(path).copy(
            strokingWithWidth: 3,
            lineCap: .butt,
            lineJoin: join == .miter ? .miter : join == .round ? .round : .bevel,
            miterLimit: 4
        )

        var points = [PathPoint]()
        for x in stride(from: -2.0, through: 22, by: 0.25) {
            for y in stride(from: -4.0, through: 22, by: 0.25) {
                points.append(PathPoint(x, y))
            }
        }
        let a = PathOperations.contains(points, in: outline)
        let b = points.map { cgOutline.contains(CGPoint(x: $0.x, y: $0.y), using: .winding) }
        // points on the outline may go either way
        let differing = zip(a, b).filter { $0 != $1 }.count
        #expect(differing <= points.count / 200)
    }

    private func makeCGPath(_ segments: [PathSegment]) -> CGPath {
        let path = CGMutablePath()
        for segment in segments {
            switch segment {
            case let .move(to: p):
                path.move(to: CGPoint(x: p.x, y: p.y))
            case let .line(to: p):
                path.addLine(to: CGPoint(x: p.x, y: p.y))
            case let .cubic(to: p, control1: c1, control2: c2):
                path.addCurve(
                    to: CGPoint(x: p.x, y: p.y),
                    control1: CGPoint(x: c1.x, y: c1.y),
                    control2: CGPoint(x: c2.x, y: c2.y)
                )
            case .close:
                path.closeSubpath()
            }
        }
        return path
    }
    #endif

    private func closedFormArea(of segments: [PathSegment]) -> Double {
        func c(_ a: PathPoint, _ b: PathPoint) -> Double { a.x * b.y - b.x * a.y }
        var area = 0.0
        var start = PathPoint(0, 0)
        var current = PathPoint(0, 0)
        for segment in segments {
            switch segment {
            case let .move(to: p):
                area += c(current, start) / 2
                start = p
                current = p
            case let .line(to: p):
                area += c(current, p) / 2
                current = p
            case let .cubic(to: p3, control1: p1, control2: p2):
                let p0 = current
                area += 3 / 10 * c(p0, p1) + 3 / 20 * c(p0, p2) + 1 / 20 * c(p0, p3)
                area += 3 / 20 * c(p1, p2) + 3 / 20 * c(p1, p3) + 3 / 10 * c(p2, p3)
                current = p3
            case .close:
                area += c(current, start) / 2
                current = start
            }
        }
        return area + c(current, start) / 2
    }

    /// A circle about (0, 0) of two cubics: clockwise on screen (y down) through (0, -radius) first.
    private func halfCircles(radius r: Double, clockwise: Bool) -> [PathSegment] {
        let k = r * 4 / 3
        let y: Double = clockwise ? -1 : 1
        return [
            .move(to: PathPoint(-r, 0)),
            .cubic(to: PathPoint(r, 0), control1: PathPoint(-r, y * k), control2: PathPoint(r, y * k)),
            .cubic(to: PathPoint(-r, 0), control1: PathPoint(r, -y * k), control2: PathPoint(-r, -y * k)),
            .close,
        ]
    }

    private func square(_ x: Double, _ y: Double, _ size: Double) -> [PathSegment] {
        [
            .move(to: PathPoint(x, y)),
            .line(to: PathPoint(x + size, y)),
            .line(to: PathPoint(x + size, y + size)),
            .line(to: PathPoint(x, y + size)),
            .close,
        ]
    }
}
