//
//  FixedArray.swift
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

/// A stand-in for the standard library's `InlineArray`, whose count is a generic parameter: that needs the 2026 OS
/// releases on every compiler, so this array takes its count when it is made, and keeps its elements in an `Array`.
/// The vendored BezierPath code writes `FixedArray<Element>` and passes the count where it writes
/// `InlineArray<count, Element>`.
@usableFromInline
struct FixedArray<Element> {

    @usableFromInline
    var elements: [Element]

    @inlinable
    init(count: Int, repeating value: Element) {
        self.elements = Array(repeating: value, count: count)
    }

    @inlinable
    var count: Int { elements.count }

    @inlinable
    var indices: Range<Int> { elements.indices }

    @inlinable
    subscript(index: Int) -> Element {
        get { elements[index] }
        set { elements[index] = newValue }
    }

    @inlinable
    var span: Span<Element> {
        @_lifetime(borrow self)
        borrowing get {
            unsafe _overrideLifetime(elements.span, borrowing: self)
        }
    }

    @inlinable
    var mutableSpan: MutableSpan<Element> {
        @_lifetime(&self)
        mutating get {
            let buffer = elements.withUnsafeMutableBufferPointer { unsafe $0 }
            return unsafe _overrideLifetime(MutableSpan(_unsafeElements: buffer), mutating: &self)
        }
    }
}

extension FixedArray: ExpressibleByArrayLiteral {

    @inlinable
    init(arrayLiteral elements: Element...) {
        self.elements = elements
    }
}

extension FixedArray: Sendable where Element: Sendable {}
