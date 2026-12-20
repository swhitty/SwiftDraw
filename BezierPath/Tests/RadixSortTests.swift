//
//  RadixSortTests.swift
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

//  The radix sort used by the boolean operations, against the standard
//  library's stable sort.

@testable import SwiftDrawBezierPath
import Testing

struct RadixSortTests {

    @Test(arguments: [0, 1, 5, 32, 33, 1000, 20_000])
    func sortsLikeAStableSort(_ count: Int) {
        var rng = SplitMix64(seed: UInt64(count))
        // Keys in a narrow range, so many repeat and most bytes agree.
        var keys = (0..<count).map { _ in UInt64.random(in: 0..<500, using: &rng) << 20 }
        var values = (0..<count).map { Int32($0) }
        let expected = zip(keys, values).sorted { $0.0 < $1.0 }
        RadixSort.sort(&keys, &values)
        #expect(keys == expected.map(\.0))
        #expect(values == expected.map(\.1))
    }

    @Test
    func sortsWideKeys() {
        var rng = SplitMix64(seed: 9)
        var keys = (0..<5000).map { _ in UInt64.random(in: 0...UInt64.max, using: &rng) }
        var values = (0..<5000).map { Int32($0) }
        let expected = zip(keys, values).sorted { $0.0 < $1.0 }
        RadixSort.sort(&keys, &values)
        #expect(keys == expected.map(\.0))
        #expect(values == expected.map(\.1))
    }

    @Test
    func doubleKeysKeepTheirOrder() {
        let values: [Double] = [-.infinity, -1e300, -2.5, -1, -0.0, 0, 1e-300, 1, 2.5, 1e300, .infinity]
        let keys = values.map(RadixSort.key)
        for k in 1..<keys.count { #expect(keys[k - 1] <= keys[k], "\(values[k - 1]) vs \(values[k])") }
    }
}
