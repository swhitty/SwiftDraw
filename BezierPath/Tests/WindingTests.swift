//
//  WindingTests.swift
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

//  Winding numbers and containment, checked against CGPath and against an
//  independent winding number summed from angles along a dense polyline.

@testable import SwiftDrawBezierPath
import Testing
import Foundation

#if canImport(CoreGraphics)
import CoreGraphics
#endif

struct WindingTests {

    /// Random points around the path, skipping those within `margin` of the
    /// outline (closing lines included), where answers may fairly differ.
    private func probes(_ path: borrowing BezierPath, count: Int, seed: UInt64, margin: Double = 1e-3) -> [Point] {
        guard let box = path.controlBox else { return [] }
        var rng = SplitMix64(seed: seed)
        let closed = closedOutline(path)
        var points: [Point] = []
        while points.count < count {
            let p = Point(
                Double.random(in: (box.min.x - 20)...(box.max.x + 20), using: &rng),
                Double.random(in: (box.min.y - 20)...(box.max.y + 20), using: &rng)
            )
            let found = closed.project(p)
            if let projection = found, projection.distance < margin { continue }
            points.append(p)
        }
        return points
    }

    /// Winding number from the total angle the outline turns through around
    /// `point`, along a dense polyline: independent of the ray casting.
    private func angleWinding(_ path: borrowing BezierPath, _ point: Point) -> Int {
        var total = 0.0
        let closed = closedOutline(path)
        let subpaths = closed.subpaths
        for index in subpaths.indices {
            let samples = subpaths[index].sampledPoints(perSegment: 400)
            guard samples.count > 1 else { continue }
            for (a, b) in zip(samples, samples.dropFirst() + [samples[0]]) {
                let u = a - point
                let v = b - point
                total += atan2(u.cross(v), u.dot(v))
            }
        }
        return Int((total / (2 * .pi)).rounded())
    }

    #if canImport(CoreGraphics)
    @Test(arguments: PathFixture.drawable)
    func matchesCoreGraphics(_ fixture: PathFixture) {
        let path = fixture.path
        let cgPath = path.cgPath
        for p in probes(path, count: 400, seed: 3) {
            for rule in [BezierPath.FillRule.nonZero, .evenOdd] {
                #expect(
                    path.contains(p, fillRule: rule) == cgPath.contains(p.cgPoint, using: CGPathFillRule(rule)!),
                    "\(p) \(rule)"
                )
            }
        }
    }
    #endif

    @Test(arguments: PathFixture.drawable)
    func windingMatchesAngleSum(_ fixture: PathFixture) {
        let path = fixture.path
        for p in probes(path, count: 60, seed: 5, margin: 0.05) {
            #expect(path.windingNumber(at: p) == angleWinding(path, p), "\(p)")
        }
    }

    /// A tangle of lines, quadratics and cubics in two open subpaths.
    private func randomWalk(seed: UInt64) -> BezierPath {
        var rng = SplitMix64(seed: seed)
        func random() -> Point {
            Point(Double.random(in: 0...400, using: &rng), Double.random(in: 0...400, using: &rng))
        }
        var path = BezierPath()
        path.move(to: random())
        for i in 0..<60 {
            switch i % 3 {
            case 0: path.line(to: random())
            case 1: path.quadCurve(to: random(), control: random())
            default: path.curve(to: random(), control1: random(), control2: random())
            }
            if i == 30 { path.move(to: random()) }
        }
        return path
    }

    #if canImport(CoreGraphics)
    @Test
    func randomWalksMatchCoreGraphics() {
        for seed in [1, 2, 3] as [UInt64] {
            let path = randomWalk(seed: seed)
            // CGPath.contains mishandles an open subpath followed by a move:
            // its answers disagree with its own rendered fill (see below).
            // With every subpath closed explicitly, it agrees.
            let cgPath = closedOutline(path).cgPath
            let points = probes(path, count: 400, seed: seed + 10)
            for p in points.prefix(60) {
                #expect(path.windingNumber(at: p) == angleWinding(path, p), "\(p)")
            }
            for p in points {
                for rule in [BezierPath.FillRule.nonZero, .evenOdd] {
                    #expect(
                        path.contains(p, fillRule: rule) == cgPath.contains(p.cgPoint, using: CGPathFillRule(rule)!),
                        "\(p) \(rule)"
                    )
                }
            }
        }
    }

    /// Against what CoreGraphics actually paints: fill each random walk into
    /// a bitmap and read the pixels, away from the outline.
    @Test
    func randomWalksMatchRenderedFill() {
        let size = 440
        for seed in [1, 2, 3] as [UInt64] {
            let path = randomWalk(seed: seed)
            for rule in [BezierPath.FillRule.nonZero, .evenOdd] {
                let context = unsafe CGContext(
                    data: nil,
                    width: size,
                    height: size,
                    bitsPerComponent: 8,
                    bytesPerRow: size,
                    space: CGColorSpaceCreateDeviceGray(),
                    bitmapInfo: CGImageAlphaInfo.none.rawValue
                )!
                context.setShouldAntialias(false)
                context.translateBy(x: 20, y: 20)
                context.addPath(path.cgPath)
                context.setFillColor(gray: 1, alpha: 1)
                context.fillPath(using: CGPathFillRule(rule)!)
                let pixels = unsafe context.data!.assumingMemoryBound(to: UInt8.self)

                var checked = 0
                for p in probes(path, count: 600, seed: seed + 20, margin: 2) {
                    // Bitmap rows run from the top; y runs up.
                    let column = Int(p.x + 20)
                    let row = size - 1 - Int(p.y + 20)
                    guard column >= 0, column < size, row >= 0, row < size else { continue }
                    let filled = unsafe pixels[row * size + column] > 127
                    #expect(path.contains(p, fillRule: rule) == filled, "\(p) \(rule)")
                    checked += 1
                }
                #expect(checked > 400)
            }
        }
    }
    #endif

    /// The ray runs along horizontal edges and through vertices: the
    /// half-open rule must count each crossing once.
    @Test
    func raysThroughVerticesAndEdges() {
        let diamond = PathFixture(name: "", data: "M 50 0 L 100 50 L 50 100 L 0 50 Z", kinds: [], notes: "").path
        #expect(diamond.windingNumber(at: Point(50, 50)) != 0)
        #expect(diamond.windingNumber(at: Point(-10, 50)) == 0)
        #expect(diamond.windingNumber(at: Point(150, 50)) == 0)
        #expect(diamond.windingNumber(at: Point(10, 0)) == 0)

        let stairs = PathFixture(name: "", data: "M 0 0 L 40 0 L 40 20 L 80 20 L 80 60 L 0 60 Z", kinds: [], notes: "")
            .path
        #expect(stairs.windingNumber(at: Point(20, 20)) != 0)
        #expect(stairs.windingNumber(at: Point(-5, 20)) == 0)
        #expect(stairs.windingNumber(at: Point(60, 10)) == 0)
        #expect(stairs.windingNumber(at: Point(60, 40)) != 0)
    }

    static let pathContainment: [String: (aContainsB: Bool, bContainsA: Bool)] = [
        "overlapping-squares": (false, false),
        "overlapping-circles": (false, false),
        "contained-squares": (true, false),
        "disjoint-squares": (false, false),
        "circle-over-square-corner": (false, false),
        "opposite-winding-overlap": (false, false),
    ]

    @Test(arguments: PathPair.all)
    func pathContainment(_ pair: PathPair) {
        guard let expected = Self.pathContainment[pair.name] else { return }
        let a = pair.pathA
        let b = pair.pathB
        let aContainsB = a.contains(b)
        let bContainsA = b.contains(a)
        #expect(aContainsB == expected.aContainsB)
        #expect(bContainsA == expected.bContainsA)
    }

    /// Positive and negative count only loops wound one way: the sum of
    /// angles decides.
    @Test(arguments: PathFixture.drawable)
    func signedRulesFollowTheWinding(_ fixture: PathFixture) {
        let path = fixture.path
        for p in probes(path, count: 200, seed: 31) {
            let winding = path.windingNumber(at: p)
            #expect(path.contains(p, fillRule: .positive) == (winding > 0))
            #expect(path.contains(p, fillRule: .negative) == (winding < 0))
        }
    }

    @Test
    func holesAreNotContained() {
        let donut = PathFixture(
            name: "",
            data: Shapes.circle(cx: 100, cy: 100, r: 80) + " "
                + Shapes.circle(cx: 100, cy: 100, r: 30, clockwise: false),
            kinds: [],
            notes: ""
        ).path
        let inHole = PathFixture(name: "", data: Shapes.rect(x: 90, y: 90, width: 20, height: 20), kinds: [], notes: "")
            .path
        let inRing = PathFixture(
            name: "",
            data: Shapes.rect(x: 140, y: 90, width: 20, height: 20),
            kinds: [],
            notes: ""
        ).path
        let aroundHole = PathFixture(
            name: "",
            data: Shapes.rect(x: 60, y: 60, width: 80, height: 80),
            kinds: [],
            notes: ""
        ).path
        let holeContained = donut.contains(inHole)
        let ringContained = donut.contains(inRing)
        // Its outline lies in the ring, but the hole lies inside it.
        let aroundContained = donut.contains(aroundHole)
        #expect(!holeContained)
        #expect(ringContained)
        #expect(!aroundContained)
    }

    @Test(arguments: PathFixture.drawable)
    func containmentGallery(_ fixture: PathFixture) {
        let path = fixture.path
        guard let box = path.controlBox else { return }
        let rules: [(BezierPath.FillRule, String)] = [
            (.nonZero, "nonzero"), (.evenOdd, "evenodd"), (.positive, "positive"), (.negative, "negative"),
        ]
        for (rule, name) in rules {
            var svg = SVGDocument("contains (\(name)) · \(fixture.name)")
            svg.note("Grid points inside the fill are red; outside are grey.")
            // SVG has no signed rules: the shading is the even-odd fill.
            svg.path(
                path,
                style: .subject,
                fillRule: rule == .nonZero ? .nonzero : .evenodd,
                anatomy: rule == .positive || rule == .negative
            )
            for i in 0...24 {
                for j in 0...24 {
                    let p = Point(
                        box.min.x - 10 + (box.max.x - box.min.x + 20) * Double(i) / 24,
                        box.min.y - 10 + (box.max.y - box.min.y + 20) * Double(j) / 24
                    )
                    svg.point(p, style: path.contains(p, fillRule: rule) ? .marker : .outsideMarker)
                }
            }
            SVGOutput.write(svg, to: "contains/\(fixture.name)-\(name)")
        }
    }
}

extension SVGDocument.Style {
    /// Points outside a fill.
    static let outsideMarker = SVGDocument.Style(stroke: "#ffffff", fill: "#9ca3af", fillOpacity: 1, strokeWidth: 1)
}
