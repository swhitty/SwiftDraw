//
//  LayerTree.Builder.Path.Arc.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 10/2/19.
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

extension LayerTree.Builder {

    /// The segments SVG's `A` command draws from `point` to `destination`, as `BezierPath.arc` draws them: one
    /// cubic per quarter turn, the last ending exactly on `destination`. A zero radius draws a line, and equal
    /// points draw nothing. `rotation` is in degrees.
    static func makeArc(
        from point: LayerTree.Point,
        to destination: LayerTree.Point,
        large: Bool,
        sweep: Bool,
        rx: LayerTree.Float,
        ry: LayerTree.Float,
        rotation: LayerTree.Float
    ) -> [LayerTree.Path.Segment] {
        var path = BezierPath(capacity: 8)
        path.move(to: point)
        path.arc(
            to: destination,
            radii: LayerTree.Point(rx, ry),
            rotation: rotation * .pi / 180,
            largeArc: large,
            sweep: sweep
        )
        return Array(Array(copying: path.elevatingQuadCurves().segments).dropFirst())
    }
}
