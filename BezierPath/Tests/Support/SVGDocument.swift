//
//  SVGDocument.swift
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

//  Test-only: draws paths, bounds, lines and points into an SVG for eyeballing.

import Foundation
@testable import SwiftDrawBezierPath

struct SVGDocument {

    struct Style: Sendable {
        var stroke: String
        var fill: String?
        var fillOpacity = 0.22
        var strokeWidth = 2.0
        var dashed = false

        /// The path under test.
        static let subject = Style(stroke: "#1f6feb", fill: "#1f6feb")
        /// A second operand, such as a clip or the other side of a boolean.
        static let other = Style(stroke: "#d97706", fill: "#f59e0b")
        /// The output of an operation.
        static let result = Style(stroke: "#15803d", fill: "#22c55e", fillOpacity: 0.45, strokeWidth: 2.5)
        /// Outline only.
        static let outline = Style(stroke: "#111827", fill: nil)
        /// Bounds, probe lines and other annotations.
        static let guide = Style(stroke: "#dc2626", fill: nil, strokeWidth: 1.5, dashed: true)
        /// Points of interest, such as intersections.
        static let marker = Style(stroke: "#ffffff", fill: "#dc2626", fillOpacity: 1, strokeWidth: 1.5)
    }

    enum FillRule: String, Sendable {
        case nonzero
        case evenodd
    }

    private enum Element {
        /// Segments rather than the `~Copyable` path, so elements can live in an array.
        case path([BezierPath.Segment], Style, FillRule, anatomy: Bool)
        case rect(min: Point, max: Point, Style)
        case line(Point, Point, Style)
        case point(Point, Style, label: String?)
    }

    var title: String
    private var notes: [String] = []
    private var elements: [Element] = []

    init(_ title: String) {
        self.title = title
    }

    /// Draws a path. With `anatomy`, also draws control handles, on-curve
    /// points, the start of each subpath and an arrow showing each segment's direction.
    mutating func path(
        _ path: borrowing BezierPath,
        style: Style = .subject,
        fillRule: FillRule = .nonzero,
        anatomy: Bool = true
    ) {
        elements.append(.path(path.segments.array, style, fillRule, anatomy: anatomy))
    }

    mutating func rect(_ rect: Rect, style: Style = .guide) {
        elements.append(.rect(min: rect.min, max: rect.max, style))
    }

    mutating func line(from: Point, to: Point, style: Style = .guide) {
        elements.append(.line(from, to, style))
    }

    mutating func point(_ point: Point, label: String? = nil, style: Style = .marker) {
        elements.append(.point(point, style, label: label))
    }

    /// A line of text shown under the title.
    mutating func note(_ text: String) {
        notes.append(text)
    }

    // MARK: Rendering

    func render() -> String {
        let frame = Frame(contentBox: contentBox(), captionLines: 1 + notes.count)
        var out = SVGWriter(frame: frame)

        out.open(title: title, notes: notes, paths: pathData())
        out.grid()
        for element in elements {
            switch element {
            case let .path(segments, style, rule, anatomy):
                let path = BezierPath(segments: segments)
                out.path(path, style: style, fillRule: rule)
                if anatomy {
                    out.anatomy(of: path, color: style.stroke)
                }
            case let .rect(min, max, style):
                out.rect(min: min, max: max, style: style)
            case let .line(from, to, style):
                out.line(from: from, to: to, style: style)
            case let .point(p, style, label):
                out.point(p, style: style, label: label)
            }
        }
        out.caption(title: title, notes: notes)
        return out.close()
    }

    private func contentBox() -> (min: Point, max: Point) {
        var points: [Point] = []
        for element in elements {
            switch element {
            case let .path(segments, _, _, _):
                points += BezierPath(segments: segments).walked.flatMap(\.definingPoints)
            case let .rect(min, max, _):
                points += [min, max]
            case let .line(from, to, _):
                points += [from, to]
            case let .point(p, _, _):
                points.append(p)
            }
        }
        let finite = points.filter { $0.x.isFinite && $0.y.isFinite }
        guard let first = finite.first else {
            return (Point(0, 0), Point(100, 100))
        }
        return finite.reduce((first, first)) { box, p in
            (Point(min(box.0.x, p.x), min(box.0.y, p.y)), Point(max(box.1.x, p.x), max(box.1.y, p.y)))
        }
    }

    private func pathData() -> [String] {
        elements.compactMap {
            if case let .path(segments, _, _, _) = $0 { return BezierPath(segments: segments).svgPathData }
            return nil
        }
    }
}

/// The visible region and the sizes derived from it.
private struct Frame {
    var x: Double
    var y: Double
    var width: Double
    var height: Double
    /// Top of the drawing area, below the caption.
    var contentTop: Double
    /// One percent of the content size: markers and text scale with it.
    var unit: Double
    var lineHeight: Double

    init(contentBox box: (min: Point, max: Point), captionLines: Int) {
        var (minX, minY, maxX, maxY) = (box.min.x, box.min.y, box.max.x, box.max.y)
        let minimumSize = 40.0
        if maxX - minX < minimumSize {
            let c = (minX + maxX) / 2
            (minX, maxX) = (c - minimumSize / 2, c + minimumSize / 2)
        }
        if maxY - minY < minimumSize {
            let c = (minY + maxY) / 2
            (minY, maxY) = (c - minimumSize / 2, c + minimumSize / 2)
        }
        let size = max(maxX - minX, maxY - minY)
        let margin = size * 0.08
        unit = size / 100
        lineHeight = unit * 4.6
        let caption = Double(captionLines) * lineHeight + unit * 3

        x = minX - margin
        contentTop = minY - margin
        y = contentTop - caption
        width = maxX - minX + 2 * margin
        height = maxY - minY + 2 * margin + caption
    }
}

private struct SVGWriter {
    let frame: Frame
    private var lines: [String] = []

    init(frame: Frame) {
        self.frame = frame
    }

    private var u: Double { frame.unit }

    mutating func open(title: String, notes: [String], paths: [String]) {
        let scale = 640 / max(frame.width, frame.height)
        lines.append(
            ##"<svg xmlns="http://www.w3.org/2000/svg" viewBox="\##(n(frame.x)) \##(n(frame.y)) \##(n(frame.width)) \##(n(frame.height))" width="\##(n(frame.width * scale))" height="\##(n(frame.height * scale))" font-family="ui-monospace, Menlo, monospace">"##
        )
        lines.append("<title>\(escape(title))</title>")
        let description = (notes + paths.map { "d=\"\($0)\"" }).joined(separator: "\n")
        if !description.isEmpty {
            lines.append("<desc>\(escape(description))</desc>")
        }
        lines.append(
            ##"<rect x="\##(n(frame.x))" y="\##(n(frame.y))" width="\##(n(frame.width))" height="\##(n(frame.height))" fill="#ffffff"/>"##
        )
    }

    mutating func grid() {
        let step = niceStep(for: max(frame.width, frame.height) / 12)
        let bottom = frame.y + frame.height
        let right = frame.x + frame.width
        var minor: [String] = []
        var major: [String] = []
        var labels: [String] = []
        let fontSize = u * 2.4

        var gx = (frame.x / step).rounded(.up) * step
        while gx <= right {
            let isMajor = Int((gx / step).rounded()) % 5 == 0
            let segment = "M \(n(gx)) \(n(frame.contentTop)) V \(n(bottom))"
            if isMajor {
                major.append(segment)
                labels.append(
                    ##"<text x="\##(n(gx + u * 0.6))" y="\##(n(frame.contentTop + fontSize * 1.1))" font-size="\##(n(fontSize))" fill="#9ca3af">\##(svgNumber(gx))</text>"##
                )
            } else {
                minor.append(segment)
            }
            gx += step
        }
        var gy = (frame.contentTop / step).rounded(.up) * step
        while gy <= bottom {
            let isMajor = Int((gy / step).rounded()) % 5 == 0
            let segment = "M \(n(frame.x)) \(n(gy)) H \(n(right))"
            if isMajor {
                major.append(segment)
                labels.append(
                    ##"<text x="\##(n(frame.x + u * 0.6))" y="\##(n(gy - u * 0.6))" font-size="\##(n(fontSize))" fill="#9ca3af">\##(svgNumber(gy))</text>"##
                )
            } else {
                minor.append(segment)
            }
            gy += step
        }
        lines.append(
            ##"<path d="\##(minor.joined(separator: " "))" stroke="#f1f3f5" stroke-width="1" vector-effect="non-scaling-stroke" fill="none"/>"##
        )
        lines.append(
            ##"<path d="\##(major.joined(separator: " "))" stroke="#dee2e6" stroke-width="1" vector-effect="non-scaling-stroke" fill="none"/>"##
        )
        lines += labels
    }

    mutating func path(_ path: borrowing BezierPath, style: SVGDocument.Style, fillRule: SVGDocument.FillRule) {
        guard !path.segments.isEmpty else { return }
        let fill =
            style.fill.map {
                ##"fill="\##($0)" fill-opacity="\##(n(style.fillOpacity))" fill-rule="\##(fillRule.rawValue)""##
            } ?? ##"fill="none""##
        lines.append(
            ##"<path d="\##(drawingData(path))" \##(fill) \##(stroke(style)) stroke-linejoin="round" stroke-linecap="round"/>"##
        )
    }

    mutating func anatomy(of path: borrowing BezierPath, color: String) {
        var handles: [String] = []
        var arrows: [String] = []
        var controls: [String] = []
        var onCurve: [String] = []
        var starts: [String] = []

        for segment in path.walked {
            switch segment {
            case let .move(p):
                starts.append(circle(p, r: u * 1.5, fill: color, stroke: "#ffffff"))
            case let .line(_, to):
                arrows.append(arrow(on: segment, color: color))
                onCurve.append(circle(to, r: u * 1.0, fill: "#ffffff", stroke: color))
            case let .quad(from, c, to):
                handles.append("M \(n(from.x)) \(n(from.y)) L \(n(c.x)) \(n(c.y)) L \(n(to.x)) \(n(to.y))")
                controls.append(square(c, size: u * 1.6))
                arrows.append(arrow(on: segment, color: color))
                onCurve.append(circle(to, r: u * 1.0, fill: "#ffffff", stroke: color))
            case let .cubic(from, c1, c2, to):
                handles.append(
                    "M \(n(from.x)) \(n(from.y)) L \(n(c1.x)) \(n(c1.y)) M \(n(c2.x)) \(n(c2.y)) L \(n(to.x)) \(n(to.y))"
                )
                controls.append(square(c1, size: u * 1.6))
                controls.append(square(c2, size: u * 1.6))
                arrows.append(arrow(on: segment, color: color))
                onCurve.append(circle(to, r: u * 1.0, fill: "#ffffff", stroke: color))
            case let .close(from, to):
                if from != to {
                    arrows.append(arrow(on: segment, color: color))
                }
            }
        }
        if !handles.isEmpty {
            lines.append(
                ##"<path d="\##(handles.joined(separator: " "))" stroke="#9ca3af" stroke-width="1" vector-effect="non-scaling-stroke" fill="none"/>"##
            )
        }
        lines += controls + arrows + onCurve + starts
    }

    mutating func rect(min: Point, max: Point, style: SVGDocument.Style) {
        let fill = style.fill.map { ##"fill="\##($0)" fill-opacity="\##(n(style.fillOpacity))""## } ?? ##"fill="none""##
        lines.append(
            ##"<rect x="\##(n(min.x))" y="\##(n(min.y))" width="\##(n(max.x - min.x))" height="\##(n(max.y - min.y))" \##(fill) \##(stroke(style))/>"##
        )
    }

    mutating func line(from: Point, to: Point, style: SVGDocument.Style) {
        lines.append(
            ##"<path d="M \##(n(from.x)) \##(n(from.y)) L \##(n(to.x)) \##(n(to.y))" fill="none" \##(stroke(style))/>"##
        )
    }

    mutating func point(_ p: Point, style: SVGDocument.Style, label: String?) {
        guard p.x.isFinite, p.y.isFinite else { return }
        lines.append(circle(p, r: u * 1.6, fill: style.fill ?? style.stroke, stroke: style.stroke))
        if let label {
            let fontSize = u * 3
            lines.append(
                ##"<text x="\##(n(p.x + u * 2.4))" y="\##(n(p.y - u * 1.8))" font-size="\##(n(fontSize))" fill="\##(style.fill ?? style.stroke)" stroke="#ffffff" stroke-width="3" paint-order="stroke" vector-effect="non-scaling-stroke">\##(escape(label))</text>"##
            )
        }
    }

    mutating func caption(title: String, notes: [String]) {
        let x = frame.x + u * 2
        var y = frame.y + frame.lineHeight
        lines.append(
            ##"<text x="\##(n(x))" y="\##(n(y))" font-size="\##(n(u * 3.6))" font-weight="bold" fill="#111827">\##(escape(title))</text>"##
        )
        for note in notes {
            y += frame.lineHeight
            lines.append(
                ##"<text x="\##(n(x))" y="\##(n(y))" font-size="\##(n(u * 3))" fill="#4b5563">\##(escape(note))</text>"##
            )
        }
    }

    func close() -> String {
        (lines + ["</svg>", ""]).joined(separator: "\n")
    }

    // MARK: Pieces

    private func stroke(_ style: SVGDocument.Style) -> String {
        let dash = style.dashed ? ##" stroke-dasharray="\##(n(u * 2)) \##(n(u * 1.5))""## : ""
        return
            ##"stroke="\##(style.stroke)" stroke-width="\##(n(style.strokeWidth))" vector-effect="non-scaling-stroke"\##(dash)"##
    }

    private func circle(_ p: Point, r: Double, fill: String, stroke: String) -> String {
        ##"<circle cx="\##(n(p.x))" cy="\##(n(p.y))" r="\##(n(r))" fill="\##(fill)" stroke="\##(stroke)" stroke-width="1.5" vector-effect="non-scaling-stroke"/>"##
    }

    private func square(_ p: Point, size: Double) -> String {
        ##"<rect x="\##(n(p.x - size / 2))" y="\##(n(p.y - size / 2))" width="\##(n(size))" height="\##(n(size))" fill="#ffffff" stroke="#6b7280" stroke-width="1" vector-effect="non-scaling-stroke"/>"##
    }

    /// A chevron at the middle of the segment, pointing along its direction.
    private func arrow(on segment: WalkedSegment, color: String) -> String {
        for t in [0.5, 0.45, 0.55, 0.4] {
            let tangent = segment.tangent(at: t)
            let length = tangent.length
            guard length > 1e-9 else { continue }
            let d = tangent * (1 / length)
            let size = u * 2.6
            let tip = segment.point(at: t) + d * (size * 0.5)
            let left = tip - rotate(d, by: 0.5) * size
            let right = tip - rotate(d, by: -0.5) * size
            return
                ##"<path d="M \##(n(left.x)) \##(n(left.y)) L \##(n(tip.x)) \##(n(tip.y)) L \##(n(right.x)) \##(n(right.y))" fill="none" stroke="\##(color)" stroke-width="2" vector-effect="non-scaling-stroke" stroke-linecap="round" stroke-linejoin="round"/>"##
        }
        return ""
    }

    private func rotate(_ p: Point, by angle: Double) -> Point {
        let (c, s) = (cos(angle), sin(angle))
        return Point(p.x * c - p.y * s, p.x * s + p.y * c)
    }

    /// Path data rounded for drawing; the exact data is kept in `<desc>`.
    private func drawingData(_ path: borrowing BezierPath) -> String {
        path.segments.array.map { segment in
            switch segment {
            case let .move(to: p): "M \(n(p.x)) \(n(p.y))"
            case let .line(to: p): "L \(n(p.x)) \(n(p.y))"
            case let .quadCurve(to: p, control: c):
                "Q \(n(c.x)) \(n(c.y)) \(n(p.x)) \(n(p.y))"
            case let .curve(to: p, control1: c1, control2: c2):
                "C \(n(c1.x)) \(n(c1.y)) \(n(c2.x)) \(n(c2.y)) \(n(p.x)) \(n(p.y))"
            case .close: "Z"
            }
        }
        .joined(separator: " ")
    }

    private func niceStep(for target: Double) -> Double {
        var magnitude = 1.0
        while magnitude * 10 <= target { magnitude *= 10 }
        while magnitude > target { magnitude /= 10 }
        for multiple in [1.0, 2.0, 5.0, 10.0] where magnitude * multiple >= target {
            return magnitude * multiple
        }
        return magnitude * 10
    }

    private func n(_ value: Double) -> String {
        svgNumber((value * 1000).rounded() / 1000)
    }

    private func escape(_ text: String) -> String {
        text
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
