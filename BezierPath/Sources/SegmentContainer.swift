//
//  SegmentContainer.swift
//  swift-bezier-path
//
//  Created by Simon Whitty on 19/12/26.
//  Copyright 2026 Simon Whitty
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

//  Segments stored contiguously, in a `BezierPath` or any other container,
//  that the path algorithms read in place.

/// A container that stores path segments contiguously, so the path
/// algorithms can read them in place without copying them into a
/// `BezierPath` first.
///
/// `BezierPath`, `Array`, `ContiguousArray`, `ArraySlice`, `UniqueArray` and
/// `InlineArray` of `BezierPath.Segment` conform, and any other type that
/// can lend its segments as a `Span` can too. Every algorithm that reads a
/// path without changing it is available on all of them: bounds, winding
/// and containment, length and measuring, intersections, flattening,
/// dashing, stroking and offsetting, the boolean operations (whose other
/// operand may be any container too), clipping, cutting, warping, nesting
/// and reorientation. Results that are paths come back as `BezierPath`.
///
/// `reversed()` stays on `BezierPath`, where it can't be mistaken for
/// `Array.reversed()`, as do the methods that change a path in place.
/// `BezierPath(copying:)` copies any container into a path.
///
/// The algorithms read the segments through one `Span`, so they run as
/// fast on any container as on a `BezierPath`, from any module.
package protocol SegmentContainer: ~Copyable {
    /// The segments, in order.
    var segments: Span<BezierPath.Segment> { @_lifetime(borrow self) get }
}

extension BezierPath: SegmentContainer {}

extension BezierPath {
    /// A path with the segments of `container`, copied in one go.
    @inlinable
    package init(copying container: borrowing some SegmentContainer & ~Copyable) {
        storage = UniqueArray(copying: container.segments)
    }
}

extension Array: SegmentContainer where Element == BezierPath.Segment {
    package var segments: Span<BezierPath.Segment> {
        @_lifetime(borrow self)
        get { span }
    }
}

extension ContiguousArray: SegmentContainer where Element == BezierPath.Segment {
    package var segments: Span<BezierPath.Segment> {
        @_lifetime(borrow self)
        get { span }
    }
}

extension ArraySlice: SegmentContainer where Element == BezierPath.Segment {
    package var segments: Span<BezierPath.Segment> {
        @_lifetime(borrow self)
        get { span }
    }
}

extension UniqueArray: SegmentContainer where Element == BezierPath.Segment {
    package var segments: Span<BezierPath.Segment> {
        @_lifetime(borrow self)
        get { span }
    }
}
