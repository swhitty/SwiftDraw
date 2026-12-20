//
//  LayerTree.Path+Length.swift
//  SwiftDraw
//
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

#if canImport(Darwin)
import Darwin
#elseif canImport(Android)
import Android
#elseif canImport(ucrt)
import ucrt
#elseif canImport(Musl)
import Musl
#elseif canImport(WASILibc)
import WASILibc
#else
import Glibc
#endif

extension LayerTree.Path {

    /// Distances along a path (SVG 2 §9.5 "path length"), measured by `PathMeasure` along the curves themselves.
    /// A move does not add to the length; a close adds the line back to the start of its subpath.
    struct Measure {
        private let path: LayerTree.Path
        private let measure: PathMeasure

        init(_ path: LayerTree.Path) {
            self.path = path
            self.measure = PathMeasure(path.path)
        }

        var length: LayerTree.Float {
            measure.length
        }

        /// The point at a distance along the path and the angle of its direction there, in radians clockwise from
        /// the x-axis (y down). nil when the distance is off either end of the path. Where segments meet, the one
        /// that reaches the distance first gives the point and direction, as browsers place glyphs.
        func position(at distance: LayerTree.Float) -> (point: LayerTree.Point, angle: LayerTree.Float)? {
            guard distance >= 0, distance <= length,
                var location = measure.location(atDistance: distance)
            else { return nil }
            if distance == length {
                location.t = 1
            } else if location.t == 0, distance > 0, let previous = drawingSegment(before: location.segmentIndex) {
                location = PathLocation(segmentIndex: previous, t: 1)
            }
            let tangent = path.path.tangent(at: location)
            return (path.path.point(at: location), atan2(tangent.y, tangent.x))
        }

        /// The last segment before `index` that draws something.
        private func drawingSegment(before index: Int) -> Int? {
            var index = index - 1
            while index >= 0 {
                if let curve = path.path.curve(at: index), !curve.isPoint {
                    return index
                }
                index -= 1
            }
            return nil
        }
    }
}
