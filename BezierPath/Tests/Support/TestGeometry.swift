//
//  TestGeometry.swift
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

//  Test-only geometry, written independently of the library so tests can
//  check the library against it.

@testable import SwiftDrawBezierPath

extension Point {
    init(_ x: Double, _ y: Double) {
        self.init(x: x, y: y)
    }

    func isClose(to other: Point, tolerance: Double = 1e-4) -> Bool {
        abs(x - other.x) <= tolerance && abs(y - other.y) <= tolerance
    }
}

/// A drawing segment with its start point made explicit, following SVG rules:
/// `Z` draws a line back to the start of the current subpath, and drawing after
/// `Z` continues from that start.
enum WalkedSegment: Equatable {
    case move(Point)
    case line(from: Point, to: Point)
    case quad(from: Point, control: Point, to: Point)
    case cubic(from: Point, control1: Point, control2: Point, to: Point)
    case close(from: Point, to: Point)

    var isDrawing: Bool {
        if case .move = self { return false }
        return true
    }

    /// Start and end points, or `nil` for a move.
    var endpoints: (from: Point, to: Point)? {
        switch self {
        case .move: nil
        case let .line(from, to), let .close(from, to): (from, to)
        case let .quad(from, _, to): (from, to)
        case let .cubic(from, _, _, to): (from, to)
        }
    }

    /// Every point that defines the segment, control points included.
    var definingPoints: [Point] {
        switch self {
        case let .move(p): [p]
        case let .line(from, to), let .close(from, to): [from, to]
        case let .quad(from, c, to): [from, c, to]
        case let .cubic(from, c1, c2, to): [from, c1, c2, to]
        }
    }

    func point(at t: Double) -> Point {
        switch self {
        case let .move(p):
            p
        case let .line(from, to), let .close(from, to):
            from + (to - from) * t
        case let .quad(p0, p1, p2):
            p0 * ((1 - t) * (1 - t)) + p1 * (2 * (1 - t) * t) + p2 * (t * t)
        case let .cubic(p0, p1, p2, p3):
            cubicPoint(p0, p1, p2, p3, t)
        }
    }

    func tangent(at t: Double) -> Point {
        switch self {
        case .move:
            Point(0, 0)
        case let .line(from, to), let .close(from, to):
            to - from
        case let .quad(p0, p1, p2):
            (p1 - p0) * (2 * (1 - t)) + (p2 - p1) * (2 * t)
        case let .cubic(p0, p1, p2, p3):
            cubicTangent(p0, p1, p2, p3, t)
        }
    }
}

func cubicPoint(_ p0: Point, _ p1: Point, _ p2: Point, _ p3: Point, _ t: Double) -> Point {
    let mt = 1 - t
    let a = mt * mt * mt
    let b = 3 * mt * mt * t
    let c = 3 * mt * t * t
    let d = t * t * t
    return Point(
        a * p0.x + b * p1.x + c * p2.x + d * p3.x,
        a * p0.y + b * p1.y + c * p2.y + d * p3.y
    )
}

func cubicTangent(_ p0: Point, _ p1: Point, _ p2: Point, _ p3: Point, _ t: Double) -> Point {
    let mt = 1 - t
    return (p1 - p0) * (3 * mt * mt) + (p2 - p1) * (6 * mt * t) + (p3 - p2) * (3 * t * t)
}

extension BezierPath {

    var walked: [WalkedSegment] {
        var result: [WalkedSegment] = []
        var current = Point(0, 0)
        var start = Point(0, 0)
        for segment in segmentArray {
            switch segment {
            case let .move(to: p):
                result.append(.move(p))
                current = p
                start = p
            case let .line(to: p):
                result.append(.line(from: current, to: p))
                current = p
            case let .quadCurve(to: p, control: c):
                result.append(.quad(from: current, control: c, to: p))
                current = p
            case let .curve(to: p, control1: c1, control2: c2):
                result.append(.cubic(from: current, control1: c1, control2: c2, to: p))
                current = p
            case .close:
                result.append(.close(from: current, to: start))
                current = start
            }
        }
        return result
    }

    /// Points along every drawing segment, `perSegment + 1` each, endpoints included.
    func sampledPoints(perSegment: Int = 2000) -> [Point] {
        walked.filter(\.isDrawing).flatMap { segment in
            (0...perSegment).map { segment.point(at: Double($0) / Double(perSegment)) }
        }
    }

    /// The smallest box holding every point that defines the path, control
    /// points included. It always contains the curve, so it is a safe frame for
    /// drawing even when the library's own bounds are wrong.
    var controlBox: (min: Point, max: Point)? {
        let points = walked.flatMap(\.definingPoints)
        guard let first = points.first else { return nil }
        return points.reduce((first, first)) { box, p in
            (Point(min(box.0.x, p.x), min(box.0.y, p.y)), Point(max(box.1.x, p.x), max(box.1.y, p.y)))
        }
    }

    /// Approximate distance from `point` to the drawn path, by sampling.
    func approximateDistance(to point: Point, perSegment: Int = 2000) -> Double {
        var best = Double.infinity
        for segment in walked where segment.isDrawing {
            var previous = segment.point(at: 0)
            for i in 1...perSegment {
                let next = segment.point(at: Double(i) / Double(perSegment))
                best = min(best, point.distance(toSegmentFrom: previous, to: next))
                previous = next
            }
        }
        return best
    }
}

extension Point {

    func distance(toSegmentFrom a: Point, to b: Point) -> Double {
        let ab = b - a
        let lengthSquared = ab.x * ab.x + ab.y * ab.y
        guard lengthSquared > 0 else { return distance(to: a) }
        let t = max(0, min(1, ((x - a.x) * ab.x + (y - a.y) * ab.y) / lengthSquared))
        return distance(to: a + ab * t)
    }
}

/// Small, fast, seedable generator (Steele, Lea & Flood, 2014).
struct SplitMix64: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// This library's curve type. BezierKit also exports a `BezierCurve`, and the
/// module name is shadowed by the `BezierPath` struct, so files that import
/// BezierKit use this name instead.
typealias Curve = BezierCurve

extension Span where Element: Copyable {
    /// The elements copied into an `Array`, for tests that want collection APIs.
    var array: [Element] {
        Array(copying: self)
    }
}

/// The outline as filling sees it: every subpath closed.
func closedOutline(_ path: borrowing BezierPath) -> BezierPath {
    var closed = BezierPath()
    var open = false
    for segment in path.segmentArray {
        switch segment {
        case .move:
            if open { closed.close() }
            closed.append(segment)
            open = false
        case .close:
            closed.close()
            open = false
        default:
            closed.append(segment)
            open = true
        }
    }
    if open { closed.close() }
    return closed
}
