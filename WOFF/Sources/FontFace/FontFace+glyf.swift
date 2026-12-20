//
//  FontFace+glyf.swift
//  swift-woff2
//
//  Created by Simon Whitty on 20/12/26.
//  Copyright 2026 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/swift-woff2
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

// MARK: - glyf

extension FontFace {

    /// Where a font's TrueType outlines are
    struct TrueTypeOutlines {
        let glyf: Range<Int>
        let loca: Range<Int>
        /// `loca` holds 32-bit offsets, rather than 16-bit offsets halved
        let isLongLoca: Bool
    }

    #if !canImport(CoreText)
    /// A limit on the work one outline can take. A composite glyph's components can themselves be composites that
    /// repeat a glyph many times, so a malformed font could ask for far more than the depth limit alone prevents.
    struct OutlineBudget {
        /// Components left to place
        var components = 1 << 16
        /// Points left to read, which TrueType caps at 65,535 for one glyph, composites included
        var points = 1 << 16
    }

    struct Transform {
        var a = 1.0, b = 0.0, c = 0.0, d = 1.0, tx = 0.0, ty = 0.0
        static let identity = Transform()

        func apply(_ x: Double, _ y: Double) -> GlyphOutline.Point {
            GlyphOutline.Point(x: a * x + c * y + tx, y: b * x + d * y + ty)
        }

        /// `other` applied first, then self
        func concatenating(_ other: Transform) -> Transform {
            Transform(
                a: a * other.a + c * other.b,
                b: b * other.a + d * other.b,
                c: a * other.c + c * other.d,
                d: b * other.c + d * other.d,
                tx: a * other.tx + c * other.ty + tx,
                ty: b * other.tx + d * other.ty + ty
            )
        }
    }

    /// The bytes of a glyph in `glyf`, nil when it has none or the font has no TrueType outlines
    func glyphRange(_ glyph: Int, reader: SFNTReader) -> Range<Int>? {
        guard let outlines = storage.trueTypeOutlines, glyph >= 0, glyph < glyphCount else { return nil }
        let (glyf, loca) = (outlines.glyf, outlines.loca)
        let start: Int
        let end: Int
        if outlines.isLongLoca {
            let offset = loca.lowerBound + glyph * 4
            guard offset + 8 <= loca.upperBound,
                let first = reader.uint32(at: offset),
                let next = reader.uint32(at: offset + 4)
            else { return nil }
            start = first
            end = next
        } else {
            let offset = loca.lowerBound + glyph * 2
            guard offset + 4 <= loca.upperBound else { return nil }
            start = reader.uint16(at: offset) * 2
            end = reader.uint16(at: offset + 2) * 2
        }
        guard start < end, end <= glyf.count else { return nil }
        return (glyf.lowerBound + start)..<(glyf.lowerBound + end)
    }

    func appendOutline(
        of glyph: Int,
        reader: SFNTReader,
        transform: Transform,
        depth: Int,
        budget: inout OutlineBudget,
        to segments: inout [GlyphOutline.Segment]
    ) {
        guard depth < 8, let range = glyphRange(glyph, reader: reader), range.count >= 10 else { return }
        let glyphReader = reader.limited(to: range.upperBound)
        let contourCount = glyphReader.int16(at: range.lowerBound)
        if contourCount >= 0 {
            appendSimpleOutline(
                contourCount,
                at: range.lowerBound + 10,
                reader: glyphReader,
                transform: transform,
                budget: &budget,
                to: &segments
            )
        } else {
            appendCompositeOutline(
                at: range.lowerBound + 10,
                reader: glyphReader,
                transform: transform,
                depth: depth,
                budget: &budget,
                to: &segments
            )
        }
    }

    func appendSimpleOutline(
        _ contourCount: Int,
        at start: Int,
        reader: SFNTReader,
        transform: Transform,
        budget: inout OutlineBudget,
        to segments: inout [GlyphOutline.Segment]
    ) {
        var offset = start
        var ends = [Int]()
        for _ in 0..<contourCount {
            ends.append(reader.uint16(at: offset))
            offset += 2
        }
        guard let last = ends.last, reader.contains(offset + 2) else { return }
        let pointCount = last + 1
        guard pointCount <= budget.points else {
            budget.points = 0
            return
        }
        budget.points -= pointCount
        offset += 2 + reader.uint16(at: offset)

        var flags = [UInt8]()
        flags.reserveCapacity(pointCount)
        while flags.count < pointCount {
            guard reader.contains(offset + 1) else { return }
            let flag = reader.uint8(at: offset)
            offset += 1
            flags.append(flag)
            if flag & 0x08 != 0 {  // REPEAT_FLAG
                guard reader.contains(offset + 1) else { return }
                let repeats = reader.uint8(at: offset)
                offset += 1
                flags.append(contentsOf: repeatElement(flag, count: min(Int(repeats), pointCount - flags.count)))
            }
        }

        func readCoordinates(short: UInt8, same: UInt8) -> [Int]? {
            var values = [Int]()
            values.reserveCapacity(pointCount)
            var value = 0
            for flag in flags {
                if flag & short != 0 {
                    guard reader.contains(offset + 1) else { return nil }
                    let delta = reader.uint8(at: offset)
                    offset += 1
                    value += flag & same != 0 ? Int(delta) : -Int(delta)
                } else if flag & same == 0 {
                    guard reader.contains(offset + 2) else { return nil }
                    value += reader.int16(at: offset)
                    offset += 2
                }
                values.append(value)
            }
            return values
        }
        guard let xs = readCoordinates(short: 0x02, same: 0x10),
            let ys = readCoordinates(short: 0x04, same: 0x20)
        else { return }

        var contourStart = 0
        for end in ends {
            guard end >= contourStart, end < pointCount else { return }
            let points = (contourStart...end).map { index in
                (point: transform.apply(Double(xs[index]), Double(ys[index])), onCurve: flags[index] & 0x01 != 0)
            }
            Self.appendContour(points, to: &segments)
            contourStart = end + 1
        }
    }

    /// A contour of on- and off-curve points as quadratic segments: two off-curve points in a row have an implied
    /// on-curve point midway between them.
    static func appendContour(
        _ points: [(point: GlyphOutline.Point, onCurve: Bool)],
        to segments: inout [GlyphOutline.Segment]
    ) {
        guard points.count > 1 else { return }
        // start on an on-curve point, or midway between the first two off-curve ones
        let start: GlyphOutline.Point
        let ordered: [(point: GlyphOutline.Point, onCurve: Bool)]
        if let first = points.firstIndex(where: \.onCurve) {
            start = points[first].point
            ordered = Array(points[(first + 1)...] + points[...first])
        } else {
            start = midpoint(points[0].point, points[1].point)
            ordered = Array(points[1...] + [points[0]])
        }
        segments.append(.move(to: start))
        var control: GlyphOutline.Point?
        for (point, onCurve) in ordered {
            if onCurve {
                if let control {
                    segments.append(.quadratic(control: control, to: point))
                } else {
                    segments.append(.line(to: point))
                }
                control = nil
            } else {
                if let control {
                    segments.append(.quadratic(control: control, to: midpoint(control, point)))
                }
                control = point
            }
        }
        if let control {
            segments.append(.quadratic(control: control, to: start))
        } else if segments.last == .line(to: start) {
            // closing the contour draws that line
            segments.removeLast()
        }
        segments.append(.close)
    }

    static func midpoint(_ a: GlyphOutline.Point, _ b: GlyphOutline.Point) -> GlyphOutline.Point {
        GlyphOutline.Point(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2)
    }

    func appendCompositeOutline(
        at start: Int,
        reader: SFNTReader,
        transform: Transform,
        depth: Int,
        budget: inout OutlineBudget,
        to segments: inout [GlyphOutline.Segment]
    ) {
        var offset = start
        while reader.contains(offset + 4), budget.components > 0 {
            budget.components -= 1
            let flags = reader.uint16(at: offset)
            let component = reader.uint16(at: offset + 2)
            offset += 4
            var local = Transform()
            // The offset is applied after the component's scale or 2x2 transform, unscaled, which is the Microsoft
            // default. SCALED_COMPONENT_OFFSET (0x0800) and UNSCALED_COMPONENT_OFFSET (0x1000) are ignored: a font
            // that sets SCALED_COMPONENT_OFFSET, as some older Apple fonts do, places scaled components differently.
            if flags & 0x0001 != 0 {  // ARG_1_AND_2_ARE_WORDS
                guard reader.contains(offset + 4) else { return }
                local.tx = Double(reader.int16(at: offset))
                local.ty = Double(reader.int16(at: offset + 2))
                offset += 4
            } else {
                guard reader.contains(offset + 2) else { return }
                local.tx = Double(Int8(bitPattern: reader.uint8(at: offset)))
                local.ty = Double(Int8(bitPattern: reader.uint8(at: offset + 1)))
                offset += 2
            }
            // ARGS_ARE_XY_VALUES unset: the arguments are points to match, which this reader ignores
            if flags & 0x0002 == 0 {
                local.tx = 0
                local.ty = 0
            }
            func f2dot14(_ at: Int) -> Double { Double(reader.int16(at: at)) / 16384 }
            if flags & 0x0008 != 0 {  // WE_HAVE_A_SCALE
                guard reader.contains(offset + 2) else { return }
                local.a = f2dot14(offset)
                local.d = local.a
                offset += 2
            } else if flags & 0x0040 != 0 {  // WE_HAVE_AN_X_AND_Y_SCALE
                guard reader.contains(offset + 4) else { return }
                local.a = f2dot14(offset)
                local.d = f2dot14(offset + 2)
                offset += 4
            } else if flags & 0x0080 != 0 {  // WE_HAVE_A_TWO_BY_TWO
                guard reader.contains(offset + 8) else { return }
                local.a = f2dot14(offset)
                local.b = f2dot14(offset + 2)
                local.c = f2dot14(offset + 4)
                local.d = f2dot14(offset + 6)
                offset += 8
            }
            // components are read from the whole font, not just this glyph
            appendOutline(
                of: component,
                reader: SFNTReader(bytes: reader.bytes),
                transform: transform.concatenating(local),
                depth: depth + 1,
                budget: &budget,
                to: &segments
            )
            guard flags & 0x0020 != 0 else { return }  // MORE_COMPONENTS
        }
    }
    #endif
}
