//
//  BezierPathTests.swift
//  swift-bezier-path
//
//  Created by Simon Whitty on 7/8/22.
//  Copyright 2022 Simon Whitty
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

struct BezierPathTests {

    private let square: [BezierPath.Segment] = [
        .move(to: Point(0, 0)),
        .line(to: Point(10, 0)),
        .line(to: Point(10, 10)),
        .curve(to: Point(0, 10), control1: Point(7, 14), control2: Point(3, 14)),
        .close,
    ]

    @Test
    func iteratesSegmentsInOrder() {
        let path = BezierPath(segments: square)
        var visited: [BezierPath.Segment] = []
        for segment in path.segmentArray {
            visited.append(segment)
        }
        #expect(visited == square)
        // Values are read first: #expect can't capture a ~Copyable subject.
        let (count, underestimated) = (path.count, path.underestimatedCount)
        #expect(count == square.count)
        #expect(underestimated == square.count)
    }

    @Test
    func segmentsSpanMatchesAppends() {
        var path = BezierPath(capacity: 4)
        path.move(to: Point(1, 2))
        path.line(to: Point(3, 4))
        path.curve(to: Point(5, 6), control1: Point(7, 8), control2: Point(9, 10))
        path.close()

        let expected: [BezierPath.Segment] = [
            .move(to: Point(1, 2)),
            .line(to: Point(3, 4)),
            .curve(to: Point(5, 6), control1: Point(7, 8), control2: Point(9, 10)),
            .close,
        ]
        #expect(path.segments.array == expected)
    }

    @Test
    func copyIsIndependent() {
        var original = BezierPath(segments: square)
        let copy = original.copy()
        let equalBefore = original == copy
        #expect(equalBefore)

        original.line(to: Point(99, 99))
        let equalAfter = original == copy
        #expect(!equalAfter)
        let (copyCount, originalCount) = (copy.count, original.count)
        #expect(copyCount == square.count)
        #expect(originalCount == square.count + 1)
    }

    @Test
    func emptyPath() {
        let path = BezierPath()
        let isEmpty = path.isEmpty
        #expect(isEmpty)
        var visited = 0
        for _ in path.segmentArray { visited += 1 }
        #expect(visited == 0)
    }
}
