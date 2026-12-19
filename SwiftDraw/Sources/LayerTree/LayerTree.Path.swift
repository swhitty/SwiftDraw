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

extension LayerTree {
    final class Path: Hashable {
        var segments: [Segment]

        init(_ segments: [Segment] = []) {
            self.segments = segments
        }

        enum Segment: Hashable {
            case move(to: Point)
            case line(to: Point)
            case cubic(to: Point, control1: Point, control2: Point)
            case close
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
            segments.append(.move(to: point))
        }

        func line(to point: LayerTree.Point) {
            segments.append(.line(to: point))
        }

        func curve(
            to point: LayerTree.Point,
            control1: LayerTree.Point,
            control2: LayerTree.Point
        ) {
            segments.append(.cubic(to: point, control1: control1, control2: control2))
        }

        func close() {
            segments.append(.close)
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(segments)
        }

        static func == (lhs: LayerTree.Path, rhs: LayerTree.Path) -> Bool {
            return lhs.segments == rhs.segments
        }
    }
}

extension LayerTree.Path {

    var bounds: LayerTree.Rect {
        var finder = BoundsFinder()
        return finder.makeBounds(for: segments)
    }

    var endpoints: (start: LayerTree.Point, end: LayerTree.Point) {
        var finder = BoundsFinder()
        return finder.makeEndpoints(for: segments)
    }

    var location: LayerTree.Point? {
        guard let location = segments.last?.location else {
            return segments.last(where: \.isMove)?.location
        }

        return location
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
        case .cubic(let p, _, _): return p
        case .close: return nil
        }
    }
}

extension LayerTree.Path {

    func applying(matrix: LayerTree.Transform.Matrix) -> LayerTree.Path {
        LayerTree.Path(
            segments.map { $0.applying(matrix: matrix) }
        )
    }
}

extension LayerTree.Path.Segment {

    func applying(matrix: LayerTree.Transform.Matrix) -> Self {
        switch self {
        case .move(let point):
            return .move(to: matrix.transform(point: point))
        case .line(let point):
            return .line(to: matrix.transform(point: point))
        case .cubic(let p, let cp1, let cp2):
            return .cubic(
                to: matrix.transform(point: p),
                control1: matrix.transform(point: cp1),
                control2: matrix.transform(point: cp2)
            )
        case .close:
            return .close
        }
    }
}

extension Sequence where Element == LayerTree.Path.Segment {

    /// The way the segments wind on screen (y down), by the sign of the area their curves enclose: their end
    /// points alone can enclose none, as in a circle of two half circles.
    var direction: LayerTree.Path.Direction {
        signedArea < 0 ? .anticlockwise : .clockwise
    }

    /// The area the segments enclose, each subpath closed with a line: positive where they wind clockwise on
    /// screen (y down), negative the other way, summed over the subpaths. ½∮(x dy − y dx) in closed form, exact for
    /// lines and cubics.
    var signedArea: Double {
        func c(_ a: LayerTree.Point, _ b: LayerTree.Point) -> Double {
            Double(a.x) * Double(b.y) - Double(b.x) * Double(a.y)
        }
        var area = 0.0
        var start = LayerTree.Point.zero
        var current = LayerTree.Point.zero
        for segment in self {
            switch segment {
            case let .move(to: p):
                area += c(current, start) / 2
                start = p
                current = p
            case let .line(to: p):
                area += c(current, p) / 2
                current = p
            case let .cubic(to: p3, control1: p1, control2: p2):
                let p0 = current
                area += 3 / 10 * c(p0, p1) + 3 / 20 * c(p0, p2) + 1 / 20 * c(p0, p3)
                area += 3 / 20 * c(p1, p2) + 3 / 20 * c(p1, p3) + 3 / 10 * c(p2, p3)
                current = p3
            case .close:
                area += c(current, start) / 2
                current = start
            }
        }
        return area + c(current, start) / 2
    }
}

prefix func ! (direction: LayerTree.Path.Direction) -> LayerTree.Path.Direction {
    direction.opposite
}
