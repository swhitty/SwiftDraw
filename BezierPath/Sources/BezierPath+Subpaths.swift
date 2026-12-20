//
//  BezierPath+Subpaths.swift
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

//  Each subpath's place in the path and the box around its points, found in
//  one pass. Boolean operations use it to hand a subpath that touches no
//  other straight to the result; an editor can keep it to pass over whole
//  subpaths when hit testing.
//
//  It isn't kept up to date as the path is built: that doubled the cost of
//  appending a segment, which building, transforming and flattening a path
//  all pay.

package extension SegmentContainer where Self: ~Copyable {

    /// Where each subpath lies and a box around it, in path order, without
    /// copying the subpaths out as `subpaths` does. A subpath starts at each
    /// move, and at a drawing segment that follows a close without a move,
    /// which starts where the closed subpath did.
    var subpathIndex: [BezierPath.Subpath] {
        var result: [BezierPath.Subpath] = []
        forEachSubpath { range, box, _ in
            result.append(
                BezierPath.Subpath(
                    segments: range,
                    controlBounds: Rect(min: Point(x: box.minX, y: box.minY), max: Point(x: box.maxX, y: box.maxY))
                )
            )
        }
        return result
    }
}

package extension BezierPath {

    /// One subpath: where it lies in `segments`, and a box around it.
    struct Subpath: Equatable, Sendable {
        /// Where the subpath lies in `segments`.
        package var segments: Range<Int>
        /// The box around the subpath's points, control points included,
        /// and so around the whole subpath. Tight for lines, but may reach
        /// further than a curve does; `bounds` is tight.
        package var controlBounds: Rect
    }
}

extension SegmentContainer where Self: ~Copyable {

    /// Calls `body` with each subpath's segments, the box around its points
    /// and whether its first segment is a move.
    func forEachSubpath(_ body: (Range<Int>, CurveTable.Box, Bool) -> Void) {
        let segments = self.segments
        var openStart = -1
        var box = CurveTable.Box(Point.zero)
        var startPoint = Point.zero
        var closed = false
        var moved = false

        @inline(__always)
        func begin(at index: Int, _ point: Point, move: Bool) {
            if openStart >= 0 { body(openStart..<index, box, moved) }
            openStart = index
            box = CurveTable.Box(point)
            closed = false
            moved = move
        }

        for index in segments.indices {
            switch segments[index] {
            case let .move(to: p):
                begin(at: index, p, move: true)
                startPoint = p
            case let .line(to: p):
                if openStart < 0 || closed { begin(at: index, startPoint, move: false) }
                box.include(p)
            case let .quadCurve(to: p, control: c):
                if openStart < 0 || closed { begin(at: index, startPoint, move: false) }
                box.include(c)
                box.include(p)
            case let .curve(to: p, control1: c1, control2: c2):
                if openStart < 0 || closed { begin(at: index, startPoint, move: false) }
                box.include(c1)
                box.include(c2)
                box.include(p)
            case .close:
                if openStart < 0 || closed { begin(at: index, startPoint, move: false) }
                closed = true
            }
        }
        if openStart >= 0 { body(openStart..<segments.count, box, moved) }
    }
}
