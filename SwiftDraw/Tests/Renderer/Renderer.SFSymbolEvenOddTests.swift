//
//  Renderer.SFSymbolEvenOddTests.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 20/12/26.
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

#if canImport(CoreGraphics)
import CoreGraphics
#endif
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

    // hit testing needs CoreGraphics
    #if canImport(CoreGraphics)
    @Test(arguments: nestedPaths)
    func nonZeroFillsWhatEvenOddFills(data: String) throws {
        let original = try makePath(data)
        let result = SFSymbolRenderer.makeSymbolFill(original, rule: .evenodd, ctm: .identity)

        let provider = CGProvider()
        let evenOdd = provider.createPath(from: .path(original))
        let nonZero = provider.createPath(from: .path(result))
        let points = grid(around: original.bounds).map(provider.createPoint)
        let wrong = points.count { evenOdd.contains($0, using: .evenOdd) != nonZero.contains($0, using: .winding) }
        #expect(wrong == 0, "\(wrong) of \(points.count) points filled differently")
    }
    #endif

    @Test(arguments: nestedPaths)
    func commandsAreKeptApartFromReversedSubpaths(data: String) throws {
        let original = try makePath(data)
        let result = original.nonZeroReorientation()

        let inputSubpaths = original.segments.subpathRanges
        let outputSubpaths = result.path.segments.subpathRanges
        try #require(inputSubpaths.count == outputSubpaths.count)

        for (before, after) in zip(inputSubpaths, outputSubpaths) {
            let drawn = Array(original.segments[before.range])
            let redrawn = Array(result.path.segments[after.range])
            if result.reversedSubpaths.contains(before.range) {
                // the same segments the other way round, from a move of their own
                #expect(redrawn.count { !$0.isMove } == drawn.count { !$0.isMove })
                let area = ([.move(to: before.start)] + drawn).signedArea
                let reversedArea = ([.move(to: after.start)] + redrawn).signedArea
                #expect(reversedArea.isApproximately(-area, tolerance: 1e-6 * max(1, abs(area))))
                #expect(area != 0)
            } else {
                #expect(redrawn == drawn)
            }
        }
    }

    @Test func holesAreTurnedRound() throws {
        let path = try makePath("M0 0H30V30H0Z M5 5H25V25H5Z M10 10H20V20H10Z")
        let result = path.nonZeroReorientation()
        #expect(result.reversedSubpaths == [5..<10])
        #expect(Array(result.path.segments[0..<5]) == Array(path.segments[0..<5]))
        #expect(Array(result.path.segments[10...]) == Array(path.segments[10...]))
    }

    // the outline encloses subpaths already nested in others, so they move inside it
    @Test func holesAreTurnedRoundWhenTheOutlineComesLast() throws {
        let path = try makePath(Self.nestedPaths.last!)
        #expect(path.nonZeroReorientation().reversedSubpaths == [10..<15, 15..<20])
    }

    @Test func nonZeroPathsAreUnchanged() throws {
        let path = try makePath("M0 0H30V30H0Z M5 5H25V25H5Z")
        #expect(SFSymbolRenderer.makeSymbolFill(path, rule: .nonzero, ctm: .identity) == path)
    }

    // the order subpaths are drawn in is kept, so the weights of a symbol still match
    @Test func subpathsKeepTheirOrder() throws {
        let path = try makePath(Self.nestedPaths.last!)
        let result = path.makeNonZero()
        #expect(result.segments.subpathRanges.map(\.range) == path.segments.subpathRanges.map(\.range))
        #expect(result.segments.first == path.segments.first)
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
