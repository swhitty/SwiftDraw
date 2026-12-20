//
//  PathFixture.swift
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

//  Named test paths. Every operation's tests can run over this catalog, and
//  every fixture is drawn to TestOutput/fixtures so you can see what it is.
//
//  Coordinates use SVG's y-down space, roughly within 0...200. "Clockwise"
//  means clockwise as drawn on screen.

import Foundation
import Testing
@testable import SwiftDrawBezierPath

struct PathFixture: Sendable, CustomTestStringConvertible {

    enum Kind: Sendable {
        case closed
        case open
        case multipleContours
        case selfIntersecting
        /// Special-case cubics: loops, cusps, collinear or degenerate control points.
        case specialCubic
        /// Contains quadratic segments.
        case quadratic
        /// Unusual structure: empty, zero length, repeated moves.
        case degenerate
        /// Nothing is drawn: no line, curve or close segment.
        case noDrawing
    }

    var name: String
    var data: String
    var kinds: Set<Kind>
    var notes: String

    var path: BezierPath {
        do {
            return try BezierPath(svgPathData: data)
        } catch {
            fatalError("Fixture \(name) has invalid path data: \(error)")
        }
    }

    var testDescription: String { name }

    static func named(_ name: String) -> PathFixture {
        guard let fixture = all.first(where: { $0.name == name }) else {
            fatalError("No fixture named \(name)")
        }
        return fixture
    }

    /// Fixtures that draw something, so bounds and intersections are defined.
    static var drawable: [PathFixture] {
        all.filter { !$0.kinds.contains(.noDrawing) }
    }

    static let all: [PathFixture] = [
        // MARK: Basic closed shapes
        PathFixture(
            name: "square",
            data: Shapes.rect(x: 50, y: 50, width: 100, height: 100),
            kinds: [.closed],
            notes: "Axis-aligned square, clockwise."
        ),
        PathFixture(
            name: "square-reversed",
            data: Shapes.rect(x: 50, y: 50, width: 100, height: 100, clockwise: false),
            kinds: [.closed],
            notes: "The same square, counter-clockwise."
        ),
        PathFixture(
            name: "triangle",
            data: "M 100 30 L 170 160 L 30 160 Z",
            kinds: [.closed],
            notes: "Triangle with a sloped edge on each side."
        ),
        PathFixture(
            name: "circle",
            data: Shapes.circle(cx: 100, cy: 100, r: 70),
            kinds: [.closed],
            notes: "Circle from four cubics, clockwise from 3 o'clock."
        ),
        PathFixture(
            name: "ellipse",
            data: Shapes.ellipse(cx: 100, cy: 100, rx: 80, ry: 45),
            kinds: [.closed],
            notes: "Ellipse from four cubics."
        ),
        PathFixture(
            name: "rounded-rect",
            data: Shapes.roundedRect(x: 30, y: 50, width: 140, height: 100, radius: 20),
            kinds: [.closed],
            notes: "Lines joined by corner cubics; tangents are continuous."
        ),
        PathFixture(
            name: "heart",
            data: """
                M 100 170 C 40 120 20 90 40 60 C 60 30 90 40 100 65 \
                C 110 40 140 30 160 60 C 180 90 160 120 100 170 Z
                """,
            kinds: [.closed],
            notes: "Curves meeting at sharp corners, top and bottom."
        ),

        // MARK: Open paths
        PathFixture(
            name: "line",
            data: "M 30 170 L 170 30",
            kinds: [.open],
            notes: "A single diagonal line."
        ),
        PathFixture(
            name: "zigzag",
            data: "M 20 150 L 60 50 L 100 150 L 140 50 L 180 150",
            kinds: [.open],
            notes: "Open polyline with sharp turns."
        ),
        PathFixture(
            name: "s-curve",
            data: "M 20 150 C 80 -20 120 220 180 50",
            kinds: [.open, .specialCubic],
            notes: "Cubic with an inflection point."
        ),
        PathFixture(
            name: "arch",
            data: "M 20 160 C 40 20 160 20 180 160",
            kinds: [.open],
            notes: "Symmetric arch; its top lies well inside the control points."
        ),
        PathFixture(
            name: "bounds-sample",
            data: "M 10 10 L 80 80 C 160 50 40 200 150 135",
            kinds: [.open],
            notes: "Original bounds sample: the curve dips below its end point."
        ),

        // MARK: Quadratics
        PathFixture(
            name: "quad-wave",
            data: "M 20 100 Q 60 20 100 100 Q 140 180 180 100",
            kinds: [.open, .quadratic],
            notes: "Two quadratics forming an S-shaped wave."
        ),
        PathFixture(
            name: "quad-blob",
            data: "M 100 30 Q 175 30 175 100 Q 175 170 100 170 Q 25 170 25 100 Q 25 30 100 30 Z",
            kinds: [.closed, .quadratic],
            notes: "A closed round shape made only of quadratics."
        ),
        PathFixture(
            name: "mixed-segments",
            data: "M 20 170 L 50 60 Q 90 10 120 70 C 140 120 170 20 185 90 L 175 175 Z",
            kinds: [.closed, .quadratic],
            notes: "Line, quadratic, cubic and close in one subpath."
        ),

        // MARK: Special cubics
        PathFixture(
            name: "cubic-loop",
            data: "M 40 160 C 220 20 -20 20 160 160",
            kinds: [.open, .specialCubic, .selfIntersecting],
            notes: "A single cubic that crosses itself."
        ),
        PathFixture(
            name: "cubic-cusp",
            data: "M 30 160 C 170 40 30 40 170 160",
            kinds: [.open, .specialCubic],
            notes: "A single cubic with a cusp: zero-length tangent at t = 0.5."
        ),
        PathFixture(
            name: "cubic-collinear-overshoot",
            data: "M 30 100 C 190 100 10 100 170 100",
            kinds: [.open, .specialCubic],
            notes: "Collinear control points out of order: the curve doubles back on itself."
        ),
        PathFixture(
            name: "cubic-degree-1",
            data: "M 30 100 C 80 100 130 100 180 100",
            kinds: [.open, .specialCubic],
            notes: "Evenly spaced collinear points: the cubic and squared terms vanish."
        ),
        PathFixture(
            name: "cubic-point",
            data: "M 100 100 C 100 100 100 100 100 100",
            kinds: [.open, .specialCubic, .degenerate],
            notes: "Every point equal: a cubic of zero length."
        ),

        // MARK: Multiple contours
        PathFixture(
            name: "donut",
            data: Shapes.circle(cx: 100, cy: 100, r: 70) + " "
                + Shapes.circle(cx: 100, cy: 100, r: 35, clockwise: false),
            kinds: [.closed, .multipleContours],
            notes: "Outer circle clockwise, inner counter-clockwise: a hole under both fill rules."
        ),
        PathFixture(
            name: "donut-same-winding",
            data: Shapes.circle(cx: 100, cy: 100, r: 70) + " "
                + Shapes.circle(cx: 100, cy: 100, r: 35),
            kinds: [.closed, .multipleContours],
            notes: "Both circles clockwise: filled under nonzero, a hole under evenodd."
        ),
        PathFixture(
            name: "nested-squares",
            data: Shapes.rect(x: 20, y: 20, width: 160, height: 160) + " "
                + Shapes.rect(x: 50, y: 50, width: 100, height: 100) + " "
                + Shapes.rect(x: 80, y: 80, width: 40, height: 40),
            kinds: [.closed, .multipleContours],
            notes: "Three nested squares, all clockwise."
        ),
        PathFixture(
            name: "two-squares",
            data: Shapes.rect(x: 20, y: 60, width: 70, height: 80) + " "
                + Shapes.rect(x: 110, y: 60, width: 70, height: 80),
            kinds: [.closed, .multipleContours],
            notes: "Two separate squares in one path."
        ),

        // MARK: Self-intersecting
        PathFixture(
            name: "pentagram",
            data: Shapes.star(cx: 100, cy: 100, r: 80, points: 5, step: 2),
            kinds: [.closed, .selfIntersecting],
            notes: "Five-pointed star: the centre is wound twice."
        ),
        PathFixture(
            name: "bowtie",
            data: "M 30 50 L 170 150 L 170 50 L 30 150 Z",
            kinds: [.closed, .selfIntersecting],
            notes: "Figure-eight: the two lobes wind in opposite directions."
        ),

        // MARK: Degenerate
        PathFixture(
            name: "empty",
            data: "",
            kinds: [.degenerate, .noDrawing],
            notes: "No segments at all."
        ),
        PathFixture(
            name: "move-only",
            data: "M 100 100",
            kinds: [.degenerate, .noDrawing],
            notes: "A single move with nothing drawn."
        ),
        PathFixture(
            name: "zero-length-line",
            data: "M 100 100 L 100 100",
            kinds: [.open, .degenerate],
            notes: "A line that starts and ends at the same point."
        ),
        PathFixture(
            name: "multiple-moves",
            data: "M 10 10 M 50 50 L 100 100 L 75 100 Z L 75 0",
            kinds: [.degenerate],
            notes: "Leading move with nothing drawn; drawing continues after Z from the subpath start."
        ),
    ]
}

/// Two paths for operations between paths: booleans now, clipping later.
struct PathPair: Sendable, CustomTestStringConvertible {
    var name: String
    var a: String
    var b: String
    var notes: String

    var pathA: BezierPath { PathFixture(name: name, data: a, kinds: [], notes: "").path }
    var pathB: BezierPath { PathFixture(name: name, data: b, kinds: [], notes: "").path }

    var testDescription: String { name }

    static let all: [PathPair] = [
        PathPair(
            name: "overlapping-squares",
            a: Shapes.rect(x: 30, y: 30, width: 100, height: 100),
            b: Shapes.rect(x: 70, y: 70, width: 100, height: 100),
            notes: "Partial overlap; edges cross at right angles."
        ),
        PathPair(
            name: "shared-edge-squares",
            a: Shapes.rect(x: 30, y: 50, width: 70, height: 100),
            b: Shapes.rect(x: 100, y: 50, width: 70, height: 100),
            notes: "Squares touching along a whole edge (x = 100)."
        ),
        PathPair(
            name: "overlapping-circles",
            a: Shapes.circle(cx: 80, cy: 100, r: 50),
            b: Shapes.circle(cx: 120, cy: 100, r: 50),
            notes: "Curves crossing curves."
        ),
        PathPair(
            name: "tangent-circles",
            a: Shapes.circle(cx: 60, cy: 100, r: 40),
            b: Shapes.circle(cx: 140, cy: 100, r: 40),
            notes: "Circles touching at a single point (100, 100)."
        ),
        PathPair(
            name: "identical-squares",
            a: Shapes.rect(x: 50, y: 50, width: 100, height: 100),
            b: Shapes.rect(x: 50, y: 50, width: 100, height: 100),
            notes: "Every edge coincides."
        ),
        PathPair(
            name: "contained-squares",
            a: Shapes.rect(x: 20, y: 20, width: 160, height: 160),
            b: Shapes.rect(x: 70, y: 70, width: 60, height: 60),
            notes: "B lies entirely inside A; no edges cross."
        ),
        PathPair(
            name: "disjoint-squares",
            a: Shapes.rect(x: 20, y: 60, width: 70, height: 80),
            b: Shapes.rect(x: 110, y: 60, width: 70, height: 80),
            notes: "No overlap at all."
        ),
        PathPair(
            name: "circle-over-square-corner",
            a: Shapes.rect(x: 30, y: 30, width: 110, height: 110),
            b: Shapes.circle(cx: 140, cy: 140, r: 45),
            notes: "Curve crossing two lines; the circle centre sits on the square's corner."
        ),
        PathPair(
            name: "opposite-winding-overlap",
            a: Shapes.rect(x: 30, y: 30, width: 100, height: 100),
            b: Shapes.rect(x: 70, y: 70, width: 100, height: 100, clockwise: false),
            notes: "Overlapping squares wound in opposite directions."
        ),
    ]
}

/// Builders for fixture path data.
enum Shapes {

    /// Control point distance for a quarter circle of radius 1 drawn as a cubic.
    static let kappa = 0.5522847498307936

    static func rect(x: Double, y: Double, width: Double, height: Double, clockwise: Bool = true) -> String {
        let (l, t, r, b) = (svgNumber(x), svgNumber(y), svgNumber(x + width), svgNumber(y + height))
        return clockwise
            ? "M \(l) \(t) L \(r) \(t) L \(r) \(b) L \(l) \(b) Z"
            : "M \(l) \(t) L \(l) \(b) L \(r) \(b) L \(r) \(t) Z"
    }

    static func circle(cx: Double, cy: Double, r: Double, clockwise: Bool = true) -> String {
        ellipse(cx: cx, cy: cy, rx: r, ry: r, clockwise: clockwise)
    }

    static func ellipse(cx: Double, cy: Double, rx: Double, ry: Double, clockwise: Bool = true) -> String {
        let kx = kappa * rx
        let ky = kappa * ry
        // Clockwise on screen (y down) runs 3 → 6 → 9 → 12 o'clock.
        let s: Double = clockwise ? 1 : -1
        let points: [(Double, Double)] = [
            (cx + rx, cy),
            (cx + rx, cy + s * ky), (cx + kx, cy + s * ry), (cx, cy + s * ry),
            (cx - kx, cy + s * ry), (cx - rx, cy + s * ky), (cx - rx, cy),
            (cx - rx, cy - s * ky), (cx - kx, cy - s * ry), (cx, cy - s * ry),
            (cx + kx, cy - s * ry), (cx + rx, cy - s * ky), (cx + rx, cy),
        ]
        return path(move: points[0], cubics: Array(points.dropFirst()))
    }

    static func roundedRect(x: Double, y: Double, width: Double, height: Double, radius r: Double) -> String {
        let k = kappa * r
        let (l, t, rt, b) = (x, y, x + width, y + height)
        func p(_ x: Double, _ y: Double) -> String { "\(svgNumber(x)) \(svgNumber(y))" }
        return [
            "M \(p(l + r, t))",
            "L \(p(rt - r, t))",
            "C \(p(rt - r + k, t)) \(p(rt, t + r - k)) \(p(rt, t + r))",
            "L \(p(rt, b - r))",
            "C \(p(rt, b - r + k)) \(p(rt - r + k, b)) \(p(rt - r, b))",
            "L \(p(l + r, b))",
            "C \(p(l + r - k, b)) \(p(l, b - r + k)) \(p(l, b - r))",
            "L \(p(l, t + r))",
            "C \(p(l, t + r - k)) \(p(l + r - k, t)) \(p(l + r, t))",
            "Z",
        ].joined(separator: " ")
    }

    /// A star polygon visiting every `step`th of `points` vertices, starting at the top.
    static func star(cx: Double, cy: Double, r: Double, points: Int, step: Int) -> String {
        let vertices = (0..<points).map { i -> String in
            let index = (i * step) % points
            let angle = -Double.pi / 2 + 2 * Double.pi * Double(index) / Double(points)
            let x = ((cx + r * cos(angle)) * 100).rounded() / 100
            let y = ((cy + r * sin(angle)) * 100).rounded() / 100
            return "\(svgNumber(x)) \(svgNumber(y))"
        }
        return "M " + vertices.joined(separator: " L ") + " Z"
    }

    private static func path(move: (Double, Double), cubics: [(Double, Double)]) -> String {
        func p(_ point: (Double, Double)) -> String { "\(svgNumber(point.0)) \(svgNumber(point.1))" }
        var parts = ["M \(p(move))"]
        for i in stride(from: 0, to: cubics.count, by: 3) {
            parts.append("C \(p(cubics[i])) \(p(cubics[i + 1])) \(p(cubics[i + 2]))")
        }
        parts.append("Z")
        return parts.joined(separator: " ")
    }
}
