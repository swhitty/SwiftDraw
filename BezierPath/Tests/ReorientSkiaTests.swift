//
//  ReorientSkiaTests.swift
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

//  Every case of Skia's tests/PathOpsAsWindingTest.cpp (m144), as checks of
//  `reorientation(fillRule:)`. Where Skia expects something other than the
//  even-odd fill, as for contours that partly overlap, the note says so: ours
//  keeps the fill. Skia's conic circles are drawn here with cubics, and its
//  inputs that come out of Op or Simplify are built with our own booleans.

@testable import SwiftDrawBezierPath
import Testing

struct ReorientSkiaTests {

    private let checks = ReorientTests()

    private func path(_ data: String...) -> BezierPath {
        try! BezierPath(svgPathData: data.joined(separator: " "))
    }

    /// Skia's `ell`, an L of six points.
    private let ell = "M 0 0 L 4 0 L 4 1 L 1 1 L 1 4 L 0 4 Z"

    /// Every subpath turned to wind counter-clockwise (y up): a path whose
    /// even-odd fill is what `laminar` fills under nonzero, but whose own
    /// nonzero fill isn't.
    private func allOneWay(_ laminar: borrowing BezierPath) -> BezierPath {
        let areas = laminar.subpathNesting()!.subpaths.map(\.area)
        let index = laminar.subpathIndex
        let segments = laminar.segments
        var result: [BezierPath.Segment] = []
        for k in index.indices {
            let part = segments.extracting(index[k].segments).array
            if areas[k] < 0 {
                let turned = BezierPath(segments: part).reversed()
                result += turned.segments.array
            } else {
                result += part
            }
        }
        return BezierPath(segments: result)
    }

    // MARK: PathOpsAsWinding

    @Test func windingIsKept() {
        let rect = path(Shapes.rect(x: 1, y: 2, width: 2, height: 2))
        let result = rect.reorientation(fillRule: .nonZero)
        let same = result.path == rect
        #expect(same)
    }

    @Test func emptyPath() {
        let result = BezierPath().reorientation()
        let empty = result.path.segments.count == 0
        let normalized = result.isNormalized
        #expect(empty && !normalized)
    }

    @Test func convex() {
        checks.check(path(Shapes.circle(cx: 5, cy: 5, r: 10)))
    }

    @Test func infinite() {
        // Skia fails; ours returns the path as it is.
        let rect = try! BezierPath(svgPathData: "M 1 2 L 3 2 L 3 1e400 L 1 1e400 Z")
        let result = rect.reorientation()
        let same = result.path == rect
        let normalized = result.isNormalized
        #expect(same && !normalized)
        #expect(rect.subpathNesting() == nil)
    }

    @Test func oneContour() {
        let result = checks.check(path(ell))
        #expect(result.reversedSubpaths.isEmpty)
    }

    @Test func apart() {
        let result = checks.check(path(ell, Shapes.rect(x: 5, y: 2, width: 1, height: 1)))
        #expect(result.reversedSubpaths.isEmpty)
    }

    @Test func apartWithBoxesNested() {
        // The square lies in the L's box, but outside the L.
        let original = path(ell, Shapes.rect(x: 2, y: 2, width: 1, height: 1))
        let result = checks.check(original)
        #expect(result.reversedSubpaths.isEmpty)
        #expect(original.subpathNesting()?.subpaths.map(\.depth) == [0, 0])
    }

    @Test func partlyOverlapping() {
        // Skia returns these unchanged, so nonzero fills where they overlap,
        // which even-odd leaves empty. They cross, so ours normalizes.
        let original = path(Shapes.rect(x: 0, y: 0, width: 3, height: 3), Shapes.rect(x: 1, y: 1, width: 3, height: 3))
        let normalized = checks.check(original, crossing: true).isNormalized
        #expect(normalized)
    }

    @Test(arguments: [false, true], [false, true])
    func squareInSquare(outerFirst: Bool, outerClockwise: Bool) {
        for innerClockwise in [false, true] {
            let outer = Shapes.rect(x: 0, y: 0, width: 3, height: 3, clockwise: outerClockwise)
            let inner = Shapes.rect(x: 1, y: 1, width: 1, height: 1, clockwise: innerClockwise)
            let original = outerFirst ? path(outer, inner) : path(inner, outer)
            let result = checks.check(original)
            // Only an inner square drawn the same way as the outer one turns.
            let expected = outerClockwise == innerClockwise ? [outerFirst ? 1 : 0] : []
            #expect(result.reversedSubpaths == expected)
        }
    }

    enum Squircle: CaseIterable { case line, quad, circle, cubic }

    /// Skia's `build_squircle` on a square, with a circle of cubics for its conics.
    private func squircle(_ kind: Squircle, x: Double, y: Double, size: Double, clockwise: Bool) -> [BezierPath.Segment]
    {
        let (l, t, r, b) = (x, y, x + size, y + size)
        let (cx, cy) = (x + size / 2, y + size / 2)
        let data =
            switch kind {
            case .line: Shapes.rect(x: x, y: y, width: size, height: size)
            case .quad:
                "M \(cx) \(t) Q \(r) \(t) \(r) \(cy) Q \(r) \(b) \(cx) \(b) Q \(l) \(b) \(l) \(cy) Q \(l) \(t) \(cx) \(t) Z"
            case .circle: Shapes.circle(cx: cx, cy: cy, r: size / 2)
            case .cubic:
                "M \(cx) \(t) C \(l + size * 3 / 4) \(t) \(r) \(t + size / 4) \(r) \(cy) "
                    + "C \(r) \(t + size * 3 / 4) \(l + size * 3 / 4) \(b) \(cx) \(b) "
                    + "C \(l + size / 4) \(b) \(l) \(t + size * 3 / 4) \(l) \(cy) "
                    + "C \(l) \(t + size / 4) \(l + size / 4) \(t) \(cx) \(t) Z"
            }
        let drawn = path(data)
        let shape = clockwise ? drawn.copy() : drawn.reversed()
        return shape.segments.array
    }

    @Test(arguments: Squircle.allCases, Squircle.allCases)
    func donuts(outerKind: Squircle, innerKind: Squircle) {
        // Every order and direction: all keep a hole in the middle.
        for outerFirst in [false, true] {
            for outerClockwise in [false, true] {
                for innerClockwise in [false, true] {
                    let outer = squircle(outerKind, x: 0, y: 0, size: 3, clockwise: outerClockwise)
                    let inner = squircle(innerKind, x: 1, y: 1, size: 1, clockwise: innerClockwise)
                    let original = BezierPath(segments: outerFirst ? outer + inner : inner + outer)
                    checks.check(original)
                    let center = original.reoriented().contains(Point(x: 1.5, y: 1.5), fillRule: .nonZero)
                    #expect(!center)
                }
            }
        }
    }

    // MARK: Skia bugs 12040 and 13496

    /// The path of Skia's bug 12040, filled nonzero.
    private let bug12040 = [
        "M 375 -30 C 578 -30 749 176 749 422 C 749 583 666 706 518 765 L 163 611 L 163 579 L 405 684",
        "C 551 609 645 468 645 322 C 645 183 563 82 450 82 C 303 82 179 249 179 446",
        "C 179 579 235 689 341 768 L 327 786 C 165 717 56 536 56 335 C 56 125 192 -30 375 -30 Z",
        "M 214 225 C 333 248 396 311 396 405 L 396 695 L 267 641 L 267 395 C 267 324 249 285 201 254",
        "C 201 254 214 225 214 225 Z",
        "M 682 -106 L 832 12 L 813 33 L 772 0 C 716 29 668 76 628 140 L 527 44 C 575 -26 628 -77 682 -106 Z",
        "M 450 59 L 480 59 L 480 678 L 450 678 C 450 678 450 59 450 59 Z",
        "M 463 374 L 633 459 L 633 490 L 463 406 C 463 406 463 374 463 374 Z",
        "M 463 269 L 667 372 L 667 403 L 463 301 C 463 301 463 269 463 269 Z",
    ].joined(separator: " ")

    /// What Skia's bug tests do: a difference, turned even-odd by winding
    /// every subpath one way, then reoriented. Checked against the input's
    /// even-odd fill and the difference's nonzero fill.
    private func checkDifference(
        _ a: borrowing BezierPath,
        _ b: borrowing BezierPath,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let difference = a.subtracting(b)
        let input = allOneWay(difference)
        let result = checks.check(input, sourceLocation: sourceLocation)
        checks.expectSameFill(difference, result.path, rule: .nonZero, sourceLocation: sourceLocation)
    }

    @Test(arguments: [(-97, 188), (255.68, 71.3392), (478.587, 525.339)])
    func bug12040Holes(cx: Double, cy: Double) {
        checkDifference(path(bug12040), path(Shapes.circle(cx: cx, cy: cy, r: 13.454)))
        // And the path as drawn, read even-odd.
        checks.check(path(bug12040), crossing: true)
    }

    @Test(arguments: [false, true])
    func bug12040Triangles(inCircle: Bool) {
        let shape =
            inCircle
            ? path(Shapes.circle(cx: 250, cy: 250, r: 150)) : path(Shapes.rect(x: 100, y: 100, width: 300, height: 300))
        for moveX in 199...201 {
            for moveY in 299...301 {
                for lineX in 199...201 {
                    for lineY in 199...201 {
                        let triangle = path("M \(moveX) \(moveY) L \(lineX) \(lineY) L 300 300 Z")
                        checkDifference(shape, triangle)
                        // And the two as drawn, read even-odd.
                        checks.check(
                            path(
                                inCircle
                                    ? Shapes.circle(cx: 250, cy: 250, r: 150)
                                    : Shapes.rect(x: 100, y: 100, width: 300, height: 300),
                                "M \(moveX) \(moveY) L \(lineX) \(lineY) L 300 300 Z"
                            )
                        )
                    }
                }
            }
        }
    }

    @Test(arguments: [
        "M5.93 -3.12C5.93 -5.03 4.73 -6.06 3.5 -6.06C2.67 -6.06 1.98 -5.59 1.76 -5.34L1.67 -5.93L0.75 -5.93L0.75 2.23L1.87 2.04L1.87 -0.12C2.12 -0.03 2.62 0.07 3.18 0.07C4.57 0.07 5.93 -1.06 5.93 -3.12ZM4.81 -3.09C4.81 -1.51 4.18 -0.85 3.17 -0.85C2.57 -0.85 2.15 -0.98 1.87 -1.12L1.87 -4.15C2.34 -4.73 2.75 -5.09 3.42 -5.09C4.31 -5.09 4.81 -4.46 4.81 -3.09Z",
        "M4 0L0 0L0 5L4 4ZM3 3L1 3L1 1L3 1Z",
        "M4 0L0 0L0 4L4 4ZM3 3L1 3L1 1L3 1Z",
    ])
    func bug13496(data: String) {
        let original = path(data)
        // Holes already wound against their outlines: nothing turns.
        let result = checks.check(original)
        #expect(result.reversedSubpaths.isEmpty)
        // And as Skia tests it, simplified first.
        let simplified = original.normalized(fillRule: .evenOdd)
        checks.check(allOneWay(simplified))
    }
}
