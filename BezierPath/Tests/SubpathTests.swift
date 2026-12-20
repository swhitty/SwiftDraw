//
//  SubpathTests.swift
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

//  The subpath index, and booleans handing subpaths that touch no other
//  straight to the result. Each result is checked against the same
//  operation with a spoiler added: a line drawn out and back across
//  everything, which encloses nothing but meets every subpath's box, so
//  nothing is handed through and the full work decides every subpath.

@testable import SwiftDrawBezierPath
import Foundation
import Testing

struct SubpathTests {

    private func path(_ data: String) -> BezierPath {
        PathFixture(name: "subpaths", data: data, kinds: [], notes: "").path
    }

    // MARK: Index

    @Test
    func indexFindsEachSubpathAndItsBox() {
        // A triangle, a lone move, a curve, then drawing after a close,
        // which starts where the closed subpath did.
        let p = path("M 0 0 L 10 0 L 10 10 Z M 50 50 M 20 20 C 30 40 40 -10 50 20 Z L 5 30 L 0 30")
        let index = p.subpathIndex
        #expect(index.map(\.segments) == [0..<4, 4..<5, 5..<8, 8..<10])
        #expect(index[0].controlBounds == Rect(min: Point(x: 0, y: 0), max: Point(x: 10, y: 10)))
        #expect(index[1].controlBounds == Rect(min: Point(x: 50, y: 50), max: Point(x: 50, y: 50)))
        // Control points included.
        #expect(index[2].controlBounds == Rect(min: Point(x: 20, y: -10), max: Point(x: 50, y: 40)))
        // From the start (20, 20), not the last move.
        #expect(index[3].controlBounds == Rect(min: Point(x: 0, y: 20), max: Point(x: 20, y: 30)))

        // Drawing before any move starts at the origin.
        let bare = path("L 10 5 L 10 10")
        #expect(bare.subpathIndex.map(\.segments) == [0..<2])
        #expect(bare.subpathIndex[0].controlBounds == Rect(min: Point(x: 0, y: 0), max: Point(x: 10, y: 10)))
        #expect(BezierPath().subpathIndex.isEmpty)
    }

    // MARK: Booleans

    /// Shapes in a grid, apart, with a cluster of overlapping ones. Some
    /// cross themselves, one is open and one is too large to check
    /// quickly: those take the full work.
    private static let scattered: [String] = [
        Shapes.circle(cx: 20, cy: 20, r: 15),
        Shapes.circle(cx: 60, cy: 20, r: 15, clockwise: false),
        Shapes.rect(x: 85, y: 5, width: 30, height: 30),
        Shapes.rect(x: 125, y: 5, width: 30, height: 30, clockwise: false),
        Shapes.star(cx: 20, cy: 60, r: 15, points: 5, step: 2),
        Shapes.roundedRect(x: 45, y: 45, width: 30, height: 30, radius: 8),
        // A figure of eight.
        "M 85 45 L 115 75 L 115 45 L 85 75 Z",
        // Open: closed by a line, as filling does.
        "M 125 45 L 155 45 L 140 75",
        // 40 sides.
        "M 35 100 "
            + (1..<40).map { k -> String in
                let angle = Double(k) * 2 * .pi / 40
                return "L \(20 + 15 * cos(angle)) \(100 + 15 * sin(angle))"
            }.joined(separator: " ") + " Z",
        // Two overlapping, then one inside another.
        Shapes.circle(cx: 60, cy: 100, r: 12),
        Shapes.circle(cx: 70, cy: 100, r: 12),
        Shapes.rect(x: 85, y: 85, width: 30, height: 30),
        Shapes.rect(x: 92, y: 92, width: 16, height: 16, clockwise: false),
        // Touching boxes count as meeting.
        Shapes.rect(x: 125, y: 85, width: 15, height: 30),
        Shapes.rect(x: 140, y: 85, width: 15, height: 30),
    ]

    private static let spoiler = "M -10 -10 L 170 130 L -10 -10 Z"

    private func area(_ path: borrowing BezierPath) -> Double {
        var total = 0.0
        path.forEachCurve(closingOpenSubpaths: true) { _, curve in
            total += curve.signedAreaContribution
        }
        return total
    }

    @Test(arguments: BooleanTests.Operation.allCases)
    func isolatedSubpathsMatchTheFullWork(_ operation: BooleanTests.Operation) {
        let shapes = Self.scattered
        // Every other shape in each operand, and the second operand moved
        // so that some shapes meet one from the other operand.
        let a = path(shapes.enumerated().filter { $0.offset % 2 == 0 }.map(\.element).joined(separator: " "))
        let b = path(shapes.enumerated().filter { $0.offset % 2 == 1 }.map(\.element).joined(separator: " "))
            .applying(SwiftDrawBezierPath.AffineTransform.translation(x: 0, y: 3))
        let spoiled = path(
            shapes.enumerated().filter { $0.offset % 2 == 0 }.map(\.element).joined(separator: " ") + " " + Self.spoiler
        )

        var rng = SplitMix64(seed: 11)
        let probes = (0..<500).map { _ in
            Point(x: Double.random(in: -5...165, using: &rng), y: Double.random(in: -5...125, using: &rng))
        }
        for rule in BooleanTests.rules {
            let fast = operation.apply(a, b, rule)
            let full = operation.apply(spoiled, b, rule)
            #expect(abs(area(fast) - area(full)) <= 1e-6 * max(1, abs(area(full))), "\(rule)")
            for p in probes {
                #expect(fast.windingNumber(at: p) == full.windingNumber(at: p), "\(p) \(rule)")
            }
        }
    }

    @Test
    func onlySimpleSubpathsApartAreHandedThrough() {
        let data = Self.scattered.joined(separator: " ")
        func handedThrough(_ data: String) -> Int {
            BooleanOperation.loops(path(data), BezierPath(), fillRule: .nonZero) { a, _ in a }
                .filter(\.isolated).count
        }
        // The circles, squares, rounded square and open triangle: not the
        // star or figure of eight, which cross themselves, the 40-gon, or
        // any of the cluster.
        #expect(handedThrough(data) == 6)
        #expect(handedThrough(data + " " + Self.spoiler) == 0)
    }

    @Test
    func isolatedSubpathsNestAsTheFullWork() {
        let data = Self.scattered.joined(separator: " ")
        for rule in BooleanTests.rules {
            let fast = path(data).contourTree(fillRule: rule)
            let full = path(data + " " + Self.spoiler).contourTree(fillRule: rule)
            func summary(_ tree: borrowing ContourTree) -> [String] {
                tree.contours.map { "\($0.depth) \(($0.area * 1000).rounded() / 1000)" }.sorted()
            }
            #expect(summary(fast) == summary(full), "\(rule)")
        }
    }

    @Test
    func aLoneCircleIsHandedThroughCounterClockwise() {
        for clockwise in [true, false] {
            let circle = path(Shapes.circle(cx: 0, cy: 0, r: 10, clockwise: clockwise))
            let result = circle.normalized()
            #expect(result.count == circle.count)
            #expect(area(result) > 0)
            #expect(abs(area(result) - abs(area(circle))) < 1e-9)
            // Kept only where the rule fills it.
            let counterClockwise = area(circle) > 0
            #expect(circle.normalized(fillRule: .positive).isEmpty == !counterClockwise)
            #expect(circle.normalized(fillRule: .negative).isEmpty == counterClockwise)
        }
    }
}
