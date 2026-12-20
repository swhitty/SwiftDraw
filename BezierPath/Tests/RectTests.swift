//
//  RectTests.swift
//  swift-bezier-path
//
//  Created by Simon Whitty on 7/8/22.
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

import Testing
@testable import SwiftDrawBezierPath

struct RectTests {

    @Test
    func intersection() {
        let rect = Rect(min: Point(50, 50), max: Point(100, 100))
        let other = Rect(min: Point(90, 90), max: Point(120, 120))
        let expected = Rect(min: Point(90, 90), max: Point(100, 100))

        #expect(rect.intersection(with: other) == expected)
        #expect(other.intersection(with: rect) == expected)
        #expect(other.intersection(with: Rect(min: .zero, max: .zero)) == nil)
        #expect(rect.intersection(with: Rect(min: .zero, max: .zero)) == nil)
    }
}
