//
//  CGPath+Segment.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 10/3/17.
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

#if canImport(CoreGraphics)
import CoreText
import SwiftDrawBezierPath
import Foundation
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

extension CGPath {

    /// The path as a LayerTree path. A quadratic curve (TrueType glyph outlines) becomes the cubic that traces it
    /// exactly, with control points two thirds of the way from each end to its control.
    func makePath() -> LayerTree.Path {
        LayerTree.Path(BezierPath(self).elevatingQuadCurves())
    }
}

extension String {

    /// - Parameter ligatures: false keeps only the ligatures the script requires (CSS: letter-spacing
    ///   turns optional ligatures off)
    func toLine(font: CTFont, kerning: Bool = true, ligatures: Bool = true) -> CTLine {
        var attributes: [CFString: Any] = [kCTFontAttributeName: font]
        if !kerning {
            // a kern of zero turns the font's own kerning off
            attributes[kCTKernAttributeName] = 0
        }
        if !ligatures {
            attributes[kCTLigatureAttributeName] = 0
        }
        let attString = CFAttributedStringCreate(nil, self as CFString, attributes as CFDictionary)!
        return CTLineCreateWithAttributedString(attString)
    }

    /// The glyph outlines of the text, with the bold and oblique each run's font needs synthesized
    func toPath(font: CTFont, synthesis: (CTFont) -> LayerTree.FontSynthesis = { _ in [] }) -> CGPath? {
        let path = CGMutablePath()
        for glyph in toGlyphs(font: font, synthesis: synthesis) {
            path.addPath(glyph.path, transform: CGAffineTransform(translationX: glyph.x, y: 0))
        }
        return path
    }

    /// One glyph of a line of text: its outline about its own origin on the baseline (y down),
    /// where that origin sits along the line, and how far it advances the line.
    struct Glyph {
        var path: CGPath
        var x: CGFloat
        var advance: CGFloat
    }

    /// The glyphs of the text in line order, with the bold and oblique each run's font needs synthesized
    func toGlyphs(
        font: CTFont,
        kerning: Bool = true,
        synthesis: (CTFont) -> LayerTree.FontSynthesis = { _ in [] }
    ) -> [Glyph] {
        let line = toLine(font: font, kerning: kerning)
        let glyphRuns = CTLineGetGlyphRuns(line)
        var glyphs = [Glyph]()
        // synthesized bold widens each glyph's advance, moving the glyphs after it
        var boldAdvance = CGFloat(0)
        // glyph space is y up: flip it about the baseline
        let flip = CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: 0)

        for idx in 0..<CFArrayGetCount(glyphRuns) {
            let val = CFArrayGetValueAtIndex(glyphRuns, idx)
            let run = unsafeBitCast(val, to: CTRun.self)
            let attributes = CTRunGetAttributes(run) as NSDictionary
            let runFont = resolveRunFont(attributes: attributes, fallback: font)
            let runSynthesis = synthesis(runFont)
            let boldOffset = runSynthesis.contains(.bold) ? Self.syntheticBoldOffset(for: runFont) : 0
            let skew = runSynthesis.contains(.oblique) ? Self.syntheticObliqueTransform : .identity

            for idx in 0..<CTRunGetGlyphCount(run) {
                let glyphRange = CFRange(location: idx, length: 1)
                var glyph: CGGlyph = 0
                var position: CGPoint = .zero
                var advance: CGSize = .zero
                CTRunGetGlyphs(run, glyphRange, &glyph)
                CTRunGetPositions(run, glyphRange, &position)
                CTRunGetAdvances(run, glyphRange, &advance)
                let outline = CGMutablePath()
                var t = skew
                if let glyphPath = CTFontCreatePathForGlyph(runFont, glyph, &t) {
                    outline.addPath(glyphPath, transform: flip)
                    if boldOffset > 0 {
                        // a second copy, offset; filled nonzero, the two copies merge
                        outline.addPath(
                            glyphPath,
                            transform: flip.concatenating(CGAffineTransform(translationX: boldOffset, y: 0))
                        )
                    }
                }
                glyphs.append(Glyph(path: outline, x: position.x + boldAdvance, advance: advance.width + boldOffset))
                boldAdvance += boldOffset
            }
        }

        return glyphs
    }

    /// The width of the text, including the advance synthesized bold adds to each glyph
    func toWidth(font: CTFont, synthesis: (CTFont) -> LayerTree.FontSynthesis = { _ in [] }) -> CGFloat {
        let line = toLine(font: font)
        var width = CTLineGetTypographicBounds(line, nil, nil, nil)
        let glyphRuns = CTLineGetGlyphRuns(line)
        for idx in 0..<CFArrayGetCount(glyphRuns) {
            let run = unsafeBitCast(CFArrayGetValueAtIndex(glyphRuns, idx), to: CTRun.self)
            let runFont = resolveRunFont(attributes: CTRunGetAttributes(run) as NSDictionary, fallback: font)
            if synthesis(runFont).contains(.bold) {
                width += Self.syntheticBoldOffset(for: runFont) * CGFloat(CTRunGetGlyphCount(run))
            }
        }
        return width
    }

    /// WebKit's synthesized bold: each glyph drawn again this far to the right
    static func syntheticBoldOffset(for font: CTFont) -> CGFloat {
        CTFontGetSize(font) * LayerTree.FontSynthesis.boldOffsetRatio
    }

    /// WebKit's synthesized oblique: glyphs skewed about the baseline (in glyph space, y up)
    static var syntheticObliqueTransform: CGAffineTransform {
        let angle = LayerTree.FontSynthesis.obliqueAngle * .pi / 180
        return CGAffineTransform(a: 1, b: 0, c: tan(angle), d: 1, tx: 0, ty: 0)
    }

    // Use the font CoreText resolved for this run, else fall back to the requested font.
    func resolveRunFont(attributes: NSDictionary, fallback: CTFont) -> CTFont {
        guard let value = attributes[kCTFontAttributeName] else {
            return fallback
        }
        // CoreFoundation type bridging: ensure it's a CTFont before use.
        if CFGetTypeID(value as CFTypeRef) == CTFontGetTypeID() {
            return unsafeDowncast(value as AnyObject, to: CTFont.self)
        }
        return fallback
    }
}

#endif
