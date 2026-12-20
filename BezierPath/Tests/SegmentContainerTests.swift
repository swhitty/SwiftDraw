//
//  SegmentContainerTests.swift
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

//  The path algorithms run on any container that stores segments
//  contiguously, and give what they give on a `BezierPath`.

@testable import SwiftDrawBezierPath
import Testing

struct SegmentContainerTests {

    private var shape: BezierPath {
        try! BezierPath(
            svgPathData: [
                Shapes.rect(x: 0, y: 0, width: 100, height: 100),
                Shapes.rect(x: 20, y: 20, width: 60, height: 60),
                Shapes.circle(cx: 50, cy: 50, r: 15),
                "M 120 10 C 150 -20 180 40 210 10",
            ].joined(separator: " ")
        )
    }

    private var other: BezierPath { try! BezierPath(svgPathData: Shapes.circle(cx: 100, cy: 50, r: 30)) }

    /// What each algorithm gives on `container`, to compare across containers.
    private func results(_ container: borrowing some SegmentContainer & ~Copyable) -> [String] {
        let probe = Point(x: 10, y: 10)
        let otherSegments = other.segments.array
        let reoriented = container.reorientation()
        return [
            "\(container.bounds)",
            "\(container.contains(probe, fillRule: .evenOdd)) \(container.windingNumber(at: probe))",
            "\(container.length())",
            "\(container.flattened().segments.array)",
            "\(container.applying(.scale(x: 2, y: 3)).segments.array)",
            "\(container.strokeOutline(width: 4).segments.array)",
            "\(container.union(other).segments.array)",
            "\(container.subtracting(otherSegments).segments.array)",
            "\(container.normalized(fillRule: .evenOdd).segments.array)",
            "\(container.intersections(with: other).count) \(container.selfIntersections().count)",
            "\(reoriented.path.segments.array) \(reoriented.reversedSubpaths)",
            "\(container.subpathNesting().map(\.subpaths.count) ?? -1)",
            "\(container.subpaths.count) \(container.subpathIndex.count)",
            "\(BezierPath(copying: container).segments.array)",
        ]
    }

    @Test func containersMatchBezierPath() {
        let expected = results(shape)
        let array = shape.segments.array
        #expect(results(array) == expected)
        #expect(results(ContiguousArray(array)) == expected)
        #expect(results(array[...]) == expected)
        #expect(results(UniqueArray(copying: array)) == expected)
    }

    @Test func sliceOfAPath() {
        // A slice reads only its own segments: here the first subpath.
        let array = shape.segments.array
        let first = array[0..<5]
        #expect(first.subpathIndex.count == 1)
        #expect(first.bounds == Rect(min: .zero, max: Point(x: 100, y: 100)))
    }

    @Test func mixedOperands() {
        let array = shape.segments.array
        let a = shape.union(other).segments.array
        let b = array.union(other.segments.array).segments.array
        #expect(a == b)
        #expect(array.contains(other) == shape.contains(other))
    }

    @Test func arrayKeepsItsOwnMembers() {
        // Array's own members still win where names meet.
        let array = shape.segments.array
        let reversed: ReversedCollection<[BezierPath.Segment]> = array.reversed()
        #expect(reversed.first == array.last)
        #expect(array.contains(.close))
        #expect(array.count == shape.count)
    }
}
