//
//  Array+Span.swift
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

// Stand-ins for the standard library's `span` and `mutableSpan` on arrays, which need the 2026 OS releases. They have
// the same names and shadow the standard library's inside this module, so the vendored BezierPath code compiles
// unchanged on every compiler and platform SwiftDraw supports. `Span` and `MutableSpan` themselves are available.
//
// Each borrows the array's storage for as long as the span lives: `span` while the array is borrowed, `mutableSpan`
// while it is accessed exclusively, after making its storage unique.

extension Array {

    @inlinable
    var span: Span<Element> {
        @_lifetime(borrow self)
        borrowing get {
            let buffer = withUnsafeBufferPointer { unsafe $0 }
            return unsafe _overrideLifetime(Span(_unsafeElements: buffer), borrowing: self)
        }
    }

    @inlinable
    var mutableSpan: MutableSpan<Element> {
        @_lifetime(&self)
        mutating get {
            let buffer = withUnsafeMutableBufferPointer { unsafe $0 }
            return unsafe _overrideLifetime(MutableSpan(_unsafeElements: buffer), mutating: &self)
        }
    }
}

extension ContiguousArray {

    @inlinable
    var span: Span<Element> {
        @_lifetime(borrow self)
        borrowing get {
            let buffer = withUnsafeBufferPointer { unsafe $0 }
            return unsafe _overrideLifetime(Span(_unsafeElements: buffer), borrowing: self)
        }
    }

    @inlinable
    var mutableSpan: MutableSpan<Element> {
        @_lifetime(&self)
        mutating get {
            let buffer = withUnsafeMutableBufferPointer { unsafe $0 }
            return unsafe _overrideLifetime(MutableSpan(_unsafeElements: buffer), mutating: &self)
        }
    }
}

extension ArraySlice {

    @inlinable
    var span: Span<Element> {
        @_lifetime(borrow self)
        borrowing get {
            let buffer = withUnsafeBufferPointer { unsafe $0 }
            return unsafe _overrideLifetime(Span(_unsafeElements: buffer), borrowing: self)
        }
    }
}
