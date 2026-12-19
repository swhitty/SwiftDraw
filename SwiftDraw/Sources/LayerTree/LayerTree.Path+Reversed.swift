//
//  LayerTreet.Path+Reversed.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 21/8/22.
//  Copyright 2022 Simon Whitty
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

extension LayerTree.Path {

    /// The same shape filled with the nonzero rule as this path is with the even-odd rule, made by turning
    /// subpaths round. Every other segment stays as it was, in the same order, so the weights of a symbol still
    /// match command for command. Where subpaths cross, the nonzero fill can differ from the even-odd one.
    func makeNonZero() -> LayerTree.Path {
        nonZeroReorientation().path
    }

    /// `makeNonZero()`, with where the subpaths it turned round lie in `segments`.
    ///
    /// A subpath starts at each move, and at a segment that draws after a close without a move. Each one is nested
    /// in the innermost other subpath around it: one that encloses any of its points with CoreGraphics, or whose
    /// box holds its box without it. A top-level subpath keeps its direction, each one below runs against the one
    /// around it, and a subpath that encloses no area is never turned round.
    func nonZeroReorientation() -> (path: LayerTree.Path, reversedSubpaths: [Range<Int>]) {
        let subpaths = segments.subpathRanges
        let contours = subpaths.map { subpath -> [Segment] in
            let drawn = Array(segments[subpath.range])
            return drawn.first?.isMove == true ? drawn : [.move(to: subpath.start)] + drawn
        }
        let areas = contours.map(\.signedArea)
        let parents = Self.nesting(of: contours)

        // each subpath winds as it was drawn at the top level, and against the subpath around it below
        var clockwise = [Bool?](repeating: nil, count: contours.count)
        func isClockwise(_ k: Int) -> Bool {
            if let known = clockwise[k] { return known }
            let result = parents[k].map { !isClockwise($0) } ?? (areas[k] >= 0)
            clockwise[k] = result
            return result
        }

        var result = [Segment]()
        result.reserveCapacity(segments.count + subpaths.count)
        var reversed: [Range<Int>] = []
        var next = 0
        for (k, subpath) in subpaths.enumerated() {
            result += segments[next..<subpath.range.lowerBound]
            next = subpath.range.upperBound
            if areas[k] != 0 && (areas[k] > 0) != isClockwise(k) {
                result += Self.reversing(contours[k])
                reversed.append(subpath.range)
            } else {
                result += segments[subpath.range]
            }
        }
        result += segments[next...]
        return (LayerTree.Path(result), reversed)
    }

    var reversed: LayerTree.Path {
        var reversed =
            segments
            .reversed()
            .paired(with: .nextSkippingLast)
            .compactMap { segment, next in
                segment.reversing(to: next.location)
            }

        if let point = segments.lastLocation {
            reversed.insert(.move(to: point), at: 0)
        }

        while reversed.last?.isMove == true {
            reversed.removeLast()
        }

        if segments.last?.isClose == true {
            reversed.append(.close)
        }

        return .init(reversed)
    }

    /// One subpath, starting with its move, drawn the other way from its last point.
    static func reversing(_ subpath: [Segment]) -> [Segment] {
        var points: [LayerTree.Point] = []
        var drawn: [Segment] = []
        for segment in subpath {
            switch segment {
            case let .move(to: p):
                points = [p]
            case let .line(to: p), let .cubic(to: p, control1: _, control2: _):
                drawn.append(segment)
                points.append(p)
            case .close:
                break
            }
        }
        guard let last = points.last else { return subpath }
        var result: [Segment] = [.move(to: last)]
        for (index, segment) in drawn.enumerated().reversed() {
            switch segment {
            case .line:
                result.append(.line(to: points[index]))
            case let .cubic(to: _, control1: c1, control2: c2):
                result.append(.cubic(to: points[index], control1: c2, control2: c1))
            case .move, .close:
                break
            }
        }
        if subpath.last?.isClose == true { result.append(.close) }
        return result
    }

    /// Each contour's parent: the innermost other contour around it, or nil at the top level. With CoreGraphics a
    /// contour is inside another that encloses any of its points; without it, one whose box holds its box. Of two
    /// identical contours, the first encloses the second.
    static func nesting(of contours: [[Segment]]) -> [Int?] {
        #if canImport(CoreGraphics)
        let provider = CGProvider()
        let paths = contours.map { provider.createPath(from: .path(LayerTree.Path($0))) }
        let enclosing = paths.map { outer in
            contours.map { inner in
                inner.contains { segment in
                    guard let point = segment.location else { return false }
                    return outer.contains(provider.createPoint(from: point))
                }
            }
        }
        #else
        // a box wholly inside another: the middles of concentric boxes lie inside each other
        let boxes = contours.map { LayerTree.Path($0).bounds }
        let enclosing = boxes.map { outer in
            boxes.map { inner in
                outer.contains(point: inner.origin) && outer.contains(point: LayerTree.Point(inner.maxX, inner.maxY))
            }
        }
        #endif
        return parents(enclosing: enclosing)
    }

    /// The innermost contour around each, given `enclosing[i][j]`: whether contour `i` encloses contour `j`.
    static func parents(enclosing: [[Bool]]) -> [Int?] {
        let n = enclosing.count
        func isInside(_ j: Int, _ i: Int) -> Bool {
            i != j && enclosing[i][j] && (!enclosing[j][i] || i < j)
        }
        let depths = (0..<n).map { j in (0..<n).count { isInside(j, $0) } }
        // only a shallower container can be the parent, so a wrong test can never make a loop
        return (0..<n).map { j in
            (0..<n).filter { isInside(j, $0) && depths[$0] < depths[j] }.max { depths[$0] < depths[$1] }
        }
    }
}

extension Array where Element == LayerTree.Path.Segment {

    /// Where each subpath lies, with the point it starts at: a subpath starts at each move, and at a segment that
    /// draws after a close without a move, from where the closed subpath started.
    var subpathRanges: [(range: Range<Int>, start: LayerTree.Point)] {
        var result: [(range: Range<Int>, start: LayerTree.Point)] = []
        var first: Int?
        var start = LayerTree.Point.zero
        var subpathStart = LayerTree.Point.zero
        for (index, segment) in enumerated() {
            switch segment {
            case let .move(to: p):
                if let first { result.append((first..<index, subpathStart)) }
                first = index
                start = p
                subpathStart = p
            case .line, .cubic:
                if first == nil {
                    first = index
                    subpathStart = start
                }
            case .close:
                if first == nil {
                    first = index
                    subpathStart = start
                }
                result.append((first!..<(index + 1), subpathStart))
                first = nil
            }
        }
        if let first { result.append((first..<count, subpathStart)) }
        return result
    }
}

private extension Array where Element == LayerTree.Path.Segment {

    var lastLocation: LayerTree.Point? {
        for segment in reversed() {
            if let location = segment.location {
                return location
            }
        }
        return nil
    }
}

private extension LayerTree.Path.Segment {

    func reversing(to point: LayerTree.Point?) -> Self? {
        guard let point = point else { return nil }
        switch self {
        case .move:
            return .move(to: point)
        case .line:
            return .line(to: point)
        case let .cubic(to: _, control1: control1, control2: control2):
            return .cubic(to: point, control1: control2, control2: control1)
        case .close:
            return nil
        }
    }
}
