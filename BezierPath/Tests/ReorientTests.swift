//
//  ReorientTests.swift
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

//  Reorienting must keep the fill, nonzero after against the rule before,
//  everywhere on a grid of points; and where no subpaths cross, keep
//  every subpath's segments, some reversed.

@testable import SwiftDrawBezierPath
import Foundation
import Testing

struct ReorientTests {

    // MARK: Checks

    func path(_ data: String...) -> BezierPath {
        try! BezierPath(svgPathData: data.joined(separator: " "))
    }

    /// The fill under nonzero after equals the fill under `rule` before,
    /// at a grid of points off any grid a shape is drawn on.
    func expectSameFill(
        _ original: borrowing BezierPath,
        _ result: borrowing BezierPath,
        rule: BezierPath.FillRule = .evenOdd,
        steps: Int = 61,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let box = original.bounds
        var wrong = 0
        var example = Point.zero
        for i in 0..<steps {
            for j in 0..<steps {
                let u = (Double(i) + 0.3183) / Double(steps)
                let v = (Double(j) + 0.2718) / Double(steps)
                let x: Double = box.min.x - 1 + (box.max.x - box.min.x + 2) * u
                let y: Double = box.min.y - 1 + (box.max.y - box.min.y + 2) * v
                let p = Point(x: x, y: y)
                if original.contains(p, fillRule: rule) != result.contains(p, fillRule: .nonZero) {
                    wrong += 1
                    example = p
                }
            }
        }
        #expect(wrong == 0, "fill differs at \(wrong) points, as at \(example)", sourceLocation: sourceLocation)
    }

    /// Each subpath of the result is the original's, or the original's
    /// reversed where listed.
    func expectSameSegments(
        _ original: borrowing BezierPath,
        _ result: borrowing Reorientation,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let normalized = result.isNormalized
        #expect(!normalized, sourceLocation: sourceLocation)
        let before = original.subpathIndex
        let after = result.path.subpathIndex
        #expect(before.count == after.count, sourceLocation: sourceLocation)
        guard before.count == after.count else { return }
        let reversed = Set(result.reversedSubpaths)
        let a = original.segments
        let b = result.path.segments
        for k in before.indices {
            var expected = a.extracting(before[k].segments).array
            if reversed.contains(k) {
                if case .move = expected.first {
                } else {
                    Issue.record("subpath \(k) has no move", sourceLocation: sourceLocation)
                }
                let turned = BezierPath(segments: expected).reversed()
                expected = turned.segments.array
            }
            let actual = b.extracting(after[k].segments).array
            #expect(actual == expected, "subpath \(k)", sourceLocation: sourceLocation)
        }
    }

    /// Reorients for even-odd, expecting the same fill, and the same
    /// segments unless `crossing`.
    @discardableResult
    func check(
        _ original: borrowing BezierPath,
        crossing: Bool = false,
        sourceLocation: SourceLocation = #_sourceLocation
    ) -> Reorientation {
        let result = original.reorientation(fillRule: .evenOdd)
        expectSameFill(original, result.path, sourceLocation: sourceLocation)
        if !crossing { expectSameSegments(original, result, sourceLocation: sourceLocation) }
        return result
    }

    func rings(
        _ count: Int,
        cx: Double = 50,
        cy: Double = 50,
        step: Double = 4,
        clockwise: (Int) -> Bool = { _ in true }
    ) -> String {
        (0..<count).map { Shapes.circle(cx: cx, cy: cy, r: step * Double(count - $0), clockwise: clockwise($0)) }
            .joined(separator: " ")
    }

    /// The kind of each segment, as M, L, Q, C or Z.
    func kinds(_ path: borrowing BezierPath) -> String {
        path.segments.array.map { segment in
            switch segment {
            case .move: "M"
            case .line: "L"
            case .quadCurve: "Q"
            case .curve: "C"
            case .close: "Z"
            }
        }.joined()
    }

    // MARK: Reversing

    /// The subpath's kinds reversed: its move first, its close last.
    func reversedKinds(_ kinds: String) -> String {
        let closed = kinds.hasSuffix("Z")
        let body = kinds.dropFirst().dropLast(closed ? 1 : 0)
        return "M" + String(body.reversed()) + (closed ? "Z" : "")
    }

    @Test(arguments: [
        // First a line, ending on its start: Z draws nothing.
        "M8 6 L32 6 L32 6 L8 6 Z",
        // First a line, ending elsewhere: Z draws a line.
        "M8 8 L32 8 L32 32 L8 32 Z",
        // First a curve, ending elsewhere: Z draws a line.
        "M0 0 C10 -10 20 -10 30 0 C30 10 20 20 10 20 Z",
        // First a curve, ending on its start.
        "M0 0 C10 -10 20 -10 30 0 C30 10 20 20 0 0 Z",
        // A quadratic first, a line last back to the start.
        "M0 0 Q15 -10 30 0 L30 20 L0 0 Z",
        // Open, first a line, ending on its start.
        "M0 0 L10 0 L10 10 L0 0",
    ])
    func reversingKeepsEverySegment(_ data: String) {
        let original = path(data)
        let reversed = original.reversed()
        #expect(kinds(reversed) == reversedKinds(kinds(original)))
        // It runs from its last point, back to its start.
        let points = original.segments.array.compactMap { segment -> Point? in
            switch segment {
            case let .move(to: p), let .line(to: p), let .quadCurve(to: p, _), let .curve(to: p, _, _): p
            case .close: nil
            }
        }
        #expect(reversed.segments.array.first == .move(to: points.last!))
        #expect(kinds(reversed.reversed()) == kinds(original))
        #expect(reversed.reversed().segments.array == original.segments.array)
    }

    @Test(arguments: [
        "M8 8 L32 8 L32 32 L8 32 L8 8 Z", "M8 8 L32 8 L32 32 L8 32 Z", "M8 8 C20 0 30 0 32 8 C30 20 20 30 8 32 Z",
        "M8 8 C20 0 30 0 32 8 C30 20 20 30 8 8 Z",
    ])
    func reorientingKeepsEverySegment(_ hole: String) {
        // The hole, drawn the same way as the square around it, is turned.
        let original = path("M0 0 L40 0 L40 40 L0 40 Z", hole)
        let result = check(original)
        #expect(result.reversedSubpaths == [1])
        let reversedHole = BezierPath(
            segments: result.path.segments.extracting(result.path.subpathIndex[1].segments).array
        )
        #expect(kinds(reversedHole) == reversedKinds(kinds(path(hole))))
    }

    // MARK: Nesting

    @Test func ringsWindingOneWay() {
        let original = path(rings(6))
        let result = check(original)
        let reversed = result.reversedSubpaths
        #expect(reversed == [1, 3, 5])
        let nesting = original.subpathNesting()
        #expect(nesting?.subpaths.map(\.depth) == [0, 1, 2, 3, 4, 5])
        #expect(nesting?.subpaths.map(\.parent) == [nil, 0, 1, 2, 3, 4])
    }

    @Test func ringsAlreadyAlternating() {
        let original = path(rings(6) { $0 % 2 == 0 })
        let reversed = check(original).reversedSubpaths
        #expect(reversed.isEmpty)
    }

    @Test func ringsWindingAnyWay() {
        var random = SystemRandomNumberGenerator()
        for _ in 0..<10 {
            let ways = (0..<8).map { _ in Bool.random(using: &random) }
            check(path(rings(8) { ways[$0] }))
        }
    }

    @Test func innerSubpathsListedFirst() {
        // Children before parents, and a sibling between.
        let original = path(
            Shapes.circle(cx: 30, cy: 50, r: 5),
            Shapes.circle(cx: 70, cy: 50, r: 8),
            Shapes.circle(cx: 30, cy: 50, r: 10),
            Shapes.rect(x: 0, y: 0, width: 100, height: 100)
        )
        check(original)
        #expect(original.subpathNesting()?.subpaths.map(\.parent) == [2, 3, 3, nil])
    }

    @Test func deepNesting() {
        let squares = (0..<200).map { k -> String in
            let inset = Double(k) * 0.5
            return Shapes.rect(
                x: inset,
                y: inset,
                width: 200 - 2 * inset,
                height: 200 - 2 * inset,
                clockwise: k % 3 == 0
            )
        }
        let original = try! BezierPath(svgPathData: squares.joined(separator: " "))
        check(original)
        #expect(original.subpathNesting()?.subpaths.map(\.depth) == Array(0..<200))
    }

    @Test func thousandsOfSubpaths() {
        // A 20 × 20 grid of rings with holes, each drawn any way.
        var random = SystemRandomNumberGenerator()
        var parts: [String] = []
        for row in 0..<20 {
            for column in 0..<20 {
                let (cx, cy) = (Double(column) * 10 + 5, Double(row) * 10 + 5)
                parts.append(Shapes.circle(cx: cx, cy: cy, r: 4.5, clockwise: Bool.random(using: &random)))
                parts.append(Shapes.circle(cx: cx, cy: cy, r: 2.5, clockwise: Bool.random(using: &random)))
                parts.append(
                    Shapes.rect(x: cx - 1, y: cy - 1, width: 2, height: 2, clockwise: Bool.random(using: &random))
                )
            }
        }
        let original = try! BezierPath(svgPathData: parts.joined(separator: " "))
        let result = original.reorientation()
        expectSameSegments(original, result)
        expectSameFill(original, result.path, steps: 101)
        let depths = original.subpathNesting()?.subpaths.map(\.depth)
        #expect(depths == (0..<400).flatMap { _ in [0, 1, 2] })
    }

    // MARK: Touching and duplicates

    @Test func identicalSubpaths() {
        let square = Shapes.rect(x: 10, y: 10, width: 50, height: 50)
        // Even-odd fills none of two, and all of three.
        let two = check(path(square, square))
        let reversed = two.reversedSubpaths
        #expect(reversed == [1])
        check(path(square, square, square))
        // A copy drawn the other way, and copies around a hole.
        check(path(square, Shapes.rect(x: 10, y: 10, width: 50, height: 50, clockwise: false)))
        check(path(square, square, Shapes.circle(cx: 35, cy: 35, r: 10)))
        let nesting = path(square, square).subpathNesting()
        #expect(nesting?.subpaths.map(\.parent) == [nil, 0])
    }

    @Test func identicalCurves() {
        let circle = Shapes.circle(cx: 30, cy: 30, r: 20)
        check(path(circle, circle))
        check(path(circle, circle, circle, Shapes.circle(cx: 30, cy: 30, r: 10)))
    }

    @Test func touchingAtAVertex() {
        // Squares corner to corner, and a diamond touching the square around it.
        check(path(Shapes.rect(x: 0, y: 0, width: 10, height: 10), Shapes.rect(x: 10, y: 10, width: 10, height: 10)))
        let original = path(
            Shapes.rect(x: 0, y: 0, width: 20, height: 20),
            "M 10 0 L 20 10 L 10 20 L 0 10 Z",
            Shapes.circle(cx: 10, cy: 10, r: 3)
        )
        let reversed = check(original).reversedSubpaths
        #expect(reversed == [1])
        #expect(original.subpathNesting()?.subpaths.map(\.depth) == [0, 1, 2])
    }

    @Test func sharingEdges() {
        // A grid of squares, edge to edge, all one way: even-odd fills them all.
        var parts: [String] = []
        for row in 0..<6 {
            for column in 0..<6 {
                parts.append(
                    Shapes.rect(
                        x: Double(column) * 10,
                        y: Double(row) * 10,
                        width: 10,
                        height: 10,
                        clockwise: (row + column) % 2 == 0
                    )
                )
            }
        }
        let original = try! BezierPath(svgPathData: parts.joined(separator: " "))
        check(original)
        #expect(original.subpathNesting()?.subpaths.allSatisfy { $0.depth == 0 } == true)
    }

    @Test func sharingEveryEdge() {
        // A 3 × 3 grid of squares filling the square around them: the middle
        // one has no point off another's edge.
        var parts = [Shapes.rect(x: 0, y: 0, width: 30, height: 30)]
        for row in 0..<3 {
            for column in 0..<3 {
                parts.append(
                    Shapes.rect(x: Double(column) * 10, y: Double(row) * 10, width: 10, height: 10, clockwise: row != 1)
                )
            }
        }
        let original = try! BezierPath(svgPathData: parts.joined(separator: " "))
        check(original)
        #expect(original.subpathNesting()?.subpaths.map(\.parent) == [nil] + Array(repeating: 0, count: 9))
    }

    @Test func touchingFromInside() {
        // A hole sharing a corner and two edges with the square around it,
        // and one sharing part of an edge.
        let corner = path(Shapes.rect(x: 0, y: 0, width: 20, height: 20), Shapes.rect(x: 0, y: 0, width: 8, height: 8))
        let cornerReversed = check(corner).reversedSubpaths
        #expect(cornerReversed == [1])
        let edge = path(Shapes.rect(x: 0, y: 0, width: 20, height: 20), Shapes.rect(x: 5, y: 0, width: 8, height: 8))
        let edgeReversed = check(edge).reversedSubpaths
        #expect(edgeReversed == [1])
        // A circle inside a square, touching all four sides.
        let inscribed = path(Shapes.rect(x: 0, y: 0, width: 20, height: 20), Shapes.circle(cx: 10, cy: 10, r: 10))
        let inscribedReversed = check(inscribed).reversedSubpaths
        #expect(inscribedReversed == [1])
        #expect(inscribed.subpathNesting()?.subpaths.map(\.parent) == [nil, 0])
    }

    @Test func touchingItself() {
        // A notch whose sides touch at a point, around a hole.
        let original = path(
            "M 0 0 L 20 0 L 20 20 L 12 20 L 10 10 L 8 20 L 0 20 Z",
            Shapes.rect(x: 4, y: 4, width: 4, height: 4)
        )
        check(original)
    }

    // MARK: Degenerate subpaths

    @Test func openSubpaths() {
        let original = path("M 0 0 L 40 0 L 40 40 L 0 40", "M 10 10 L 30 10 L 30 30 L 10 30")
        let reversed = check(original).reversedSubpaths
        #expect(reversed == [1])
    }

    @Test func emptySubpaths() {
        // A line out and back, a point, a lone move and a flat curve, inside a ring.
        let original = path(
            rings(2),
            "M 50 50 L 60 50 L 55 50 Z",
            "M 45 45 L 45 45",
            "M 1 1",
            "M 40 60 C 45 60 50 60 55 60 Z"
        )
        let reversed = check(original).reversedSubpaths
        #expect(reversed == [1])
        let nesting = original.subpathNesting()
        #expect(nesting?.subpaths.map(\.isEmpty) == [false, false, true, true, true, true])
    }

    @Test func roundedThroughFloat() {
        // Rings whose radii differ by a few Float steps, and squares whose
        // shared edges land a Float rounding apart.
        func rounded(_ x: Double) -> Double { Double(Float(x)) }
        var parts: [String] = []
        for k in 0..<5 {
            let r = 10 + Double(k) * 1e-5
            parts.append(Shapes.circle(cx: rounded(0.1 * 3), cy: rounded(0.7 * 3), r: rounded(r)))
        }
        for k in 0..<5 {
            let x = rounded(20 + Double(k) * 0.1 * 3)
            parts.append(Shapes.rect(x: x, y: rounded(1.1), width: rounded(0.1 * 3), height: rounded(2.3)))
        }
        let original = try! BezierPath(svgPathData: parts.joined(separator: " "))
        check(original)
    }

    // MARK: Crossing

    @Test func crossingItself() {
        // A pentagram: even-odd leaves the middle empty, which reversing
        // can't, so it's normalized.
        let star = path(Shapes.star(cx: 50, cy: 50, r: 40, points: 5, step: 2))
        let normalized = check(star, crossing: true).isNormalized
        #expect(normalized)
        #expect(star.subpathNesting() == nil)
    }

    @Test func crossingSubpaths() {
        // Three discs overlapping, each pair and all three.
        let venn = path(
            Shapes.circle(cx: 40, cy: 40, r: 20),
            Shapes.circle(cx: 60, cy: 40, r: 20),
            Shapes.circle(cx: 50, cy: 58, r: 20)
        )
        let normalized = check(venn, crossing: true).isNormalized
        #expect(normalized)
        #expect(venn.subpathNesting() == nil)
        // Two overlapping: still filled the same, reversed or redrawn.
        check(path(Shapes.circle(cx: 40, cy: 40, r: 20), Shapes.circle(cx: 60, cy: 40, r: 20)), crossing: true)
        #expect(
            path(Shapes.circle(cx: 40, cy: 40, r: 20), Shapes.circle(cx: 60, cy: 40, r: 20)).subpathNesting() == nil
        )
    }

    // MARK: Other rules

    @Test func nonZeroIsKept() {
        let original = path(rings(3))
        let result = original.reorientation(fillRule: .nonZero)
        let normalized = result.isNormalized
        let same = result.path == original
        #expect(!normalized)
        #expect(same)
    }

    @Test func positiveFill() {
        // Counter-clockwise outer ring, as drawn (y up), and holes either way.
        let fine = path(rings(4) { $0 != 0 })
        let kept = fine.reorientation(fillRule: .positive)
        expectSameFill(fine, kept.path, rule: .positive)
        // An outer ring winding the wrong way fills nothing, which only
        // normalizing can say.
        let wrong = path(rings(2) { $0 == 0 })
        let result = wrong.reorientation(fillRule: .positive)
        expectSameFill(wrong, result.path, rule: .positive)
    }
}
