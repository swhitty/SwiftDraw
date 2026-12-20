//
//  LayerTree.Builder.Path.ArcTests.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 14/2/25.
//  Copyright 2025 Simon Whitty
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

import SwiftDrawBezierPath
@testable import SwiftDraw
import Testing

struct LayerTreeBuilderPathArcTests {

    /// Radii and centres of the arcs that round corners and draw circles in icons.
    static let circles: [(radius: LayerTree.Float, center: LayerTree.Point)] = [1, 1.5, 2, 2.5, 3, 4, 5, 7, 10, 12, 24]
        .flatMap { r in
            [LayerTree.Point(0, 0), LayerTree.Point(12, 12), LayerTree.Point(3.5, 17.25), LayerTree.Point(100, 40)]
                .map { (r, $0) }
        }

    // Each quarter turn takes one cubic, and the last ends exactly on the end point. Counted in Float, an angle a
    // hair over a quarter turn used to take one more.
    @Test(arguments: [(quarters: 1, large: false), (quarters: 2, large: false), (quarters: 3, large: true)])
    func eachQuarterTurnIsOneCurve(quarters: Int, large: Bool) {
        for (r, c) in Self.circles {
            for sweep in [true, false] {
                let start = LayerTree.Point(c.x + r, c.y)
                // a quarter turn either way round ends on the y axis, a half turn on the far side
                let end =
                    quarters == 2
                    ? LayerTree.Point(c.x - r, c.y)
                    : LayerTree.Point(c.x, c.y + (sweep == (quarters == 1) ? r : -r))
                let segments = arc(from: start, to: end, large: large, sweep: sweep, rx: r, ry: r)
                #expect(segments.count == quarters, "radius \(r) at \(c), sweep \(sweep)")
                #expect(segments.allSatisfy { $0.isCubic })
                #expect(segments.last?.location == end)
            }
        }
    }

    // a half circle passes exactly through the point on its axis
    @Test
    func quarterPointsLieOnTheAxes() {
        for (r, c) in Self.circles {
            let segments = arc(from: LayerTree.Point(c.x + r, c.y), to: LayerTree.Point(c.x - r, c.y), rx: r, ry: r)
            #expect(segments.first?.location == LayerTree.Point(c.x, c.y + r), "radius \(r) at \(c)")
        }
    }

    // just over a quarter turn still needs two cubics to stay close to the arc
    @Test
    func moreThanAQuarterTurnTakesTwoCurves() {
        // (-1, √99) lies on the circle about 95.7° round; no cos or sin, which are ambiguous on Windows
        let end = LayerTree.Point(-1, LayerTree.Float(99).squareRoot())
        #expect(arc(from: LayerTree.Point(10, 0), to: end, rx: 10, ry: 10).count == 2)
    }

    // SVG's rotation is in degrees: an ellipse turned 90° spans its long axis down the page
    @Test
    func rotationIsInDegrees() {
        let segments = arc(from: .zero, to: LayerTree.Point(0, 40), rx: 20, ry: 10, rotation: 90)
        #expect(segments.count == 2)
        let middle = segments.first?.location ?? .zero
        #expect(abs(middle.x).isApproximately(10, tolerance: 1e-4))
        #expect(middle.y.isApproximately(20, tolerance: 1e-4))
    }

    // as SVG's implementation notes say: a zero radius draws a line, and an arc to where it starts draws nothing
    @Test
    func degenerateArcs() {
        let start = LayerTree.Point(1, 2)
        let end = LayerTree.Point(5, 7)
        #expect(arc(from: start, to: end, rx: 0, ry: 3) == [.line(to: end)])
        #expect(arc(from: start, to: end, rx: 3, ry: 0) == [.line(to: end)])
        #expect(arc(from: start, to: start, rx: 3, ry: 3).isEmpty)
        #expect(arc(from: start, to: end, rx: .nan, ry: 3) == [.line(to: end)])
        #expect(arc(from: start, to: end, rx: .infinity, ry: 3) == [.line(to: end)])
        #expect(arc(from: start, to: LayerTree.Point(.nan, 1), rx: 3, ry: 3).isEmpty)
    }

    // radii too small to span the points grow until they do, a half ellipse between them
    @Test
    func smallRadiiAreScaledUp() {
        let segments = arc(from: .zero, to: LayerTree.Point(10, 0), rx: 1, ry: 1)
        #expect(segments.count == 2)
        #expect(segments.first?.location == LayerTree.Point(5, 5) || segments.first?.location == LayerTree.Point(5, -5))
    }

    private func arc(
        from start: LayerTree.Point,
        to end: LayerTree.Point,
        large: Bool = false,
        sweep: Bool = true,
        rx: LayerTree.Float,
        ry: LayerTree.Float,
        rotation: LayerTree.Float = 0
    ) -> [LayerTree.Path.Segment] {
        LayerTree.Builder.makeArc(from: start, to: end, large: large, sweep: sweep, rx: rx, ry: ry, rotation: rotation)
    }
}

private extension LayerTree.Path.Segment {
    var isCubic: Bool {
        if case .curve = self { true } else { false }
    }
}
