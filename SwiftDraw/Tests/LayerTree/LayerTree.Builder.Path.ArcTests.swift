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

import Foundation
@testable import SwiftDraw
import Testing

struct LayerTreeBuilderPathArcTests {

    @Test
    func clampedLimitsValueToRange() {
        #expect(5.clamped(to: 0...10) == 5)
        #expect((10.1).clamped(to: 0...10) == 10)
        #expect((-1).clamped(to: 0...10) == 0)
        #expect(Double.infinity.clamped(to: 0...10) == 10)
        #expect((-Double.infinity).clamped(to: 0...10) == 0)
        #expect(Double.nan.clamped(to: 0...10) == 0)
        #expect((-Double.nan).clamped(to: 0...10) == 0)
    }

    @Test
    func vectorAngleBetweenVectors() {
        #expect(vectorAngle(ux: 1, uy: 1, vx: 1, vy: 1) == 0)
        #expect(vectorAngle(ux: 1, uy: 1, vx: -1, vy: 1).isApproximately(1.5707964, tolerance: 0.001))
        #expect(vectorAngle(ux: 1, uy: 1, vx: .nan, vy: 1).isApproximately(3.1415925, tolerance: 0.001))
    }

    /// Radii and centres of the arcs that round corners and draw circles in icons.
    static let circles: [(radius: LayerTree.Float, center: LayerTree.Point)] = [1, 1.5, 2, 2.5, 3, 4, 5, 7, 10, 12, 24]
        .flatMap { r in
            [LayerTree.Point(0, 0), LayerTree.Point(12, 12), LayerTree.Point(3.5, 17.25), LayerTree.Point(100, 40)]
                .map { (r, $0) }
        }

    // Each quarter turn takes one cubic. Counted in Float, an angle a hair over a quarter turn used to take one more.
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
                let curves = makeCubic(from: start, to: end, large: large, sweep: sweep, rx: r, ry: r, rotation: 0)
                #expect(curves.count == quarters, "radius \(r) at \(c), sweep \(sweep)")
                let last = curves.last?.p ?? start
                #expect(
                    last.x.isApproximately(end.x, tolerance: 1e-3) && last.y.isApproximately(end.y, tolerance: 1e-3)
                )
            }
        }
    }

    // just over a quarter turn still needs two cubics to stay close to the arc
    @Test
    func moreThanAQuarterTurnTakesTwoCurves() {
        let angle = LayerTree.Float.pi / 2 * 1.01
        // typed apart: Windows' type checker gives up on the expression inline
        let x: LayerTree.Float = 10 * cos(angle)
        let y: LayerTree.Float = 10 * sin(angle)
        let end = LayerTree.Point(x, y)
        let curves = makeCubic(
            from: LayerTree.Point(10, 0),
            to: end,
            large: false,
            sweep: true,
            rx: 10,
            ry: 10,
            rotation: 0
        )
        #expect(curves.count == 2)
    }
}
