//
//  SignedArea.swift
//  SwiftDrawBezierPath
//
//  Created by Simon Whitty on 21/12/26.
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

// SwiftDraw's own, not copied from swift-bezier-path: the area a path encloses, which SwiftDraw uses to tell which
// way a path winds.

package extension SegmentContainer where Self: ~Copyable {

    /// The area the path encloses, each subpath closed with a line: positive where it winds clockwise with y
    /// down (counter-clockwise with y up), negative the other way, and the sum over all its subpaths.
    var signedArea: Double {
        var area = 0.0
        var start = Point.zero
        var current = Point.zero
        let span = segments
        for i in span.indices {
            switch span[i] {
            case let .move(to: p):
                area += BezierCurve(from: current, to: start).signedAreaContribution
                start = p
                current = p
            case let .line(to: p):
                area += BezierCurve(from: current, to: p).signedAreaContribution
                current = p
            case let .quadCurve(to: p, control: c):
                area += BezierCurve(from: current, control: c, to: p).signedAreaContribution
                current = p
            case let .curve(to: p, control1: c1, control2: c2):
                area += BezierCurve(from: current, control1: c1, control2: c2, to: p).signedAreaContribution
                current = p
            case .close:
                area += BezierCurve(from: current, to: start).signedAreaContribution
                current = start
            }
        }
        return area + BezierCurve(from: current, to: start).signedAreaContribution
    }
}
