//
//  Parser.XML.Transform.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 31/12/16.
//  Copyright 2020 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/SwiftDraw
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

package extension XMLParser {

    func parseTransform(_ data: String) throws -> [DOM.Transform] {

        // CSS transforms may carry units: translate(10px, 10px), rotate(45deg)
        let unitless =
            data
            .replacingOccurrences(of: "px", with: "")
            .replacingOccurrences(of: "deg", with: "")
        var scanner = XMLParser.Scanner(text: unitless)
        var transforms = [DOM.Transform]()

        while let transform = try parseTransform(&scanner) {
            transforms.append(transform)

            // SVG transform lists may be separated by a comma: scale(2),rotate(45)
            if scanner.scanStringIfPossible(","), scanner.isEOF {
                throw Error.invalid
            }
        }

        guard scanner.isEOF else {
            // expecting EOF
            throw Error.invalid
        }

        return transforms
    }

    private func parseTransform(_ scanner: inout XMLParser.Scanner) throws -> DOM.Transform? {

        if let t = try parseMatrix(&scanner) {
            return t
        } else if let t = try parseTranslate(&scanner) {
            return t
        } else if let t = try parseScale(&scanner) {
            return t
        } else if let t = try parseRotate(&scanner) {
            return t
        } else if let t = try parseSkewX(&scanner) {
            return t
        } else if let t = try parseSkewY(&scanner) {
            return t
        }
        return nil
    }

    /// Scans the name of a transform and its opening parenthesis, which whitespace may separate: `scale (2)`
    private func scanFunction(_ name: String, in scanner: inout XMLParser.Scanner) throws -> Bool {
        guard scanner.scanStringIfPossible(name) else {
            return false
        }
        try scanner.scanString("(")
        return true
    }

    private func parseMatrix(_ scanner: inout XMLParser.Scanner) throws -> DOM.Transform? {
        guard try scanFunction("matrix", in: &scanner) else {
            return nil
        }

        let a = try scanner.scanFloat()
        _ = try? scanner.scanString(",")
        let b = try scanner.scanFloat()
        _ = try? scanner.scanString(",")
        let c = try scanner.scanFloat()
        _ = try? scanner.scanString(",")
        let d = try scanner.scanFloat()
        _ = try? scanner.scanString(",")
        let e = try scanner.scanFloat()
        _ = try? scanner.scanString(",")
        let f = try scanner.scanFloat()
        _ = try scanner.scanString(")")

        return .matrix(a: a, b: b, c: c, d: d, e: e, f: f)
    }

    private func parseTranslate(_ scanner: inout XMLParser.Scanner) throws -> DOM.Transform? {
        guard try scanFunction("translate", in: &scanner) else {
            return nil
        }

        let tx = try scanner.scanFloat()
        if scanner.scanStringIfPossible(")") {
            return .translate(tx: tx, ty: 0)
        }

        scanner.scanStringIfPossible(",")
        let ty = try scanner.scanFloat()
        try scanner.scanString(")")

        return .translate(tx: tx, ty: ty)
    }

    private func parseScale(_ scanner: inout XMLParser.Scanner) throws -> DOM.Transform? {
        guard try scanFunction("scale", in: &scanner) else {
            return nil
        }

        let sx = try scanner.scanFloat()
        if scanner.scanStringIfPossible(")") {
            return .scale(sx: sx, sy: sx)
        }

        scanner.scanStringIfPossible(",")
        let sy = try scanner.scanFloat()
        try scanner.scanString(")")

        return .scale(sx: sx, sy: sy)
    }

    private func parseRotate(_ scanner: inout XMLParser.Scanner) throws -> DOM.Transform? {
        guard try scanFunction("rotate", in: &scanner) else {
            return nil
        }

        let angle = try scanner.scanFloat()
        if scanner.scanStringIfPossible(")") {
            return .rotate(angle: angle)
        }

        scanner.scanStringIfPossible(",")
        let cx = try scanner.scanFloat()
        scanner.scanStringIfPossible(",")
        let cy = try scanner.scanFloat()
        try scanner.scanString(")")

        return .rotatePoint(angle: angle, cx: cx, cy: cy)
    }

    private func parseSkewX(_ scanner: inout XMLParser.Scanner) throws -> DOM.Transform? {
        guard try scanFunction("skewX", in: &scanner) else {
            return nil
        }

        let angle = try scanner.scanFloat()
        _ = try scanner.scanString(")")
        return .skewX(angle: angle)
    }

    private func parseSkewY(_ scanner: inout XMLParser.Scanner) throws -> DOM.Transform? {
        guard try scanFunction("skewY", in: &scanner) else {
            return nil
        }

        let angle = try scanner.scanFloat()
        _ = try scanner.scanString(")")
        return .skewY(angle: angle)
    }
}
