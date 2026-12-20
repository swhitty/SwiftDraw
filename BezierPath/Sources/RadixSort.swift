//
//  RadixSort.swift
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

//  Sorting by 64-bit keys, for the large sorts of the boolean operations.

/// Least-significant-digit radix sort of 64-bit keys, each carrying an
/// `Int32` value: a byte a pass, or for many keys 16 bits. Digits where
/// every key agrees take no pass, so keys that span a narrow range sort in
/// few passes. Stable.
enum RadixSort {

    static func sort(_ keys: inout [UInt64], _ values: inout [Int32]) {
        let n = keys.count
        guard n > 1 else { return }
        if n <= 32 {
            insertionSort(&keys, &values)
            return
        }
        var differing: UInt64 = 0
        let first = keys[0]
        for key in keys { differing |= key ^ first }
        guard differing != 0 else { return }

        // Wide digits pay for their larger table only with many keys.
        let bits = n >= 50_000 ? 16 : 8
        let digits = 1 << bits
        let passes = 64 / bits
        let mask = UInt64(digits - 1)
        var otherKeys = [UInt64](repeating: 0, count: n)
        var otherValues = [Int32](repeating: 0, count: n)
        // Every pass's counts, from one sweep over the keys, made into
        // starting positions. Spans, so the loops write without checking
        // that the arrays are uniquely held.
        var starts = [Int](repeating: 0, count: digits * passes)
        do {
            var starts = starts.mutableSpan
            let source = keys.span
            for i in source.indices {
                var key = source[i]
                for pass in 0..<passes {
                    starts[pass &* digits &+ Int(key & mask)] &+= 1
                    key >>= UInt64(bits)
                }
            }
            for pass in 0..<passes {
                var total = 0
                for digit in 0..<digits {
                    let count = starts[pass * digits + digit]
                    starts[pass * digits + digit] = total
                    total += count
                }
            }
        }
        for pass in 0..<passes {
            let shift = UInt64(pass * bits)
            guard (differing >> shift) & mask != 0 else { continue }
            do {
                let source = keys.span
                let sourceValues = values.span
                var target = otherKeys.mutableSpan
                var targetValues = otherValues.mutableSpan
                var starts = starts.mutableSpan
                let base = pass * digits
                for i in source.indices {
                    let key = source[i]
                    let slot = base + Int((key >> shift) & mask)
                    let position = starts[slot]
                    starts[slot] = position + 1
                    target[position] = key
                    targetValues[position] = sourceValues[i]
                }
            }
            swap(&keys, &otherKeys)
            swap(&values, &otherValues)
        }
    }

    private static func insertionSort(_ keys: inout [UInt64], _ values: inout [Int32]) {
        for i in 1..<keys.count {
            let key = keys[i]
            let value = values[i]
            var j = i
            while j > 0 && keys[j - 1] > key {
                keys[j] = keys[j - 1]
                values[j] = values[j - 1]
                j -= 1
            }
            keys[j] = key
            values[j] = value
        }
    }

    /// A key that orders as `value` does: negative values with all bits
    /// flipped, others with the sign bit set. NaN sorts past infinity.
    @inline(__always)
    static func key(_ value: Double) -> UInt64 {
        let bits = value.bitPattern
        return bits & (1 << 63) != 0 ? ~bits : bits | (1 << 63)
    }
}
