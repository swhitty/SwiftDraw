//
//  ReorientWeightsTests.swift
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

//  Paths drawn alike, as the weights of one SF Symbol are, reoriented
//  together: the same subpaths reversed in every one wherever that keeps
//  every fill, so the results still interpolate command for command.

@testable import SwiftDrawBezierPath
import Testing

struct ReorientWeightsTests {

    private let checks = ReorientTests()

    private func path(_ data: String...) -> BezierPath {
        try! BezierPath(svgPathData: data.joined(separator: " "))
    }

    /// The weights as given, reoriented together; each result checked for
    /// its fill, and where matched, for its segments.
    @discardableResult
    private func reorient(
        _ weights: [String],
        fillRule: BezierPath.FillRule = .evenOdd,
        sourceLocation: SourceLocation = #_sourceLocation
    ) -> (isMatched: Bool, reversed: [[Int]], normalized: [Bool]) {
        var paths = UniqueArray<BezierPath>()
        for data in weights { paths.append(path(data)) }
        let matched = BezierPath.reorientation(of: paths, fillRule: fillRule)
        var reversed: [[Int]] = []
        var normalized: [Bool] = []
        // Weights drawn command for command alike still are, once matched.
        if matched.isMatched, paths.indices.allSatisfy({ checks.kinds(paths[$0]) == checks.kinds(paths[0]) }) {
            for i in paths.indices {
                #expect(
                    checks.kinds(matched.results[i].path) == checks.kinds(matched.results[0].path),
                    "weight \(i)",
                    sourceLocation: sourceLocation
                )
            }
        }
        for i in paths.indices {
            checks.expectSameFill(paths[i], matched.results[i].path, rule: fillRule, sourceLocation: sourceLocation)
            if matched.isMatched {
                checks.expectSameSegments(paths[i], matched.results[i], sourceLocation: sourceLocation)
            }
            reversed.append(matched.results[i].reversedSubpaths)
            normalized.append(matched.results[i].isNormalized)
        }
        return (matched.isMatched, reversed, normalized)
    }

    /// A square ring with a hole and a dot in it, all drawn one way, at
    /// stroke width `w`.
    private func ring(_ w: Double, hole: Bool = true) -> String {
        [
            Shapes.rect(x: 0, y: 0, width: 100, height: 100),
            hole
                ? Shapes.rect(x: w, y: w, width: 100 - 2 * w, height: 100 - 2 * w)
                : "M \(w) 50 L \(100 - w) 50 L \(w) 50 Z",
            Shapes.circle(cx: 50, cy: 50, r: 10),
        ].joined(separator: " ")
    }

    @Test func weightsDrawnAlike() {
        let result = reorient([ring(5), ring(15), ring(30)])
        #expect(result.isMatched)
        #expect(result.reversed == [[1], [1], [1]])
    }

    @Test func holeEndingOnItsStartAtOneWeight() {
        // A ring holding a dot: at the heaviest weight the hole closes up
        // to a line that ends on its start. Reversed, it must keep all its
        // segments, as the hole at the other weights does.
        let weights = [
            "M0 0 L40 0 L40 40 L0 40 Z M8 8 L32 8 L32 32 L8 32 Z M16 16 L24 16 L24 24 L16 24 Z",
            "M0 0 L40 0 L40 40 L0 40 Z M4 4 L36 4 L36 36 L4 36 Z M16 16 L24 16 L24 24 L16 24 Z",
            "M0 0 L40 0 L40 40 L0 40 Z M8 6 L32 6 L32 6 L8 6 Z M16 16 L24 16 L24 24 L16 24 Z",
        ]
        let result = reorient(weights)
        #expect(result.isMatched)
        #expect(result.reversed == [[1, 2], [1, 2], [1, 2]])
        var paths = UniqueArray<BezierPath>()
        for data in weights { paths.append(path(data)) }
        let matched = BezierPath.reorientation(of: paths, fillRule: .evenOdd)
        for i in paths.indices {
            #expect(checks.kinds(matched.results[i].path) == "MLLLZMLLLZMLLLZ", "weight \(i)")
        }
    }

    @Test func holeClosedAtOneWeight() {
        // At the heaviest weight the hole is a line, so the dot lies on the
        // fill and even-odd cuts it out: alone, the dot turns there and the
        // hole doesn't; at the other weights, the reverse. Turning both
        // keeps every fill, and the line encloses nothing either way.
        #expect(path(ring(5)).reorientation().reversedSubpaths == [1])
        #expect(path(ring(45, hole: false)).reorientation().reversedSubpaths == [2])
        let result = reorient([ring(5), ring(20), ring(45, hole: false)])
        #expect(result.isMatched)
        #expect(result.reversed == [[1, 2], [1, 2], [1, 2]])
    }

    @Test func holeTouchingAtOneWeight() {
        // At the heaviest weight the dot touches the hole's edge.
        let weights = [5.0, 15, 40].map { w in
            [
                Shapes.rect(x: 0, y: 0, width: 100, height: 100),
                Shapes.rect(x: w, y: w, width: 100 - 2 * w, height: 100 - 2 * w),
                Shapes.circle(cx: 50, cy: 50, r: 10),
            ].joined(separator: " ")
        }
        let result = reorient(weights)
        #expect(result.isMatched)
        #expect(result.reversed == [[1], [1], [1]])
    }

    @Test func crossingAtOneWeightThatReversingKeeps() {
        // A notch that pokes out of the square at the heaviest weight, drawn
        // the same way as the square. Reversed, nonzero fills as even-odd
        // does at every weight, crossing or not.
        let weights = [20.0, 40, 70].map { h in
            [Shapes.rect(x: 0, y: 0, width: 100, height: 60), Shapes.rect(x: 40, y: 10, width: 20, height: h)].joined(
                separator: " "
            )
        }
        let result = reorient(weights)
        #expect(result.isMatched)
        #expect(result.reversed == [[1], [1], [1]])
    }

    @Test func crossingAlreadyWoundRight() {
        // As above, the notch drawn against the square: nothing turns.
        let weights = [20.0, 40, 70].map { h in
            [
                Shapes.rect(x: 0, y: 0, width: 100, height: 60),
                Shapes.rect(x: 40, y: 10, width: 20, height: h, clockwise: false),
            ].joined(separator: " ")
        }
        let result = reorient(weights)
        #expect(result.isMatched)
        #expect(result.reversed == [[], [], []])
    }

    @Test func crossingThatOnlyRedrawingKeeps() {
        // Two discs, apart at the lightest weight, overlapping at the
        // heaviest: even-odd empties the overlap, which here no reversal
        // tried keeps, so each weight goes its own way.
        let weights = [10.0, 20, 30].map { r in
            [Shapes.circle(cx: 30, cy: 50, r: r), Shapes.circle(cx: 70, cy: 50, r: r)].joined(separator: " ")
        }
        let result = reorient(weights)
        #expect(!result.isMatched)
        #expect(result.normalized == [false, false, true])
    }

    @Test func directionChangesAtOneWeight() {
        // The hole runs the other way at one weight: no one choice keeps
        // every fill.
        let weights = [
            [Shapes.rect(x: 0, y: 0, width: 100, height: 100), Shapes.rect(x: 10, y: 10, width: 80, height: 80)],
            [
                Shapes.rect(x: 0, y: 0, width: 100, height: 100),
                Shapes.rect(x: 20, y: 20, width: 60, height: 60, clockwise: false),
            ],
        ].map { $0.joined(separator: " ") }
        let result = reorient(weights)
        #expect(!result.isMatched)
        #expect(result.reversed == [[1], []])
    }

    @Test func differentSubpathCounts() {
        let result = reorient([ring(5), Shapes.rect(x: 0, y: 0, width: 100, height: 100)])
        #expect(!result.isMatched)
    }

    @Test func nonZeroIsKept() {
        let result = reorient([ring(5), ring(15)], fillRule: .nonZero)
        #expect(result.isMatched)
        #expect(result.reversed == [[], []])
    }

    @Test func onePathOrNone() {
        #expect(reorient([ring(5)]).isMatched)
        let none = BezierPath.reorientation(of: UniqueArray<BezierPath>())
        #expect(none.isMatched && none.results.count == 0)
    }

    // MARK: One path

    @Test func positiveFillWithTouchingHole() {
        // A hole touching its square's edge from inside, under the positive
        // rule: kept as drawn, where before it was redrawn.
        for holeClockwise in [false, true] {
            let original = path(
                Shapes.rect(x: 0, y: 0, width: 100, height: 100),
                Shapes.rect(x: 0, y: 20, width: 40, height: 40, clockwise: holeClockwise)
            )
            let result = original.reorientation(fillRule: .positive)
            checks.expectSameFill(original, result.path, rule: .positive)
            let normalized = result.isNormalized
            #expect(!normalized)
        }
    }

    @Test func crossingSubpathsAlreadyWoundRight() {
        // Two squares overlapping, drawn against each other: nonzero leaves
        // the overlap empty, as even-odd does, so nothing is redrawn.
        let original = path(
            Shapes.rect(x: 0, y: 0, width: 30, height: 30),
            Shapes.rect(x: 10, y: 10, width: 30, height: 30, clockwise: false)
        )
        let result = checks.check(original, crossing: true)
        let normalized = result.isNormalized
        #expect(!normalized)
        #expect(result.reversedSubpaths.isEmpty)
        let same = result.path == original
        #expect(same)
    }
}
