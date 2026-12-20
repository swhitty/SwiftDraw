//
//  ContourTreeTests.swift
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

//  Nested contours checked by brute force: a contour's parent is the
//  smallest other contour around a point on it, and its depth is how many
//  contours are around it.

@testable import SwiftDrawBezierPath
import Testing

struct ContourTreeTests {

    struct Nest: Sendable, CustomTestStringConvertible {
        var name: String
        var data: String
        var rule: BezierPath.FillRule

        var testDescription: String { name }
        var path: BezierPath { PathFixture(name: name, data: data, kinds: [], notes: "").path }

        static let all: [Nest] = [
            Nest(
                name: "rings",
                data: (0..<6).map {
                    Shapes.rect(
                        x: 10 + 14 * Double($0),
                        y: 10 + 14 * Double($0),
                        width: 180 - 28 * Double($0),
                        height: 180 - 28 * Double($0)
                    )
                }.joined(separator: " "),
                rule: .evenOdd
            ),
            Nest(
                name: "circle-rings",
                data: (0..<5).map { Shapes.circle(cx: 100, cy: 100, r: 90 - 17 * Double($0)) }.joined(separator: " "),
                rule: .evenOdd
            ),
            Nest(
                name: "islands",
                data: [
                    Shapes.rect(x: 10, y: 10, width: 180, height: 180),
                    Shapes.rect(x: 25, y: 25, width: 70, height: 150, clockwise: false),
                    Shapes.rect(x: 105, y: 25, width: 70, height: 70, clockwise: false),
                    Shapes.circle(cx: 60, cy: 60, r: 20),
                    Shapes.circle(cx: 60, cy: 130, r: 20),
                    Shapes.rect(x: 210, y: 10, width: 60, height: 60),
                ].joined(separator: " "),
                rule: .nonZero
            ),
            Nest(
                name: "touching-corners",
                data: [
                    Shapes.rect(x: 10, y: 10, width: 80, height: 80),
                    Shapes.rect(x: 90, y: 90, width: 80, height: 80),
                    Shapes.rect(x: 30, y: 30, width: 40, height: 40, clockwise: false),
                ].joined(separator: " "),
                rule: .nonZero
            ),
        ]
    }

    private func check(_ path: borrowing BezierPath, _ rule: BezierPath.FillRule) {
        let tree = path.contourTree(fillRule: rule)
        let contours = tree.contours
        // Segments: an array can't hold the paths themselves.
        let all = tree.path.segments
        let loops: [[BezierPath.Segment]] = contours.map { contour in contour.segments.map { all[$0] } }
        for (k, contour) in contours.enumerated() {
            #expect(contour.isHole == (contour.area < 0), "contour \(k)")
            if let parent = contour.parent { #expect(parent < k, "depth first: \(k)") }

            // Around a point on the contour: every contour it lies inside.
            var probe = Point.zero
            BezierPath(segments: loops[k]).forEachCurve { index, curve in if index <= 1 { probe = curve.point(at: 0.5) }
            }
            let around = contours.indices.filter {
                $0 != k && BezierPath(segments: loops[$0]).windingNumber(at: probe) != 0
            }
            let smallest = around.min { abs(contours[$0].area) < abs(contours[$1].area) }
            #expect(contour.parent == smallest, "contour \(k) parent")
            #expect(contour.depth == around.count, "contour \(k) depth")
        }
        // The contours together are the normalized fill.
        let normalized = path.normalized(fillRule: rule)
        let count = normalized.count
        #expect(tree.path.count == count)
    }

    @Test(arguments: Nest.all)
    func nestsMatchBruteForce(_ nest: Nest) {
        check(nest.path, nest.rule)
    }

    @Test(arguments: PathFixture.drawable)
    func fixturesMatchBruteForce(_ fixture: PathFixture) {
        check(fixture.path, .nonZero)
        check(fixture.path, .evenOdd)
    }

    @Test(arguments: PathPair.all)
    func xorsMatchBruteForce(_ pair: PathPair) {
        check(pair.pathA.symmetricDifference(pair.pathB), .nonZero)
    }

    @Test
    func ringsAlternate() {
        let nest = Nest.all[0]
        let tree = nest.path.contourTree(fillRule: .evenOdd)
        #expect(tree.contours.map(\.depth) == [0, 1, 2, 3, 4, 5])
        #expect(tree.children(of: nil) == [0])
        #expect(tree.children(of: 2) == [3])
        #expect(tree.contours.map(\.isHole) == [false, true, false, true, false, true])
    }

    @Test
    func islandsAreChildrenOfTheirHoles() {
        let tree = Nest.all[2].path.contourTree()
        let tops = tree.children(of: nil)
        #expect(tops.count == 2)
        let square = tops.first { abs(tree.contours[$0].area - 180 * 180) < 1e-6 }!
        let holes = tree.children(of: square)
        #expect(holes.count == 2)
        let islands = holes.map { tree.children(of: $0).count }.sorted()
        #expect(islands == [0, 2])
    }

    @Test(arguments: Nest.all)
    func gallery(_ nest: Nest) {
        let tree = nest.path.contourTree(fillRule: nest.rule)
        var svg = SVGDocument("contour tree · \(nest.name)")
        svg.note("Outer contours green, holes orange, labelled by depth.")
        for k in tree.contours.indices {
            let contour = tree.contours[k]
            svg.path(tree.path(of: k), style: contour.isHole ? .other : .result, anatomy: false)
            var start = Point.zero
            tree.path(of: k).forEachCurve { index, curve in if index <= 1 { start = curve.from } }
            svg.point(start, label: "\(contour.depth)")
        }
        SVGOutput.write(svg, to: "contourtree/\(nest.name)")
    }
}
