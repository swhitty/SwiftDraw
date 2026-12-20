//
//  Renderer.SFSymbol+CGPath.swift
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
import Foundation
import CoreGraphics
import SwiftDrawDOM

extension SFSymbolRenderer {

    static func expandOutlines(
        for path: LayerTree.Path,
        stroke: LayerTree.StrokeAttributes
    ) -> LayerTree.Path? {

        var mediaBox = CGRect(x: 0.0, y: 0.0, width: 100, height: 100)
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
            let ctx = CGContext(consumer: consumer, mediaBox: &mediaBox, nil)
        else {
            return nil
        }

        let provider = CGProvider()

        ctx.setLineWidth(provider.createFloat(from: stroke.width))
        ctx.setLineJoin(provider.createLineJoin(from: stroke.join))
        ctx.setLineCap(provider.createLineCap(from: stroke.cap))
        ctx.setMiterLimit(provider.createFloat(from: stroke.miterLimit))
        ctx.addPath(provider.createPath(from: .path(path)))
        ctx.replacePathWithStrokedPath()
        guard let cgPath = ctx.path else {
            return nil
        }

        return cgPath.makePath()
    }

    /// The expanded stroke without holes that shouldn't be seen: those CoreGraphics leaves where a curve is
    /// tighter than half the stroke's width, such as in a circle smaller than its own stroke, and those
    /// negligible next to the stroke. `collapsesHoles` shrinks them to a point instead, so the outline keeps
    /// the structure it has at other weights.
    static func expandSolidOutlines(
        for path: LayerTree.Path,
        stroke: LayerTree.StrokeAttributes,
        collapsesHoles: Bool
    ) -> LayerTree.Path? {
        guard #available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *),
            path.segments.contains(where: \.isClose)
        else {
            return expandOutlines(for: path, stroke: stroke)
        }

        var segments = [LayerTree.Path.Segment]()
        for subpath in path.subpaths {
            guard let outline = expandOutlines(for: subpath, stroke: stroke) else { return nil }
            let contours = outline.subpaths
            guard contours.count > 1 else {
                segments += outline.segments
                continue
            }
            let inside = makeStrokeInterior(of: subpath, width: stroke.width)
            for contour in contours {
                if contour.isNegligible(strokeWidth: stroke.width)
                    || contour.isHiddenHole(in: inside, strokeWidth: stroke.width)
                {
                    segments += collapsesHoles ? contour.collapsed.segments : []
                } else {
                    segments += contour.segments
                }
            }
        }
        return LayerTree.Path(segments)
    }

    /// The union of a filled path and its expanded stroke, or `nil` when the running platform predates
    /// CGPath boolean ops.
    static func mergeOutlines(
        for path: LayerTree.Path,
        rule: LayerTree.FillRule,
        stroke: LayerTree.StrokeAttributes
    ) -> LayerTree.Path? {
        guard #available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *) else { return nil }

        let provider = CGProvider()
        let fillPath = provider.createPath(from: .path(path))
        // strokes are added one subpath at a time, so those wound in opposite directions can't cancel out
        var merged = fillPath.normalized(using: rule == .evenodd ? .evenOdd : .winding)
        for subpath in path.subpaths {
            guard let outline = expandSolidOutlines(for: subpath, stroke: stroke, collapsesHoles: false) else {
                return nil
            }
            merged = merged.union(provider.createPath(from: .path(outline)))
        }
        guard !merged.isEmpty else { return nil }
        let contours = merged.makePath().subpaths.filter { !$0.isNegligible(strokeWidth: stroke.width) }
        return LayerTree.Path(contours.flatMap(\.segments))
    }

    /// Just short of the area a stroke covers. It's flattened because CoreGraphics strokes lines without the
    /// holes it leaves in curves.
    @available(macOS 13.0, iOS 16.0, tvOS 16.0, watchOS 9.0, *)
    private static func makeStrokeInterior(of path: LayerTree.Path, width: LayerTree.Float) -> CGPath {
        let provider = CGProvider()
        let width = provider.createFloat(from: width)
        return provider.createPath(from: .path(path))
            .flattened(threshold: width / 100)
            .copy(strokingWithWidth: width * 0.95, lineCap: .butt, lineJoin: .round, miterLimit: 1)
    }
}

private extension LayerTree.Path {

    /// Too small to be seen next to a stroke. The outside of a stroke is never this small.
    func isNegligible(strokeWidth: LayerTree.Float) -> Bool {
        max(bounds.width, bounds.height) < strokeWidth / 10
    }

    /// Whether the contour is a hole that CoreGraphics leaves where a stroke is folded over itself.
    ///
    /// Such a hole is narrower than the stroke in at least one direction. A contour that is wider than the
    /// stroke in both directions is the edge of a stroke that other strokes cover, and is kept.
    ///
    /// - Parameters:
    ///   - path: The area covered by the strokes of the subpath.
    ///   - strokeWidth: The width of the stroke.
    /// - Returns: `true` if the contour is narrower than the stroke and lies inside `path`.
    func isHiddenHole(in path: CGPath, strokeWidth: LayerTree.Float) -> Bool {
        min(bounds.width, bounds.height) < strokeWidth && isInside(path)
    }

    func isInside(_ path: CGPath) -> Bool {
        let points = edgeMidpoints
        return !points.isEmpty && points.allSatisfy { path.contains(CGProvider().createPoint(from: $0)) }
    }

    /// The same segments, all at the centre of the path.
    var collapsed: LayerTree.Path {
        let center = bounds.center
        return LayerTree.Path(
            segments.map {
                switch $0 {
                case .move: .move(to: center)
                case .line: .line(to: center)
                case .cubic: .cubic(to: center, control1: center, control2: center)
                case .close: .close
                }
            }
        )
    }

    /// The point halfway along each edge. The inner contour of a stroked corner crosses over itself, so its
    /// vertices can lie inside the stroke even though its edges are on the stroke's edge.
    var edgeMidpoints: [LayerTree.Point] {
        var points = [LayerTree.Point]()
        var start: LayerTree.Point?
        for segment in segments {
            if let start {
                switch segment {
                case let .line(to: p):
                    points.append(.init((start.x + p.x) / 2, (start.y + p.y) / 2))
                case let .cubic(to: p, control1: c1, control2: c2):
                    points.append(
                        .init(
                            (start.x + 3 * c1.x + 3 * c2.x + p.x) / 8,
                            (start.y + 3 * c1.y + 3 * c2.y + p.y) / 8
                        )
                    )
                case .move, .close:
                    ()
                }
            }
            start = segment.location ?? start
        }
        return points
    }
}
#endif
