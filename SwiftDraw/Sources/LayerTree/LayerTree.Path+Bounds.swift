//
//  LayerTreet.Path+Bounds.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 15/8/22.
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

import SwiftDrawBezierPath

extension LayerTree.Point {

    static let maximum = LayerTree.Point(.greatestFiniteMagnitude, .greatestFiniteMagnitude)
    static let minimum = LayerTree.Point(-.greatestFiniteMagnitude, -.greatestFiniteMagnitude)

    func minimum(combining other: Self) -> Self {
        LayerTree.Point(min(x, other.x), min(y, other.y))
    }

    func maximum(combining other: Self) -> Self {
        LayerTree.Point(max(x, other.x), max(y, other.y))
    }
}

extension LayerTree.Rect {
    var minX: LayerTree.Float { origin.x }
    var minY: LayerTree.Float { origin.y }
    var maxX: LayerTree.Float { origin.x + size.width }
    var maxY: LayerTree.Float { origin.y + size.height }

    var midX: LayerTree.Float { origin.x + (size.width / 2) }
    var midY: LayerTree.Float { origin.y + (size.height / 2) }

    var center: LayerTree.Point {
        .init(midX, midY)
    }

    func contains(point: LayerTree.Point) -> Bool {
        (minX...maxX).contains(point.x) && (minY...maxY).contains(point.y)
    }
}
