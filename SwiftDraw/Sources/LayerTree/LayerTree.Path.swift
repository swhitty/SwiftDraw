//
//  LayerTree.Path.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 3/6/17.
//  Copyright 2020 WhileLoop Pty Ltd. All rights reserved.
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

extension LayerTree {

    /// A path, held as a `BezierPath` so the path operations work on it directly.
    final class Path: Hashable {
        typealias Segment = BezierPath.Segment

        var path: BezierPath

        init(_ path: consuming BezierPath) {
            self.path = path
        }

        init(_ segments: [Segment] = []) {
            self.path = BezierPath(segments: segments)
        }

        /// The segments, copied into an array.
        var segments: [Segment] {
            get { Self.segments(of: path) }
            set { path = BezierPath(segments: newValue) }
        }

        var isEmpty: Bool {
            path.isEmpty
        }

        enum Direction {
            case clockwise
            case anticlockwise

            var opposite: Self {
                switch self {
                case .clockwise:
                    return .anticlockwise
                case .anticlockwise:
                    return .clockwise
                }
            }
        }

        func move(to point: LayerTree.Point) {
            path.move(to: point)
        }

        func line(to point: LayerTree.Point) {
            path.line(to: point)
        }

        func curve(
            to point: LayerTree.Point,
            control1: LayerTree.Point,
            control2: LayerTree.Point
        ) {
            path.curve(to: point, control1: control1, control2: control2)
        }

        func close() {
            path.close()
        }

        func hash(into hasher: inout Hasher) {
            Self.hash(path, into: &hasher)
        }

        // A class's stored path can only be borrowed for the length of a call, so its segments are read in these.

        static func segments(of path: borrowing BezierPath) -> [Segment] {
            Array(copying: path.segments)
        }

        static func hash(_ path: borrowing BezierPath, into hasher: inout Hasher) {
            let span = path.segments
            hasher.combine(span.count)
            for i in span.indices {
                span[i].hash(into: &hasher)
            }
        }

        static func == (lhs: LayerTree.Path, rhs: LayerTree.Path) -> Bool {
            lhs.path == rhs.path
        }
    }
}

extension LayerTree.Path {

    var bounds: LayerTree.Rect {
        let bounds = path.bounds
        return LayerTree.Rect(
            x: bounds.min.x,
            y: bounds.min.y,
            width: bounds.max.x - bounds.min.x,
            height: bounds.max.y - bounds.min.y
        )
    }

    var location: LayerTree.Point? {
        Self.location(of: path)
    }

    /// The end of the last segment, or after a close the start of its subpath.
    static func location(of path: borrowing BezierPath) -> LayerTree.Point? {
        let span = path.segments
        guard span.count > 0 else { return nil }
        if let location = span[span.count - 1].location {
            return location
        }
        var i = span.count - 2
        while i >= 0 {
            if case let .move(to: p) = span[i] {
                return p
            }
            i -= 1
        }
        return nil
    }
}

extension LayerTree.Path.Segment {

    var isClose: Bool {
        guard case .close = self else {
            return false
        }
        return true
    }

    var isMove: Bool {
        guard case .move = self else {
            return false
        }
        return true
    }

    var location: LayerTree.Point? {
        switch self {
        case .move(to: let p): return p
        case .line(let p): return p
        case .quadCurve(let p, _): return p
        case .curve(let p, _, _): return p
        case .close: return nil
        }
    }

    func hash(into hasher: inout Hasher) {
        switch self {
        case let .move(to: p):
            hasher.combine(0)
            hasher.combine(p)
        case let .line(to: p):
            hasher.combine(1)
            hasher.combine(p)
        case let .quadCurve(to: p, control: c):
            hasher.combine(2)
            hasher.combine(p)
            hasher.combine(c)
        case let .curve(to: p, control1: c1, control2: c2):
            hasher.combine(3)
            hasher.combine(p)
            hasher.combine(c1)
            hasher.combine(c2)
        case .close:
            hasher.combine(4)
        }
    }
}

extension LayerTree.Path {

    func applying(matrix: LayerTree.Transform.Matrix) -> LayerTree.Path {
        LayerTree.Path(path.applying(AffineTransform(matrix)))
    }
}

extension AffineTransform {

    init(_ matrix: LayerTree.Transform.Matrix) {
        self.init(a: matrix.a, b: matrix.b, c: matrix.c, d: matrix.d, tx: matrix.tx, ty: matrix.ty)
    }
}

prefix func ! (direction: LayerTree.Path.Direction) -> LayerTree.Path.Direction {
    direction.opposite
}
