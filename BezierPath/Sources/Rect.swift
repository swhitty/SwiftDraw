//
//  Rect.swift
//  swift-bezier-path
//
//  Created by Simon Whitty on 6/8/22.
//  Copyright 2022 Simon Whitty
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

package struct Rect: Equatable, Sendable, BitwiseCopyable {

    package var min: Point
    package var max: Point

    package init(min: Point, max: Point) {
        precondition(min.x <= max.x)
        precondition(min.y <= max.y)
        self.min = min
        self.max = max
    }

    package func contains(point: Point) -> Bool {
        point.x >= min.x && point.x <= max.x && point.y >= min.y && point.y <= max.y
    }

    package func intersects(rect: Rect) -> Bool {
        intersection(with: rect) != nil
        //        if rect.max.x < min.x || rect.max.y < min.y || min.x > rect.max.x || min.y > rect.max.y {
        //            return false
        //        }
        //        return true
    }

    package func intersection(with other: Rect) -> Rect? {
        guard let (minX, maxX) = edgesX(intersecting: other),
            let (minY, maxY) = edgesY(intersecting: other)
        else { return nil }

        return Rect(
            min: Point(x: minX, y: minY),
            max: Point(x: maxX, y: maxY)
        )
    }
}

extension Rect {

    func edgesX(intersecting other: Rect) -> (min: Double, max: Double)? {
        let (left, right) = (min.x < other.min.x) ? (self, other) : (other, self)

        guard right.min.x < left.max.x else {
            return nil
        }

        return (right.min.x, left.max.x)
    }

    func edgesY(intersecting other: Rect) -> (min: Double, max: Double)? {
        let (lower, upper) = (min.y < other.min.y) ? (self, other) : (other, self)

        guard upper.min.y < lower.max.y else {
            return nil
        }

        return (upper.min.y, lower.max.y)
    }
}
