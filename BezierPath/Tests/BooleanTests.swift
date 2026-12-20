//
//  BooleanTests.swift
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

//  Booleans, normalization and components, checked point by point against
//  containment in the operands, and by areas, which must add up exactly:
//  |A ∪ B| + |A ∩ B| = |A| + |B|.

@testable import SwiftDrawBezierPath
import Testing

struct BooleanTests {

    enum Operation: String, CaseIterable, Sendable, CustomTestStringConvertible {
        case union
        case intersection
        case subtracting
        case symmetricDifference = "xor"

        var testDescription: String { rawValue }

        func apply(_ a: borrowing BezierPath, _ b: borrowing BezierPath, _ rule: BezierPath.FillRule) -> BezierPath {
            switch self {
            case .union: a.union(b, fillRule: rule)
            case .intersection: a.intersection(b, fillRule: rule)
            case .subtracting: a.subtracting(b, fillRule: rule)
            case .symmetricDifference: a.symmetricDifference(b, fillRule: rule)
            }
        }

        func expected(_ inA: Bool, _ inB: Bool) -> Bool {
            switch self {
            case .union: inA || inB
            case .intersection: inA && inB
            case .subtracting: inA && !inB
            case .symmetricDifference: inA != inB
            }
        }
    }

    static let rules: [BezierPath.FillRule] = [.nonZero, .evenOdd, .positive, .negative]

    /// Random points around both paths, away from both outlines.
    private func probes(_ a: borrowing BezierPath, _ b: borrowing BezierPath, count: Int, seed: UInt64) -> [Point] {
        let boxes = [a.controlBox, b.controlBox].compactMap { $0 }
        guard !boxes.isEmpty else { return [] }
        let box = (
            min: Point(boxes.map(\.min.x).min()!, boxes.map(\.min.y).min()!),
            max: Point(boxes.map(\.max.x).max()!, boxes.map(\.max.y).max()!)
        )
        let outlineA = closedOutline(a)
        let outlineB = closedOutline(b)
        var rng = SplitMix64(seed: seed)
        var points: [Point] = []
        while points.count < count {
            let p = Point(
                Double.random(in: (box.min.x - 20)...(box.max.x + 20), using: &rng),
                Double.random(in: (box.min.y - 20)...(box.max.y + 20), using: &rng)
            )
            if let near = outlineA.project(p), near.distance < 1e-3 { continue }
            if let near = outlineB.project(p), near.distance < 1e-3 { continue }
            points.append(p)
        }
        return points
    }

    /// Signed area, closing open subpaths as filling does.
    private func area(_ path: borrowing BezierPath) -> Double {
        var total = 0.0
        path.forEachCurve(closingOpenSubpaths: true) { _, curve in
            total += curve.signedAreaContribution
        }
        return total
    }

    // MARK: Booleans

    @Test(arguments: PathPair.all, Operation.allCases)
    func matchesContainment(_ pair: PathPair, _ operation: Operation) {
        let a = pair.pathA
        let b = pair.pathB
        let points = probes(a, b, count: 400, seed: 7)
        for rule in Self.rules {
            let result = operation.apply(a, b, rule)
            for p in points {
                let expected = operation.expected(a.contains(p, fillRule: rule), b.contains(p, fillRule: rule))
                let winding = result.windingNumber(at: p)
                #expect(winding == (expected ? 1 : 0), "\(p) \(rule)")
            }
        }
    }

    @Test(arguments: PathPair.all)
    func areasAddUp(_ pair: PathPair) {
        let a = pair.pathA
        let b = pair.pathB
        for rule in Self.rules {
            let areaA = area(a.normalized(fillRule: rule))
            let areaB = area(b.normalized(fillRule: rule))
            let union = area(a.union(b, fillRule: rule))
            let intersection = area(a.intersection(b, fillRule: rule))
            let difference = area(a.subtracting(b, fillRule: rule))
            let xor = area(a.symmetricDifference(b, fillRule: rule))
            let tolerance = 1e-6 * max(areaA, areaB, 1)
            #expect(abs(union + intersection - areaA - areaB) <= tolerance, "\(rule)")
            #expect(abs(difference - (areaA - intersection)) <= tolerance, "\(rule)")
            #expect(abs(xor - (union - intersection)) <= tolerance, "\(rule)")
            #expect(intersection >= -tolerance)
        }
    }

    @Test
    func squareAreasAreExact() {
        let pair = PathPair.all.first { $0.name == "overlapping-squares" }!
        let a = pair.pathA
        let b = pair.pathB
        #expect(abs(area(a.union(b)) - 16_400) < 1e-9)
        #expect(abs(area(a.intersection(b)) - 3_600) < 1e-9)
        #expect(abs(area(a.subtracting(b)) - 6_400) < 1e-9)
        #expect(abs(area(a.symmetricDifference(b)) - 12_800) < 1e-9)
    }

    @Test
    func curvesStayCurves() {
        let pair = PathPair.all.first { $0.name == "overlapping-circles" }!
        let a = pair.pathA
        let b = pair.pathB
        for operation in Operation.allCases {
            let result = operation.apply(a, b, .nonZero)
            var lines = 0
            var cubics = 0
            for segment in result.segmentArray {
                switch segment {
                case .line: lines += 1
                case .curve: cubics += 1
                default: break
                }
            }
            #expect(lines == 0, "\(operation)")
            // Each circle is four cubics; pieces of one cubic are joined back.
            #expect(cubics > 0 && cubics <= (operation == .symmetricDifference ? 16 : 8), "\(operation)")
        }
    }

    @Test
    func coincidentEdgesLeaveNoSeam() {
        let shared = PathPair.all.first { $0.name == "shared-edge-squares" }!
        let union = shared.pathA.union(shared.pathB)
        let loops = union.subpaths
        #expect(loops.count == 1)
        #expect(abs(area(union) - 14_000) < 1e-9)

        let identical = PathPair.all.first { $0.name == "identical-squares" }!
        let same = identical.pathA.union(identical.pathB)
        #expect(abs(area(same) - 10_000) < 1e-9)
        let nothing = identical.pathA.subtracting(identical.pathB).isEmpty
        #expect(nothing)
    }

    /// A tangle of lines, quadratics and cubics in two subpaths.
    private func randomWalk(seed: UInt64, count: Int = 40, origin: Point = .zero) -> BezierPath {
        var rng = SplitMix64(seed: seed)
        func random() -> Point {
            Point(
                origin.x + Double.random(in: 0...200, using: &rng),
                origin.y + Double.random(in: 0...200, using: &rng)
            )
        }
        var path = BezierPath()
        path.move(to: random())
        for i in 0..<count {
            switch i % 3 {
            case 0: path.line(to: random())
            case 1: path.quadCurve(to: random(), control: random())
            default: path.curve(to: random(), control1: random(), control2: random())
            }
            if i == count / 2 { path.move(to: random()) }
        }
        return path
    }

    /// The banded index against summing every curve, at random heights and
    /// at the curves' own end point heights, where the half-open rule bites.
    @Test
    func windingIndexMatchesBruteForce() {
        for seed in [1, 2, 3] as [UInt64] {
            let a = randomWalk(seed: seed)
            let b = randomWalk(seed: seed + 100, origin: Point(30, 20))
            var table = CurveTable()
            table.append(a, operand: 0, closingOpenSubpaths: true)
            table.append(b, operand: 1, closingOpenSubpaths: true)
            let index = WindingIndex(table)
            var rng = SplitMix64(seed: seed)
            var heights = table.entries.flatMap { [$0.curve.from.y, $0.curve.to.y, $0.box.minY, $0.box.maxY] }
            for _ in 0..<500 { heights.append(Double.random(in: -10...240, using: &rng)) }
            for y in heights {
                let p = Point(Double.random(in: -10...240, using: &rng), y)
                var expected = (0, 0)
                for entry in table.entries {
                    let step = WindingRay.curve(entry.curve, p)
                    if entry.operand == 0 { expected.0 += step } else { expected.1 += step }
                }
                let found = index.windings(at: p)
                #expect(found == expected, "\(p)")
            }
        }
    }

    @Test(arguments: Operation.allCases)
    func randomWalksMatchContainment(_ operation: Operation) {
        for seed in [1, 2, 3] as [UInt64] {
            let a = randomWalk(seed: seed)
            let b = randomWalk(seed: seed + 100, origin: Point(30, 20))
            let points = probes(a, b, count: 300, seed: seed)
            for rule in Self.rules {
                let result = operation.apply(a, b, rule)
                var wrong = 0
                for p in points {
                    let expected = operation.expected(a.contains(p, fillRule: rule), b.contains(p, fillRule: rule))
                    if result.windingNumber(at: p) != (expected ? 1 : 0) { wrong += 1 }
                }
                #expect(wrong == 0, "seed \(seed) \(rule)")
            }
        }
    }

    // MARK: Normalization and components

    @Test(arguments: PathFixture.drawable)
    func normalizedMatchesFill(_ fixture: PathFixture) {
        let path = fixture.path
        let points = probes(path, BezierPath(), count: 300, seed: 11)
        for rule in Self.rules {
            let normalized = path.normalized(fillRule: rule)
            for p in points {
                let winding = normalized.windingNumber(at: p)
                #expect(winding == (path.contains(p, fillRule: rule) ? 1 : 0), "\(p) \(rule)")
            }
        }
    }

    static let componentCounts: [String: Int] = [
        "pentagram": 1,
        "bowtie": 2,
        "donut": 1,
    ]

    @Test(arguments: PathFixture.drawable)
    func componentsCoverTheFill(_ fixture: PathFixture) {
        let path = fixture.path
        let components = path.componentsSeparated()
        if let expected = Self.componentCounts[fixture.name] {
            #expect(components.count == expected)
        }
        var total = 0.0
        for i in components.indices {
            let part = area(components[i])
            #expect(part > 0)
            total += part
        }
        let whole = area(path.normalized())
        #expect(abs(total - whole) <= 1e-6 * max(abs(whole), 1))

        // Every point inside lies in exactly one component.
        for p in probes(path, BezierPath(), count: 200, seed: 5) {
            var count = 0
            for i in components.indices where components[i].contains(p) { count += 1 }
            #expect(count == (path.contains(p) ? 1 : 0), "\(p)")
        }
    }

    @Test
    func disjointPartsAreSeparate() {
        let disjoint = PathPair.all.first { $0.name == "disjoint-squares" }!
        #expect(disjoint.pathA.union(disjoint.pathB).componentsSeparated().count == 2)
        let tangent = PathPair.all.first { $0.name == "tangent-circles" }!
        #expect(tangent.pathA.union(tangent.pathB).componentsSeparated().count == 2)
        let contained = PathPair.all.first { $0.name == "contained-squares" }!
        let frame = contained.pathA.subtracting(contained.pathB)
        let parts = frame.componentsSeparated()
        #expect(parts.count == 1)
        #expect(parts[0].subpaths.count == 2)
    }

    // MARK: Gallery

    @Test(arguments: PathPair.all)
    func gallery(_ pair: PathPair) {
        let a = pair.pathA
        let b = pair.pathB
        for operation in Operation.allCases {
            let result = operation.apply(a, b, .nonZero)
            var svg = SVGDocument("\(operation.rawValue) · \(pair.name)")
            svg.note(pair.notes)
            svg.note("A is blue, B orange; the result is green, with its curves' anatomy.")
            svg.path(a, style: .subject, anatomy: false)
            svg.path(b, style: .other, anatomy: false)
            svg.path(result, style: .result)
            SVGOutput.write(svg, to: "boolean/\(pair.name)-\(operation.rawValue)")
        }
    }

    @Test(arguments: PathFixture.drawable)
    func normalizedGallery(_ fixture: PathFixture) {
        let path = fixture.path
        for rule in [BezierPath.FillRule.nonZero, .evenOdd] {
            let name = rule == .nonZero ? "nonzero" : "evenodd"
            var svg = SVGDocument("normalized (\(name)) · \(fixture.name)")
            svg.note("The fill (blue) outlined again without crossings (green).")
            svg.path(path, style: .subject, fillRule: rule == .nonZero ? .nonzero : .evenodd, anatomy: false)
            svg.path(path.normalized(fillRule: rule), style: .result)
            SVGOutput.write(svg, to: "normalized/\(fixture.name)-\(name)")
        }
    }
}
