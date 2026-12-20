//
//  Renderer.SFSymbol+ClipPath.swift
//  SwiftDraw
//
//  Created by SwiftDraw contributors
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

import SwiftDrawDOM

extension SFSymbolRenderer {

    /// Bake the intersection of `path` with the union of `clipShapes` into a single LayerTree.Path.
    /// Returns `nil` when the result is empty (path lies entirely outside the clip region).
    /// Where boolean operations aren't available, returns `nil` when the path's bounds lie outside the clip's
    /// and the original `path` unchanged otherwise.
    /// `clipCTM` is applied to each clip shape so it sits in the same coordinate space as `path`.
    static func intersect(
        path: LayerTree.Path,
        with clipShapes: [LayerTree.ClipShape],
        clipRule: LayerTree.FillRule?,
        clipUnits: LayerTree.ClipUnits,
        clipCTM: LayerTree.Transform.Matrix
    ) -> LayerTree.Path? {
        guard !clipShapes.isEmpty else { return path }
        guard !path.segments.isEmpty else { return nil }

        let unitsTransform: LayerTree.Transform.Matrix
        switch clipUnits {
        case .userSpaceOnUse:
            unitsTransform = .identity
        case .objectBoundingBox:
            let bounds = path.bounds
            guard bounds.width > 0, bounds.height > 0 else { return nil }
            unitsTransform = LayerTree.Transform.Matrix(
                a: bounds.width,
                b: 0,
                c: 0,
                d: bounds.height,
                tx: bounds.minX,
                ty: bounds.minY
            )
        }

        let clip = makeClipPath(from: clipShapes, preCTM: unitsTransform, postCTM: clipCTM)
        guard !clip.segments.isEmpty else { return nil }

        let intersected = path.intersection(clip, rule: clipRule ?? .nonzero)
        return intersected.segments.isEmpty ? nil : intersected
    }

    /// Every clip shape in one path, in the space of the clipped path.
    private static func makeClipPath(
        from clipShapes: [LayerTree.ClipShape],
        preCTM: LayerTree.Transform.Matrix,
        postCTM: LayerTree.Transform.Matrix
    ) -> LayerTree.Path {
        var segments = [LayerTree.Path.Segment]()
        for clipShape in clipShapes {
            let combined =
                preCTM
                .concatenated(clipShape.transform)
                .concatenated(postCTM)
            segments += clipShape.shape.path.applying(matrix: combined).segments
        }
        return LayerTree.Path(segments)
    }
}

private extension LayerTree.Rect {

    func intersects(_ other: LayerTree.Rect) -> Bool {
        minX <= other.maxX && other.minX <= maxX && minY <= other.maxY && other.minY <= maxY
    }
}
