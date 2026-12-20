//
//  BezierPath.swift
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

/// A path of lines and cubic curves, held in one uniquely owned buffer.
///
/// The path is `~Copyable`: it is moved or borrowed, never silently copied,
/// so it never pays for copy-on-write checks. Call `copy()` to duplicate it.
/// Iterate it with `for segment in path`, or read `segments` as a `Span`.
package struct BezierPath: ~Copyable, Sendable {

    @usableFromInline
    var storage: UniqueArray<Segment>

    package enum Segment: Equatable, Sendable, BitwiseCopyable {
        case move(to: Point)
        case line(to: Point)
        case quadCurve(to: Point, control: Point)
        case curve(to: Point, control1: Point, control2: Point)
        case close
    }

    @inlinable
    package init() {
        storage = UniqueArray()
    }

    @inlinable
    package init(capacity: Int) {
        storage = UniqueArray(capacity: capacity)
    }

    @inlinable
    package init(segments: some Sequence<Segment>) {
        // One bulk copy when `segments` has contiguous storage, such as an `Array`.
        storage = UniqueArray(copying: segments)
    }

    @inlinable
    package var segments: Span<Segment> {
        @_lifetime(borrow self)
        get { storage.span }
    }

    @inlinable
    package var count: Int { storage.count }

    @inlinable
    package var isEmpty: Bool { storage.isEmpty }

    /// An independent path with the same segments.
    @inlinable
    package func copy() -> BezierPath {
        var path = BezierPath()
        path.storage = storage.clone()
        return path
    }

    @inlinable
    package mutating func reserveCapacity(_ n: Int) {
        storage.reserveCapacity(n)
    }

    @inlinable
    package mutating func append(_ segment: Segment) {
        storage.append(segment)
    }

    @inlinable
    package mutating func move(to point: Point) {
        storage.append(.move(to: point))
    }

    @inlinable
    package mutating func line(to point: Point) {
        storage.append(.line(to: point))
    }

    @inlinable
    package mutating func quadCurve(to point: Point, control: Point) {
        storage.append(.quadCurve(to: point, control: control))
    }

    @inlinable
    package mutating func curve(to point: Point, control1: Point, control2: Point) {
        storage.append(.curve(to: point, control1: control1, control2: control2))
    }

    @inlinable
    package mutating func close() {
        storage.append(.close)
    }
}

extension BezierPath {
    @inlinable
    package static func == (lhs: borrowing BezierPath, rhs: borrowing BezierPath) -> Bool {
        lhs.storage == rhs.storage
    }
}

extension UniqueArray where Element: Copyable {
    /// The elements copied into an `Array`, for APIs that need a collection.
    package var array: [Element] {
        Array(copying: span)
    }
}

extension Array {
    /// The elements of `span`, as one bulk copy: a single memcpy when
    /// `Element` is trivial.
    package init(copying span: Span<Element>) {
        self = span.withUnsafeBufferPointer { unsafe Array($0) }
    }

    /// Appends the elements of `span` as one bulk copy.
    mutating func append(copying span: Span<Element>) {
        span.withUnsafeBufferPointer { unsafe append(contentsOf: $0) }
    }
}
