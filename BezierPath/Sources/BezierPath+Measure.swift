//
//  BezierPath+Measure.swift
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

//  Distance along a path: where a point a given distance along lies, which
//  way the path heads there, the part between two distances (to draw a path
//  on progressively, as SwiftUI's trim does), and points evenly spaced along
//  it (for text on a path or pattern brushes).
//
//  `PathMeasure` measures each curve once and keeps the running totals, so
//  each query is a binary search and a Newton solve on one curve.

/// A path measured along its length, for repeated queries by distance.
package struct PathMeasure: Sendable {

    struct Entry: Sendable {
        var arc: ArcLength
        /// The path segment that draws the curve.
        var segmentIndex: Int
        /// The distance along the path where the curve starts.
        var start: Double
        var subpath: Int
    }

    /// A point along the path.
    package struct Sample: Hashable, Sendable {
        package var distance: Double
        package var location: PathLocation
        package var point: Point
        /// The unit direction of travel.
        package var tangent: Point
    }

    private var entries: [Entry] = []
    /// Per subpath: whether it ends with Z, and its first entry.
    private var subpathClosed: [Bool] = []
    private var subpathFirst: [Int] = []

    /// The length of every drawing segment together.
    package private(set) var length = 0.0

    package init(_ path: borrowing some SegmentContainer & ~Copyable) {
        let segments = path.segments
        var current = Point.zero
        var start = Point.zero
        var subpath = -1
        var open = false
        func add(_ curve: BezierCurve, _ index: Int, into measure: inout PathMeasure) {
            if !open {
                subpath += 1
                measure.subpathClosed.append(false)
                measure.subpathFirst.append(measure.entries.count)
                open = true
            }
            guard !curve.isPoint else { return }
            let arc = ArcLength(curve)
            measure.entries.append(Entry(arc: arc, segmentIndex: index, start: measure.length, subpath: subpath))
            measure.length += arc.total
        }
        for i in 0..<segments.count {
            switch segments[i] {
            case let .move(to: p):
                current = p
                start = p
                open = false
            case let .line(to: p):
                add(BezierCurve(from: current, to: p), i, into: &self)
                current = p
            case let .quadCurve(to: p, control: c):
                add(BezierCurve(from: current, control: c, to: p), i, into: &self)
                current = p
            case let .curve(to: p, control1: c1, control2: c2):
                add(BezierCurve(from: current, control1: c1, control2: c2, to: p), i, into: &self)
                current = p
            case .close:
                if current != start { add(BezierCurve(from: current, to: start), i, into: &self) }
                if open { subpathClosed[subpath] = true }
                current = start
                open = false
            }
        }
    }

    /// The curve the distance falls on, and the parameter there.
    private func find(_ distance: Double) -> (entry: Int, t: Double)? {
        guard !entries.isEmpty else { return nil }
        let d = min(max(distance, 0), length)
        var lo = 0
        var hi = entries.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if entries[mid].start <= d { lo = mid } else { hi = mid - 1 }
        }
        let entry = entries[lo]
        return (lo, entry.arc.parameter(advancing: d - entry.start, from: 0))
    }

    /// Where on the path `distance` along it lies, clamped to the path.
    package func location(atDistance distance: Double) -> PathLocation? {
        guard let (k, t) = find(distance) else { return nil }
        return PathLocation(segmentIndex: entries[k].segmentIndex, t: t)
    }

    /// The point `distance` along the path, clamped to its ends.
    package func point(atDistance distance: Double) -> Point? {
        guard let (k, t) = find(distance) else { return nil }
        return entries[k].arc.curve.point(at: t)
    }

    /// The direction of travel `distance` along the path.
    package func tangent(atDistance distance: Double) -> Point? {
        guard let (k, t) = find(distance) else { return nil }
        return entries[k].arc.curve.tangent(at: t)
    }

    /// Points `spacing` apart along the path from its start, as far as its
    /// length reaches, walking each curve once.
    package func samples(spacing: Double) -> [Sample] {
        guard spacing > 0, !entries.isEmpty else { return [] }
        var result: [Sample] = []
        result.reserveCapacity(Int(length / spacing) + 1)
        var next = 0.0
        for entry in entries {
            let end = entry.start + entry.arc.total
            var t = 0.0
            var at = entry.start
            while next <= end + 1e-12 * max(length, 1) && next <= length {
                t = entry.arc.parameter(advancing: next - at, from: t)
                at = next
                let curve = entry.arc.curve
                result.append(
                    Sample(
                        distance: next,
                        location: PathLocation(segmentIndex: entry.segmentIndex, t: t),
                        point: curve.point(at: t),
                        tangent: curve.tangent(at: t)
                    )
                )
                next += spacing
            }
        }
        return result
    }

    /// `count` points evenly spaced from the path's start to its end.
    package func samples(count: Int) -> [Sample] {
        guard count > 0 else { return [] }
        guard count > 1 else { return samples(spacing: .infinity) }
        var result = samples(spacing: length / Double(count - 1))
        // Rounding may leave the end one short, or one over.
        if result.count > count { result.removeLast(result.count - count) }
        if result.count < count, let last = entries.last {
            let curve = last.arc.curve
            result.append(
                Sample(
                    distance: length,
                    location: PathLocation(segmentIndex: last.segmentIndex, t: 1),
                    point: curve.to,
                    tangent: curve.tangent(at: 1)
                )
            )
        }
        return result
    }
}

package extension SegmentContainer where Self: ~Copyable {

    /// The point `distance` along the path, clamped to its ends. For many
    /// queries, measure the path once with `PathMeasure`.
    func point(atDistance distance: Double) -> Point? {
        PathMeasure(self).point(atDistance: distance)
    }
}
