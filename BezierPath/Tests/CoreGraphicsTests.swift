//
//  CoreGraphicsTests.swift
//  swift-bezier-path
//
//  Created by Simon Whitty on 21/12/26.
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

//  Round trips between BezierPath's types and CoreGraphics', and the exact
//  cubics `elevatingQuadCurves()` puts in place of quadratic curves.

import Testing
@testable import SwiftDrawBezierPath

struct ElevatingQuadCurvesTests {

    /// A quadratic, a cubic and a line, then a second subpath that closes
    /// and starts again from its start with a quadratic.
    private func mixed() -> BezierPath {
        var path = BezierPath()
        path.move(to: Point(x: 10, y: 20))
        path.quadCurve(to: Point(x: 90, y: 30), control: Point(x: 40, y: -60))
        path.curve(to: Point(x: 150, y: 80), control1: Point(x: 110, y: 10), control2: Point(x: 140, y: 120))
        path.line(to: Point(x: 160, y: 160))
        path.move(to: Point(x: 200, y: 200))
        path.line(to: Point(x: 300, y: 210))
        path.close()
        path.quadCurve(to: Point(x: 250, y: 320), control: Point(x: 330, y: 400))
        return path
    }

    @Test
    func replacesOnlyQuadraticCurves() {
        let path = mixed()
        let elevated = path.elevatingQuadCurves()
        let before = path.segments
        let after = elevated.segments
        #expect(after.count == before.count)
        for i in before.indices {
            switch (before[i], after[i]) {
            case (.quadCurve(let p, _), .curve(let q, _, _)):
                #expect(p == q)
            case (.quadCurve, _):
                Issue.record("segment \(i) is still a quadratic curve")
            default:
                #expect(before[i] == after[i], "segment \(i) changed")
            }
        }
    }

    @Test
    func cubicsDrawTheSameCurves() {
        let path = mixed()
        let elevated = path.elevatingQuadCurves()
        let before = path.segments
        let after = elevated.segments
        var current = Point.zero
        var start = Point.zero
        var checked = 0
        for i in before.indices {
            switch (before[i], after[i]) {
            case (.move(let p), _):
                current = p
                start = p
            case (.close, _):
                current = start
            case (.quadCurve(let p, let c), .curve(_, let c1, let c2)):
                for t in [0, 0.1, 0.25, 0.5, 0.75, 0.9, 1] {
                    let s = 1 - t
                    let quadratic = current * (s * s) + c * (2 * s * t) + p * (t * t)
                    let cubic = current * (s * s * s) + c1 * (3 * s * s * t) + c2 * (3 * s * t * t) + p * (t * t * t)
                    #expect(
                        abs(quadratic.x - cubic.x) <= 1e-12 && abs(quadratic.y - cubic.y) <= 1e-12,
                        "segment \(i) at t = \(t): \(quadratic) and \(cubic)"
                    )
                }
                current = p
                checked += 1
            case (.line(let p), _), (.curve(let p, _, _), _):
                current = p
            default:
                Issue.record("segment \(i) doesn't match")
            }
        }
        #expect(checked == 2)
    }
}

#if canImport(CoreGraphics)
import CoreGraphics

struct CoreGraphicsTests {

    @Test
    func pathRoundTripKeepsQuadraticCurves() {
        var path = BezierPath()
        path.move(to: Point(x: 10, y: 20))
        path.quadCurve(to: Point(x: 90, y: 30), control: Point(x: 40, y: -60))
        path.curve(to: Point(x: 150, y: 80), control1: Point(x: 110, y: 10), control2: Point(x: 140, y: 120))
        path.line(to: Point(x: 160, y: 160))
        path.close()
        path.move(to: Point(x: 200, y: 200))
        path.quadCurve(to: Point(x: 250, y: 320), control: Point(x: 330, y: 400))

        let roundTripped = BezierPath(path.cgPath)
        let same = roundTripped == path
        #expect(same)
    }

    @Test
    func pointRoundTrip() {
        let point = Point(x: -12.5, y: 1e9 + 0.25)
        #expect(Point(point.cgPoint) == point)
        #expect(Point(CGPoint(x: 3, y: 4)).cgPoint == CGPoint(x: 3, y: 4))
    }

    @Test
    func rectRoundTrip() {
        let rect = Rect(min: Point(x: -10, y: 20), max: Point(x: 30.5, y: 60))
        #expect(Rect(rect.cgRect) == rect)
        #expect(rect.cgRect == CGRect(x: -10, y: 20, width: 40.5, height: 40))
    }

    @Test
    func rectFromNegativeSizeIsStandardized() {
        let flipped = CGRect(x: 30, y: 60, width: -40, height: -40)
        #expect(Rect(flipped) == Rect(min: Point(x: -10, y: 20), max: Point(x: 30, y: 60)))
    }

    @Test
    func affineTransformRoundTrip() {
        let transform = AffineTransform(a: 1.5, b: 0.25, c: -0.5, d: 2, tx: 10, ty: -20)
        #expect(AffineTransform(transform.cgAffineTransform) == transform)

        let cg = CGAffineTransform(rotationAngle: 0.3).translatedBy(x: 5, y: 7).scaledBy(x: 2, y: 3)
        #expect(AffineTransform(cg).cgAffineTransform == cg)
    }

    @Test
    func affineTransformAppliesAsCoreGraphicsDoes() {
        let cg = CGAffineTransform(rotationAngle: 0.7).translatedBy(x: 12, y: -3).scaledBy(x: 1.5, y: 0.5)
        let point = Point(x: 40, y: 25)
        let ours = point.applying(AffineTransform(cg))
        let theirs = Point(point.cgPoint.applying(cg))
        #expect(abs(ours.x - theirs.x) <= 1e-12 && abs(ours.y - theirs.y) <= 1e-12)
    }

    @Test
    func fillRuleRoundTrips() {
        for rule in [BezierPath.FillRule.nonZero, .evenOdd] {
            #expect(CGPathFillRule(rule).map(BezierPath.FillRule.init) == rule)
        }
        #expect(CGPathFillRule(.positive) == nil)
        #expect(CGPathFillRule(.negative) == nil)
        #expect(BezierPath.FillRule(CGPathFillRule.winding) == .nonZero)
        #expect(BezierPath.FillRule(CGPathFillRule.evenOdd) == .evenOdd)
    }

    @Test
    func lineCapRoundTrips() {
        for cap in [BezierPath.LineCap.butt, .round, .square] {
            #expect(BezierPath.LineCap(CGLineCap(cap)) == cap)
        }
        for cap in [CGLineCap.butt, .round, .square] {
            #expect(CGLineCap(BezierPath.LineCap(cap)) == cap)
        }
    }

    @Test
    func lineJoinRoundTrips() {
        for join in [BezierPath.LineJoin.miter, .round, .bevel] {
            #expect(BezierPath.LineJoin(CGLineJoin(join)) == join)
        }
        for join in [CGLineJoin.miter, .round, .bevel] {
            #expect(CGLineJoin(BezierPath.LineJoin(join)) == join)
        }
    }
}
#endif
