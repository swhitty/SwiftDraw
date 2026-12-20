//
//  GlyphOutline.swift
//  swift-woff2
//
//  Created by Simon Whitty on 20/12/26.
//  Copyright 2026 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/swift-woff2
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

#if !canImport(CoreText)
/// The outline of a glyph, in font units with y up: closed contours of lines and quadratic curves.
package struct GlyphOutline: Sequence, Hashable, Sendable {

    /// A point in font units, y up
    package struct Point: Hashable, Sendable {
        package var x: Double
        package var y: Double

        package init(x: Double, y: Double) {
            self.x = x
            self.y = y
        }
    }

    /// One step of an outline
    package enum Segment: Hashable, Sendable {
        /// Starts a contour at `to`
        case move(to: Point)
        /// A straight line from the current point to `to`
        case line(to: Point)
        /// A quadratic curve from the current point to `to`, pulled toward `control`
        case quadratic(control: Point, to: Point)
        /// Closes the contour with a straight line back to its start, if it isn't there already
        case close
    }

    /// The segments of every contour, each starting with `move` and ending with `close`
    package let segments: [Segment]

    /// Whether the glyph has no outline, like a space
    package var isEmpty: Bool {
        segments.isEmpty
    }

    init(segments: [Segment]) {
        self.segments = segments
    }

    package func makeIterator() -> IndexingIterator<[Segment]> {
        segments.makeIterator()
    }
}
#endif
