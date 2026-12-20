//
//  ContinuousCornerTests.swift
//  swift-bezier-path
//
//  Created by Simon Whitty on 21/12/26.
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

//  Rounded rectangles with `.continuous` corners: their shape, and a match
//  with SwiftUI's `RoundedRectangle` and `UnevenRoundedRectangle`.

@testable import SwiftDrawBezierPath
import Testing
#if canImport(SwiftUI)
import SwiftUI
#endif

struct ContinuousCornerTests {

    private func kinds(_ path: borrowing BezierPath) -> String {
        var kinds = ""
        for segment in path.segments.array {
            switch segment {
            case .move: kinds += "M"
            case .line: kinds += "L"
            case .quadCurve: kinds += "Q"
            case .curve: kinds += "C"
            case .close: kinds += "Z"
            }
        }
        return kinds
    }

    /// Each cubic as its four points, with the start taken from the
    /// segment before.
    private func cubics(_ path: borrowing BezierPath) -> [[Point]] {
        var result: [[Point]] = []
        var current = Point.zero
        var start = Point.zero
        for segment in path.segments.array {
            switch segment {
            case .move(let p): current = p; start = p
            case .line(let p): current = p
            case .quadCurve(let p, _): current = p
            case .curve(let p, let c1, let c2):
                result.append([current, c1, c2, p])
                current = p
            case .close: current = start
            }
        }
        return result
    }

    @Test
    func cornersReachAboutOneAndAHalfRadii() {
        let rect = Rect(min: Point(x: 0, y: 0), max: Point(x: 200, y: 100))
        var path = BezierPath()
        path.roundedRect(rect, radius: 20, style: .continuous)
        #expect(kinds(path) == "MLCCCLCCCLCCCLCCCZ")
        let ends = path.segments.array.compactMap(\.endPoint)
        let reach = 1.528665 * 20
        #expect(ends.first == Point(x: 200, y: 50))
        #expect(ends[1] == Point(x: 200, y: 100 - reach))
        #expect(abs(ends[4].x - (200 - reach)) < 1e-12 && ends[4].y == 100)
        #expect(abs(ends[5].x - reach) < 1e-12 && ends[5].y == 100)
    }

    @Test
    func squareCornersAreLines() {
        let rect = Rect(min: Point(x: 0, y: 0), max: Point(x: 40, y: 20))
        for radii in [Point(x: 0, y: 0), Point(x: 5, y: 0), Point(x: -3, y: 4), Point(x: .nan, y: 2)] {
            var square = BezierPath()
            square.roundedRect(rect, radii: radii, style: .continuous)
            #expect(kinds(square) == "MLLLLZ")
        }
    }

    @Test
    func circularIsTheDefault() {
        let rect = Rect(min: Point(x: 0, y: 0), max: Point(x: 40, y: 20))
        var plain = BezierPath()
        plain.roundedRect(rect, radius: 5)
        var circular = BezierPath()
        circular.roundedRect(rect, radius: 5, style: .circular)
        #expect(plain.segments.array == circular.segments.array)
        #expect(kinds(plain) == "MLCLCLCLCZ")
    }

    @Test
    func gallery() {
        let size = Point(x: 240, y: 160)
        let shapes: [(String, BezierPath.CornerRadii)] = [
            ("radius 36", .init(36)),
            ("radius 70, tightened to fit", .init(70)),
            ("elliptical 80 × 36", .init(Point(x: 80, y: 36))),
            (
                "corners 12, 0, 90 and 40, clockwise from top left",
                .init(
                    minXMinY: Point(x: 12, y: 12),
                    maxXMinY: .zero,
                    maxXMaxY: Point(x: 90, y: 90),
                    minXMaxY: Point(x: 40, y: 40)
                )
            ),
        ]
        var svg = SVGDocument("rounded rect · continuous corners")
        svg.note("Continuous corners green, circular ones with the same radii orange.")
        for (i, (name, radii)) in shapes.enumerated() {
            let origin = Point(x: Double(i % 2) * (size.x + 40), y: Double(i / 2) * (size.y + 40))
            let rect = Rect(min: origin, max: origin + size)
            var circular = BezierPath()
            circular.roundedRect(rect, cornerRadii: radii)
            var continuous = BezierPath()
            continuous.roundedRect(rect, cornerRadii: radii, style: .continuous)
            svg.path(
                continuous,
                style: .init(stroke: "#15803d", fill: "#22c55e", fillOpacity: 0.18, strokeWidth: 3),
                anatomy: false
            )
            svg.path(circular, style: .init(stroke: "#d97706", fill: nil, strokeWidth: 1.25), anatomy: false)
            svg.note("\(["Top left", "Top right", "Bottom left", "Bottom right"][i]): \(name).")
        }
        SVGOutput.write(svg, to: "roundedrect/continuous")
    }

    #if canImport(SwiftUI)
    /// The largest distance between matching cubic points of ours and
    /// SwiftUI's, leaving out the empty cubics SwiftUI draws at a square
    /// corner; infinity if the cubics don't pair up.
    private func distance(_ ours: borrowing BezierPath, _ theirs: SwiftUI.Path) -> Double {
        let theirs = cubics(BezierPath(theirs.cgPath)).filter { curve in
            curve.contains { $0 != curve[0] }
        }
        let ours = cubics(ours)
        guard ours.count == theirs.count else { return .infinity }
        var worst = 0.0
        for (a, b) in zip(ours, theirs) {
            for (p, q) in zip(a, b) { worst = max(worst, p.distance(to: q)) }
        }
        return worst
    }

    private static let rects = [
        CGRect(x: 0, y: 0, width: 100, height: 100), CGRect(x: 0, y: 0, width: 200, height: 100),
        CGRect(x: 30, y: -40, width: 60, height: 150), CGRect(x: 3.5, y: 7.25, width: 12, height: 9),
    ]

    @Test
    func matchesSwiftUIForOneRadius() {
        // SwiftUI's continuous corners changed in the 2026 releases; earlier ones differ at large radii
        guard #available(macOS 27, iOS 27, tvOS 27, watchOS 27, visionOS 27, *) else { return }
        for rect in Self.rects {
            let ours = Rect(rect)
            for radius in [0.5, 2, 5, 20, 30, 33, 40, 45, 50, 75, 200] {
                var path = BezierPath()
                path.roundedRect(ours, radius: radius, style: .continuous)
                let theirs = RoundedRectangle(cornerRadius: radius, style: .continuous).path(in: rect)
                #expect(distance(path, theirs) <= 2e-5, "\(rect) radius \(radius)")
            }
            for size in [
                CGSize(width: 40, height: 20), CGSize(width: 20, height: 40), CGSize(width: 80, height: 45),
                CGSize(width: 120, height: 40), CGSize(width: 300, height: 7),
            ] {
                var path = BezierPath()
                path.roundedRect(ours, radii: Point(x: size.width, y: size.height), style: .continuous)
                let theirs = RoundedRectangle(cornerSize: size, style: .continuous).path(in: rect)
                #expect(distance(path, theirs) <= 2e-5, "\(rect) corner size \(size)")
            }
        }
    }

    @Test
    func matchesSwiftUIForEachCorner() {
        let radii: [Double] = [0, 5, 20, 45, 70, 120]
        for rect in Self.rects {
            let ours = Rect(rect)
            for a in radii {
                for b in radii {
                    for c in radii {
                        for d in radii {
                            var path = BezierPath()
                            path.roundedRect(
                                ours,
                                cornerRadii: .init(
                                    minXMinY: Point(x: a, y: a),
                                    maxXMinY: Point(x: b, y: b),
                                    maxXMaxY: Point(x: c, y: c),
                                    minXMaxY: Point(x: d, y: d)
                                ),
                                style: .continuous
                            )
                            let theirs = UnevenRoundedRectangle(
                                topLeadingRadius: a,
                                bottomLeadingRadius: d,
                                bottomTrailingRadius: c,
                                topTrailingRadius: b,
                                style: .continuous
                            ).path(in: rect)
                            let error = distance(path, theirs)
                            if error > 2e-5 {
                                Issue.record(
                                    "\(rect) corners minXMinY \(a), maxXMinY \(b), maxXMaxY \(c), minXMaxY \(d): off by \(error)"
                                )
                            }
                        }
                    }
                }
            }
        }
    }
    #endif
}
