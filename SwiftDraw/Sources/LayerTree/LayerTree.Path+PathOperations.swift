//
//  LayerTree.Path+PathOperations.swift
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

// Stroke outlines, boolean operations and hit testing, done by `PathOperations` with BezierPath.
extension LayerTree.Path {

    convenience init(_ segments: [PathSegment]) {
        self.init(segments.map(LayerTree.Path.Segment.init))
    }

    var pathSegments: [PathSegment] {
        segments.map(PathSegment.init)
    }

    /// The outline of the stroke as drawn, which may cross itself: filled non-zero it paints the stroke's area.
    /// Its curves stray up to a hundredth of `width` from the true offsets, so its structure doesn't change
    /// with the width: the weights of an SF Symbol can be interpolated.
    func strokeOutline(
        width: LayerTree.Float,
        cap: LayerTree.LineCap,
        join: LayerTree.LineJoin,
        miterLimit: LayerTree.Float
    ) -> LayerTree.Path {
        let style = PathOperations.StrokeStyle(
            width: Double(width),
            cap: PathOperations.LineCap(cap),
            join: PathOperations.LineJoin(join),
            miterLimit: Double(miterLimit)
        )
        return LayerTree.Path(
            PathOperations.strokeOutline(of: pathSegments, style: style, accuracy: Double(width) / 100)
        )
    }

    func strokeOutline(_ stroke: LayerTree.StrokeAttributes) -> LayerTree.Path {
        strokeOutline(width: stroke.width, cap: stroke.cap, join: stroke.join, miterLimit: stroke.miterLimit)
    }

    /// The same filled area, outlined without crossings or overlaps.
    func normalized(rule: LayerTree.FillRule) -> LayerTree.Path {
        LayerTree.Path(PathOperations.normalized(pathSegments, fillRule: .init(rule)))
    }

    /// The area filled by either path.
    func union(_ other: LayerTree.Path, rule: LayerTree.FillRule = .nonzero) -> LayerTree.Path {
        LayerTree.Path(PathOperations.union(pathSegments, other.pathSegments, fillRule: .init(rule)))
    }

    /// The area filled by both paths.
    func intersection(_ other: LayerTree.Path, rule: LayerTree.FillRule = .nonzero) -> LayerTree.Path {
        LayerTree.Path(PathOperations.intersection(pathSegments, other.pathSegments, fillRule: .init(rule)))
    }

    /// Whether each of `points` lies inside the filled path.
    func contains(_ points: [LayerTree.Point], rule: LayerTree.FillRule = .nonzero) -> [Bool] {
        PathOperations.contains(points.map(PathPoint.init), in: pathSegments, fillRule: .init(rule))
    }
}

extension LayerTree.Path {

    /// This path turned so the nonzero rule fills what `rule` fills, by reversing subpaths where that keeps the
    /// fill, as `PathOperations.reorientation(of:fillRule:)` does. `reversedSubpaths` are ranges of `segments`.
    func reorientation(
        rule: LayerTree.FillRule
    ) -> (path: LayerTree.Path, reversedSubpaths: [Range<Int>], isNormalized: Bool) {
        let result = PathOperations.reorientation(of: pathSegments, fillRule: PathOperations.FillRule(rule))
        return (LayerTree.Path(result.segments), result.reversedSubpaths, result.isNormalized)
    }

    /// Paths drawn alike, such as one shape at each weight of a symbol, turned so the nonzero rule fills what
    /// `rule` fills, with the same subpaths reversed in each wherever that keeps every fill, as
    /// `PathOperations.reorientation(ofWeights:fillRule:)` does. Where `isMatched` is false, each was turned
    /// on its own.
    static func reorientation(
        of paths: [LayerTree.Path],
        rule: LayerTree.FillRule
    ) -> (paths: [LayerTree.Path], isNormalized: [Bool], isMatched: Bool) {
        let result = PathOperations.reorientation(
            ofWeights: paths.map(\.pathSegments),
            fillRule: PathOperations.FillRule(rule)
        )
        return (
            result.results.map { LayerTree.Path($0.segments) },
            result.results.map(\.isNormalized),
            result.isMatched
        )
    }
}

extension Sequence where Element == LayerTree.Path.Segment {

    /// The way the segments wind on screen (y down), by the sign of the area their curves enclose: their
    /// endpoints alone can enclose none, as in a circle of two half circles.
    var direction: LayerTree.Path.Direction {
        PathOperations.signedArea(of: map(PathSegment.init)) < 0 ? .anticlockwise : .clockwise
    }
}

extension PathPoint {
    init(_ point: LayerTree.Point) {
        self.init(Double(point.x), Double(point.y))
    }
}

extension LayerTree.Point {
    init(_ point: PathPoint) {
        self.init(LayerTree.Float(point.x), LayerTree.Float(point.y))
    }
}

private extension PathSegment {
    init(_ segment: LayerTree.Path.Segment) {
        switch segment {
        case let .move(to: p):
            self = .move(to: PathPoint(p))
        case let .line(to: p):
            self = .line(to: PathPoint(p))
        case let .cubic(to: p, control1: c1, control2: c2):
            self = .cubic(to: PathPoint(p), control1: PathPoint(c1), control2: PathPoint(c2))
        case .close:
            self = .close
        }
    }
}

extension LayerTree.Path.Segment {
    init(_ segment: PathSegment) {
        switch segment {
        case let .move(to: p):
            self = .move(to: LayerTree.Point(p))
        case let .line(to: p):
            self = .line(to: LayerTree.Point(p))
        case let .cubic(to: p, control1: c1, control2: c2):
            self = .cubic(to: LayerTree.Point(p), control1: LayerTree.Point(c1), control2: LayerTree.Point(c2))
        case .close:
            self = .close
        }
    }
}

private extension PathOperations.FillRule {
    init(_ rule: LayerTree.FillRule) {
        switch rule {
        case .nonzero: self = .nonZero
        case .evenodd: self = .evenOdd
        }
    }
}

private extension PathOperations.LineCap {
    init(_ cap: LayerTree.LineCap) {
        switch cap {
        case .butt: self = .butt
        case .round: self = .round
        case .square: self = .square
        }
    }
}

private extension PathOperations.LineJoin {
    init(_ join: LayerTree.LineJoin) {
        switch join {
        case .miter: self = .miter
        case .round: self = .round
        case .bevel: self = .bevel
        }
    }
}
