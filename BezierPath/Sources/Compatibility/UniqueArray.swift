//
//  UniqueArray.swift
//  SwiftDrawBezierPath
//
//  Created by Simon Whitty on 19/12/26.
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

/// A stand-in for the standard library's `UniqueArray`, which needs Swift 6.4 and the 2026 OS releases: a growable
/// array that owns its elements, which may be noncopyable. It has the members the vendored BezierPath code uses, under
/// the same names, and shadows the standard library's inside this module, so that code compiles unchanged on every
/// compiler and platform SwiftDraw supports.
///
/// It is written for clarity rather than speed. Elements are read through the array's own subscript, never through a
/// `Span` of a noncopyable element, which Swift 6.2 fails to compile. It is `@safe`: every access is bounds-checked, and
/// it owns its storage for as long as it lives.
@safe
package struct UniqueArray<Element: ~Copyable>: ~Copyable {

    @usableFromInline
    package var base: UnsafeMutablePointer<Element>

    @usableFromInline
    package private(set) var count: Int

    @usableFromInline
    package private(set) var capacity: Int

    @inlinable
    package init() {
        self.init(capacity: 0)
    }

    @inlinable
    package init(capacity: Int) {
        precondition(capacity >= 0, "negative capacity")
        unsafe self.base = UnsafeMutablePointer<Element>.allocate(capacity: capacity)
        self.count = 0
        self.capacity = capacity
    }

    deinit {
        unsafe base.deinitialize(count: count)
        unsafe base.deallocate()
    }

    @inlinable
    package var isEmpty: Bool { count == 0 }

    @inlinable
    package var freeCapacity: Int { capacity - count }

    @inlinable
    package var indices: Range<Int> { 0..<count }

    @inlinable
    package subscript(index: Int) -> Element {
        _read {
            precondition(index >= 0 && index < count, "index out of range")
            yield unsafe base[index]
        }
        _modify {
            precondition(index >= 0 && index < count, "index out of range")
            yield unsafe &base[index]
        }
    }

    /// Makes room for at least `n` elements in all.
    @inlinable
    package mutating func reserveCapacity(_ n: Int) {
        guard n > capacity else { return }
        let grown = UnsafeMutablePointer<Element>.allocate(capacity: n)
        unsafe grown.moveInitialize(from: base, count: count)
        unsafe base.deallocate()
        unsafe base = grown
        capacity = n
    }

    @inlinable
    package mutating func append(_ element: consuming Element) {
        if count == capacity {
            reserveCapacity(Swift.max(count + 1, (3 * capacity + 1) / 2))
        }
        unsafe (base + count).initialize(to: element)
        count += 1
    }

    @inlinable
    @discardableResult
    package mutating func removeLast() -> Element {
        precondition(count > 0, "removeLast from an empty array")
        count -= 1
        return unsafe (base + count).move()
    }

    @inlinable
    package mutating func removeLast(_ k: Int) {
        precondition(k >= 0 && k <= count, "can't remove more elements than there are")
        count -= k
        unsafe (base + count).deinitialize(count: k)
    }

    @inlinable
    package mutating func removeAll(keepingCapacity: Bool = false) {
        unsafe base.deinitialize(count: count)
        count = 0
        if !keepingCapacity && capacity > 0 {
            unsafe base.deallocate()
            unsafe base = UnsafeMutablePointer<Element>.allocate(capacity: 0)
            capacity = 0
        }
    }

    @inlinable
    package var span: Span<Element> {
        @_lifetime(borrow self)
        borrowing get {
            unsafe _overrideLifetime(Span(_unsafeStart: base, count: count), borrowing: self)
        }
    }

    @inlinable
    package var mutableSpan: MutableSpan<Element> {
        @_lifetime(&self)
        mutating get {
            unsafe _overrideLifetime(MutableSpan(_unsafeStart: base, count: count), mutating: &self)
        }
    }
}

extension UniqueArray: @unchecked Sendable where Element: Sendable & ~Copyable {}

extension UniqueArray where Element: Copyable {

    @inlinable
    package init(capacity: Int, copying elements: some Sequence<Element>) {
        self.init(capacity: capacity)
        for element in elements {
            append(element)
        }
    }

    @inlinable
    package init(copying elements: some Sequence<Element>) {
        self.init(capacity: elements.underestimatedCount, copying: elements)
    }

    @inlinable
    package init(copying span: Span<Element>) {
        self.init(capacity: span.count)
        append(copying: span)
    }

    @inlinable
    package mutating func append(copying span: Span<Element>) {
        reserveCapacity(count + span.count)
        for i in span.indices {
            append(span[i])
        }
    }

    /// An independent array with copies of the elements.
    @inlinable
    package func clone() -> UniqueArray<Element> {
        var copy = UniqueArray(capacity: count)
        for i in indices {
            copy.append(self[i])
        }
        return copy
    }
}

extension UniqueArray where Element: Equatable {

    @inlinable
    package static func == (lhs: borrowing UniqueArray<Element>, rhs: borrowing UniqueArray<Element>) -> Bool {
        guard lhs.count == rhs.count else { return false }
        for i in lhs.indices where lhs[i] != rhs[i] {
            return false
        }
        return true
    }
}
