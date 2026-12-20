//
//  Polynomial.swift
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

// cbrt, acos and cos come from the platform C library, not Foundation,
// so this file also builds for Embedded Swift.
#if canImport(Darwin)
import Darwin
#elseif canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#elseif canImport(WASILibc)
import WASILibc
#elseif canImport(Android)
import Android
#elseif canImport(ucrt)
import ucrt
#endif

/// Up to three roots held inline, so solving never allocates.
struct Roots {
    private var storage: (Double, Double, Double) = (0, 0, 0)
    private(set) var count = 0

    subscript(index: Int) -> Double {
        switch index {
        case 0: storage.0
        case 1: storage.1
        default: storage.2
        }
    }

    /// Keeps `t` if it lies in 0...1, allowing for rounding just outside it.
    mutating func appendIfUnit(_ t: Double) {
        let tolerance = 1e-9
        guard t >= -tolerance, t <= 1 + tolerance else { return }
        let clamped = min(1, max(0, t))
        switch count {
        case 0: storage.0 = clamped
        case 1: storage.1 = clamped
        case 2: storage.2 = clamped
        default: return
        }
        count += 1
    }
}

enum Polynomial {

    /// Relative size below which a leading coefficient counts as zero.
    static let degenerate = 1e-12

    /// Real roots of `a·t² + b·t + c` in 0...1.
    static func quadraticRoots(_ a: Double, _ b: Double, _ c: Double) -> Roots {
        var roots = Roots()
        let scale = max3(abs(a), abs(b), abs(c))
        guard scale > 0 else { return roots }

        if abs(a) <= degenerate * scale {
            if abs(b) > degenerate * scale {
                roots.appendIfUnit(-c / b)
            }
            return roots
        }

        let discriminant = b * b - 4 * a * c
        guard discriminant >= 0 else { return roots }
        if discriminant == 0 {
            roots.appendIfUnit(-b / (2 * a))
            return roots
        }
        // Avoids cancellation between -b and the square root.
        let q = -0.5 * (b + (b < 0 ? -discriminant.squareRoot() : discriminant.squareRoot()))
        roots.appendIfUnit(q / a)
        if q != 0 {
            roots.appendIfUnit(c / q)
        }
        return roots
    }

    /// Real roots of `a·t³ + b·t² + c·t + d` in 0...1.
    ///
    /// Falls back to the quadratic when the cubic coefficient vanishes, as it
    /// does for a cubic whose control points are evenly spaced along a line.
    static func cubicRoots(_ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Roots {
        let scale = max4(abs(a), abs(b), abs(c), abs(d))
        guard scale > 0 else { return Roots() }
        if abs(a) <= degenerate * scale {
            return quadraticRoots(b, c, d)
        }

        // Depressed cubic, t = x - A/3: x³ + p·x + q = 0.
        let A = b / a
        let B = c / a
        let C = d / a
        let Q = (3 * B - A * A) / 9
        let R = (9 * A * B - 27 * C - 2 * A * A * A) / 54
        let discriminant = Q * Q * Q + R * R
        let shift = -A / 3

        var candidates = Roots(unchecked: ())
        if discriminant > 0 {
            // One real root.
            let s = discriminant.squareRoot()
            candidates.appendUnchecked(shift + cbrt(R + s) + cbrt(R - s))
        } else if Q == 0 {
            // Triple root.
            candidates.appendUnchecked(shift)
        } else {
            // Three real roots (two coincide when the discriminant is zero).
            let theta = acos(max(-1, min(1, R / (-Q * Q * Q).squareRoot())))
            let m = 2 * (-Q).squareRoot()
            candidates.appendUnchecked(shift + m * cos(theta / 3))
            candidates.appendUnchecked(shift + m * cos((theta + 2 * .pi) / 3))
            candidates.appendUnchecked(shift + m * cos((theta + 4 * .pi) / 3))
        }

        var roots = Roots()
        for i in 0..<candidates.count {
            roots.appendIfUnit(polish(candidates[i], a, b, c, d))
        }
        return roots
    }

    /// One Newton step on the original polynomial: the closed form loses
    /// precision near repeated roots.
    private static func polish(_ t: Double, _ a: Double, _ b: Double, _ c: Double, _ d: Double) -> Double {
        let f = ((a * t + b) * t + c) * t + d
        let df = (3 * a * t + 2 * b) * t + c
        guard df != 0 else { return t }
        let next = t - f / df
        return next.isFinite ? next : t
    }
}

private extension Roots {
    init(unchecked: Void) {}

    mutating func appendUnchecked(_ t: Double) {
        switch count {
        case 0: storage.0 = t
        case 1: storage.1 = t
        case 2: storage.2 = t
        default: return
        }
        count += 1
    }
}
