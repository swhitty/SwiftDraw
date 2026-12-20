//
//  SVGPathParser.swift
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

//  Test-only: builds a BezierPath from SVG path data, and writes it back out.

@testable import SwiftDrawBezierPath

/// Parses a deliberately small subset of SVG path data.
///
/// Supported: absolute `M`, `L`, `C` and `Z` (or `z`). Numbers may be separated
/// by whitespace and/or commas and may carry signs, decimals and exponents, so
/// compact data such as `M10-20L1e2,.5` parses. As in SVG, extra coordinate
/// pairs after `M` are treated as `L`, and `L` and `C` repeat implicitly.
///
/// Anything else (relative commands, `H`, `V`, `Q`, `S`, `T`, `A`) throws, so a
/// fixture can never silently rely on a command the library doesn't model.
struct SVGPathParser {

    struct Error: Swift.Error, CustomStringConvertible {
        var message: String
        var offset: Int
        var description: String { "\(message) (at offset \(offset))" }
    }

    static func parse(_ data: String) throws(Error) -> [BezierPath.Segment] {
        var parser = SVGPathParser(data)
        return try parser.parseSegments()
    }

    private let bytes: [UInt8]
    private var index = 0

    private init(_ data: String) {
        self.bytes = Array(data.utf8)
    }

    private mutating func parseSegments() throws(Error) -> [BezierPath.Segment] {
        var segments: [BezierPath.Segment] = []
        var command: UInt8?

        while true {
            skipSeparators()
            guard index < bytes.count else { break }

            if Self.isLetter(bytes[index]) {
                command = bytes[index]
                index += 1
            }
            guard let current = command else {
                throw Error(message: "expected a command", offset: index)
            }

            switch current {
            case UInt8(ascii: "M"):
                segments.append(.move(to: try parsePoint()))
                command = UInt8(ascii: "L")
            case UInt8(ascii: "L"):
                segments.append(.line(to: try parsePoint()))
            case UInt8(ascii: "Q"):
                let control = try parsePoint()
                let to = try parsePoint()
                segments.append(.quadCurve(to: to, control: control))
            case UInt8(ascii: "C"):
                let control1 = try parsePoint()
                let control2 = try parsePoint()
                let to = try parsePoint()
                segments.append(.curve(to: to, control1: control1, control2: control2))
            case UInt8(ascii: "Z"), UInt8(ascii: "z"):
                segments.append(.close)
                skipSeparators()
                if index < bytes.count, !Self.isLetter(bytes[index]) {
                    throw Error(message: "expected a command after Z", offset: index)
                }
            default:
                let name = Character(Unicode.Scalar(current))
                throw Error(
                    message: "unsupported command '\(name)': only absolute M, L, Q, C and Z are supported",
                    offset: index - 1
                )
            }
        }
        return segments
    }

    private mutating func parsePoint() throws(Error) -> Point {
        let x = try parseNumber()
        let y = try parseNumber()
        return Point(x: x, y: y)
    }

    private mutating func parseNumber() throws(Error) -> Double {
        skipSeparators()
        let start = index
        if index < bytes.count, bytes[index] == UInt8(ascii: "-") || bytes[index] == UInt8(ascii: "+") {
            index += 1
        }
        var digits = skipDigits()
        if index < bytes.count, bytes[index] == UInt8(ascii: ".") {
            index += 1
            digits += skipDigits()
        }
        guard digits > 0 else {
            index = start
            throw Error(message: "expected a number", offset: start)
        }
        if index < bytes.count, bytes[index] == UInt8(ascii: "e") || bytes[index] == UInt8(ascii: "E") {
            var exponent = index + 1
            if exponent < bytes.count, bytes[exponent] == UInt8(ascii: "-") || bytes[exponent] == UInt8(ascii: "+") {
                exponent += 1
            }
            if exponent < bytes.count, Self.isDigit(bytes[exponent]) {
                index = exponent
                _ = skipDigits()
            }
        }
        let text = String(decoding: bytes[start..<index], as: UTF8.self)
        guard let value = Double(text) else {
            throw Error(message: "invalid number '\(text)'", offset: start)
        }
        return value
    }

    private mutating func skipDigits() -> Int {
        var count = 0
        while index < bytes.count, Self.isDigit(bytes[index]) {
            index += 1
            count += 1
        }
        return count
    }

    private mutating func skipSeparators() {
        while index < bytes.count {
            switch bytes[index] {
            case UInt8(ascii: " "), UInt8(ascii: "\t"), UInt8(ascii: "\n"), UInt8(ascii: "\r"), UInt8(ascii: ","):
                index += 1
            default:
                return
            }
        }
    }

    private static func isDigit(_ byte: UInt8) -> Bool {
        byte >= UInt8(ascii: "0") && byte <= UInt8(ascii: "9")
    }

    private static func isLetter(_ byte: UInt8) -> Bool {
        (byte >= UInt8(ascii: "A") && byte <= UInt8(ascii: "Z"))
            || (byte >= UInt8(ascii: "a") && byte <= UInt8(ascii: "z"))
    }
}

extension BezierPath {

    init(svgPathData: String) throws(SVGPathParser.Error) {
        self.init(segments: try SVGPathParser.parse(svgPathData))
    }

    /// The path as SVG path data, using the shortest number text that
    /// round-trips exactly, so `BezierPath(svgPathData: path.svgPathData) == path`.
    var svgPathData: String {
        segments.array.map { segment in
            switch segment {
            case let .move(to: p):
                "M \(svgNumber(p.x)) \(svgNumber(p.y))"
            case let .line(to: p):
                "L \(svgNumber(p.x)) \(svgNumber(p.y))"
            case let .quadCurve(to: p, control: c):
                "Q \(svgNumber(c.x)) \(svgNumber(c.y)) \(svgNumber(p.x)) \(svgNumber(p.y))"
            case let .curve(to: p, control1: c1, control2: c2):
                "C \(svgNumber(c1.x)) \(svgNumber(c1.y)) \(svgNumber(c2.x)) \(svgNumber(c2.y)) \(svgNumber(p.x)) \(svgNumber(p.y))"
            case .close:
                "Z"
            }
        }
        .joined(separator: " ")
    }
}

/// Integral values print without a fraction (`10`, not `10.0`); everything
/// else uses Swift's shortest round-tripping representation.
func svgNumber(_ value: Double) -> String {
    if value == value.rounded(), abs(value) < 1e15 {
        return String(Int(value))
    }
    return "\(value)"
}
