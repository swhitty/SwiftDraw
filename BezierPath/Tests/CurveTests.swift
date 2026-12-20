//
//  CurveTests.swift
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

struct CurveTests {

    @Test
    func overlappingCurveBoundsIntersect() throws {
        let c1 = BezierCurve(
            from: Point(100, 300),
            control1: Point(200, 233.34),
            control2: Point(300, 233.34),
            to: Point(400, 300)
        )
        let c2 = BezierCurve(
            from: Point(250, 400),
            control1: Point(316.66, 300),
            control2: Point(316.66, 200),
            to: Point(250, 100)
        )
        let overlap = c1.bounds.intersection(with: c2.bounds)

        var svg = SVGDocument("curve bounds overlap")
        svg.note("curves cross near (299.93, 255.54)")
        svg.path(BezierPath(c1), style: .outline)
        svg.path(BezierPath(c2), style: .outline)
        svg.rect(c1.bounds)
        svg.rect(c2.bounds)
        if let overlap {
            svg.rect(overlap, style: .init(stroke: "#dc2626", fill: "#dc2626", fillOpacity: 0.15, strokeWidth: 1))
        }
        svg.point(Point(299.9267, 255.5437), label: "crossing")
        SVGOutput.write(svg, to: "curves/bounds-overlap")

        #expect(c1.bounds.intersects(rect: c2.bounds))
        #expect(overlap != nil)
    }

    /// `curves` should describe the same edges as the path: each subpath's
    /// `Z` returns to that subpath's own start, and a `Z` of zero length draws nothing.
    @Test(arguments: PathFixture.drawable)
    func curvesFollowThePath(_ fixture: PathFixture) {
        let path = fixture.path
        let expected = path.walked.compactMap { segment -> (from: Point, to: Point)? in
            if case let .close(from, to) = segment, from == to { return nil }
            return segment.endpoints
        }
        let actual = path.curves.array.map { (from: $0.from, to: $0.to) }

        #expect(actual.count == expected.count)
        for (a, e) in zip(actual, expected) {
            #expect(a.from == e.from && a.to == e.to, "curve \(a) should be \(e)")
        }
    }
}
