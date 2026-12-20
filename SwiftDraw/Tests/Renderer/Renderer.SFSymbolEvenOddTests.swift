//
//  Renderer.SFSymbolEvenOddTests.swift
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

import SwiftDrawBezierPath
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct RendererSFSymbolEvenOddTests {

    /// Even-odd paths whose subpaths don't cross, so turning some round keeps every segment.
    static let nestedPaths = [
        // a ring of two circles drawn the same way
        "M12 2a10 10 0 1 0 0 20a10 10 0 1 0 0-20Z M12 6a6 6 0 1 0 0 12a6 6 0 1 0 0-12Z",
        // a circle around an exclamation mark, all drawn the same way
        """
        M12 22C6.47715 22 2 17.5228 2 12C2 6.47715 6.47715 2 12 2C17.5228 2 22 6.47715 22 12C22 17.5228 17.5228 \
        22 12 22Z M12 13C11.4477 13 11 12.5523 11 12V8C11 7.44772 11.4477 7 12 7C12.5523 7 13 7.44772 13 8V12C13 \
        12.5523 12.5523 13 12 13ZM13 17H11V15H13V17Z
        """,
        // three squares, one inside the other
        "M0 0H30V30H0Z M5 5H25V25H5Z M10 10H20V20H10Z",
        // a hole drawn the other way already
        "M0 0H30V30H0Z M5 5V25H25V5Z",
        // a hole sharing an edge with its outline
        "M0 0H20V20H0Z M0 5H10V15H0Z",
        // the same square twice: even-odd fills nothing
        "M0 0H10V10H0Z M0 0H10V10H0Z",
        // open subpaths, closed as filling closes them
        "M0 0H20V20H0 M5 5H15V15H5",
        // a subpath drawn after a close, with no move
        "M0 0H20V20H0Z L8 2 L14 8 Z",
        // circles of two half circles, whose end points enclose no area
        "M2 12C2 -1.333 22 -1.333 22 12C22 25.333 2 25.333 2 12Z M7 12C7 5.333 17 5.333 17 12C17 18.667 7 18.667 7 12Z",
        // a line inside a square encloses nothing, so stays as it is
        "M0 0H20V20H0Z M5 5L15 15",
        // islands in holes in islands, beside one another
        "M0 0H40V20H0Z M2 2H18V18H2Z M5 5H15V15H5Z M22 2H38V18H22Z M25 5H35V15H25Z",
        // the same, with the outline drawn last, so it encloses subpaths already nested in others
        "M5 5H15V15H5Z M25 5H35V15H25Z M2 2H18V18H2Z M22 2H38V18H22Z M0 0H40V20H0Z",
    ]

    /// Even-odd paths whose subpaths cross: reversing a bar across a square still keeps the fill, but no
    /// directions for three squares that all overlap leave each pair's overlap empty and all three's filled.
    static let crossingPaths = [
        "M0 0H20V20H0Z M5 -5H15V25H5Z",
        "M0 0H20V20H0Z M10 0H30V20H10Z M5 10H25V30H5Z",
    ]

    @Test(arguments: nestedPaths)
    func nonZeroFillsWhatEvenOddFills(data: String) throws {
        try expectSameFill(data)
    }

    @Test(arguments: crossingPaths)
    func nonZeroFillsWhatEvenOddFillsWhereSubpathsCross(data: String) throws {
        try expectSameFill(data)
    }

    @Test(arguments: nestedPaths)
    func commandsAreKeptApartFromReversedSubpaths(data: String) throws {
        let original = try makePath(data)
        let result = original.reorientation(rule: .evenodd)
        #expect(!result.isNormalized)

        let inputSubpaths = subpaths(of: original)
        let outputSubpaths = subpaths(of: result.path)
        try #require(inputSubpaths.count == outputSubpaths.count)

        for (before, after) in zip(inputSubpaths, outputSubpaths) {
            let drawn = before.segments
            let redrawn = after.segments
            if result.reversedSubpaths.contains(before.range) {
                // the same curves the other way round; the line a close drew may now be drawn
                #expect(redrawn.count(where: \.isCurve) == drawn.count(where: \.isCurve))
                let area = LayerTree.Path(drawn).path.signedArea
                let reversedArea = LayerTree.Path(redrawn).path.signedArea
                #expect(reversedArea.isApproximately(-area, tolerance: 1e-6 * max(1, abs(area))))
                #expect(area != 0)
            } else {
                #expect(redrawn == drawn)
            }
        }
    }

    @Test func holesAreTurnedRound() throws {
        let path = try makePath("M0 0H30V30H0Z M5 5H25V25H5Z M10 10H20V20H10Z")
        let result = path.reorientation(rule: .evenodd)
        #expect(result.reversedSubpaths == [5..<10])
        #expect(Array(result.path.segments[0..<5]) == Array(path.segments[0..<5]))
        #expect(Array(result.path.segments[10...]) == Array(path.segments[10...]))
    }

    @Test func overlappingSquaresAreRedrawn() throws {
        let result = try makePath(Self.crossingPaths[1]).reorientation(rule: .evenodd)
        #expect(result.isNormalized)
        #expect(result.reversedSubpaths.isEmpty)
    }

    @Test func nonZeroPathsAreUnchanged() throws {
        let path = try makePath("M0 0H30V30H0Z M5 5H25V25H5Z")
        #expect(SFSymbolRenderer.makeSymbolFill(path, rule: .nonzero, ctm: .identity) == path)
        let result = path.reorientation(rule: .nonzero)
        #expect(result.path == path)
        #expect(result.reversedSubpaths.isEmpty)
    }

    // through the whole export: the ring's hole stays empty under the nonzero rule
    @Test func exportedEvenOddRingKeepsItsHole() throws {
        let svg = try DOM.SVG.parse(
            xml: #"""
                <svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">
                <path fill-rule="evenodd" d="M12 2a10 10 0 1 0 0 20a10 10 0 1 0 0-20Z M12 6a6 6 0 1 0 0 12a6 6 0 1 0 0-12Z"/>
                </svg>
                """#
        )
        let paths = try #require(SFSymbolRenderer.getPaths(for: svg))
        let path = try #require(paths.first).path
        let bounds = path.bounds
        // the middle of the hole, and halfway across the ring
        let points = [
            LayerTree.Point(bounds.midX, bounds.midY),
            LayerTree.Point(bounds.minX + bounds.width * 0.1, bounds.midY),
        ]
        #expect(paths.count == 1)
        #expect(path.contains(points, rule: .nonzero) == [false, true])
    }

    /// A ring holding a dot at three weights: at the heaviest the hole closes up to a line ending on its start, so
    /// the dot sits on the fill. Turned one at a time, the dot is reversed there and the hole at the other weights.
    static let weights = [
        "M0 0H40V40H0Z M8 8H32V32H8Z M16 16H24V24H16Z",
        "M0 0H40V40H0Z M4 4H36V36H4Z M16 16H24V24H16Z",
        "M0 0H40V40H0Z M8 6H32V6H8Z M16 16H24V24H16Z",
    ]

    @Test func weightsTurnedOneAtATimeDiffer() throws {
        let reversed = try Self.weights.map { try makePath($0).reorientation(rule: .evenodd).reversedSubpaths }
        #expect(reversed == [[5..<10], [5..<10], [10..<15]])
    }

    @Test func weightsAreTurnedTogether() throws {
        let weights = try Self.weights.map(makePath)
        let result = LayerTree.Path.reorientation(of: weights, rule: .evenodd)
        #expect(result.isMatched)
        #expect(result.isNormalized == [false, false, false])

        for (original, path) in zip(weights, result.paths) {
            try expectSameFill(original, path)
        }
        // the hole and the dot turned round at every weight, the outline kept
        for (original, path) in zip(weights, result.paths) {
            #expect(Array(path.segments[0..<5]) == Array(original.segments[0..<5]))
            #expect(Array(path.segments[5...]) != Array(original.segments[5...]))
        }
        #expect(Set(result.paths.map { $0.segments.map(\.commandType) }).count == 1)
        // the closed-up hole runs back along itself, so it reads the same turned round
        #expect(zip(weights, result.paths).map(turnedSubpaths) == [[1, 2], [1, 2], [2]])
    }

    @Test func exportedWeightsStillInterpolate() throws {
        let svgs = try Self.weights.map { data in
            try DOM.SVG.parse(
                xml: """
                    <svg xmlns="http://www.w3.org/2000/svg" width="40" height="40">
                    <path fill-rule="evenodd" d="\(data)"/>
                    </svg>
                    """
            )
        }
        let variants = SFSymbolRenderer.getVariantPaths(regular: svgs[0], ultralight: svgs[1], black: svgs[2])
        let paths = try [variants.regular, variants.ultralight, variants.black].map { try #require($0) }
        #expect(paths.map(\.count) == [1, 1, 1])
        #expect(SFSymbolRenderer.isInterpolatable(paths, normalizes: false))
        // the same subpaths turned at every weight, so their points still pair up; the closed-up hole runs back
        // along itself, so it reads the same turned round
        let turned = try zip(Self.weights, paths).map { try turnedSubpaths(makePath($0), $1[0].path) }
        #expect(turned == [[1, 2], [1, 2], [2]])
        for (data, path) in zip(Self.weights, paths) {
            try expectSameFill(makePath(data), path[0].path)
        }
    }

    private func expectSameFill(_ data: String) throws {
        let original = try makePath(data)
        try expectSameFill(original, SFSymbolRenderer.makeSymbolFill(original, rule: .evenodd, ctm: .identity))
    }

    private func expectSameFill(_ original: LayerTree.Path, _ result: LayerTree.Path) throws {
        let points = grid(around: original.bounds)
        let evenOdd = original.contains(points, rule: .evenodd)
        let nonZero = result.contains(points, rule: .nonzero)
        let wrong = zip(evenOdd, nonZero).count { $0 != $1 }
        #expect(wrong == 0, "\(wrong) of \(points.count) points filled differently")
    }

    /// Which subpaths of `result` differ from those of `original`, by position.
    private func turnedSubpaths(_ original: LayerTree.Path, _ result: LayerTree.Path) -> [Int] {
        let pairs = zip(subpaths(of: original), subpaths(of: result))
        return pairs.enumerated().compactMap { k, pair in
            pair.0.segments == pair.1.segments ? nil : k
        }
    }

    /// Where each subpath lies, as `BezierPath.subpathIndex` splits them, and its segments after a move to its start.
    private func subpaths(
        of path: LayerTree.Path
    ) -> [(range: Range<Int>, segments: [LayerTree.Path.Segment])] {
        let segments = path.segments
        var start = LayerTree.Point.zero
        return path.path.subpathIndex.map { subpath in
            let range = subpath.segments
            if case let .move(to: p) = segments[range.lowerBound] {
                start = p
            }
            return (range, [.move(to: start)] + segments[range])
        }
    }

    private func makePath(_ data: String) throws -> LayerTree.Path {
        try LayerTree.Builder.createPath(from: XMLParser().parsePath(from: data))
    }

    /// Points across `bounds` and a little beyond, off the grid lines the test paths are drawn on.
    private func grid(around bounds: LayerTree.Rect, count: Int = 41) -> [LayerTree.Point] {
        let width = bounds.width + 2
        let height = bounds.height + 2
        return (0..<count).flatMap { i in
            (0..<count).map { j in
                LayerTree.Point(
                    bounds.minX - 1 + width * (LayerTree.Float(i) + 0.37) / LayerTree.Float(count),
                    bounds.minY - 1 + height * (LayerTree.Float(j) + 0.61) / LayerTree.Float(count)
                )
            }
        }
    }
}
private extension LayerTree.Path.Segment {
    var isCurve: Bool {
        if case .curve = self { true } else { false }
    }
}

private extension LayerTree.Path.Segment {
    var commandType: String {
        switch self {
        case .move: "M"
        case .line: "L"
        case .quadCurve: "Q"
        case .curve: "C"
        case .close: "Z"
        }
    }
}
