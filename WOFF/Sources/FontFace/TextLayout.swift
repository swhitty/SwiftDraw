//
//  TextLayout.swift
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

/// Text laid out in a single line, one glyph per Unicode scalar, each placed after the last by its advance width.
///
/// This is not text shaping: there is no kerning, no ligatures or other GSUB/GPOS features, no mark positioning
/// and no bidirectional reordering. A scalar the font has no glyph for is drawn with `.notdef`.
package struct TextLayout: Hashable, Sendable {

    /// A glyph and where it sits on the line
    package struct Glyph: Hashable, Sendable {
        /// The glyph, or `.notdef` when the font has none for the scalar
        package let id: GlyphID
        /// The pen position the glyph starts at, from the start of the line
        package let x: Double
        /// How far the glyph moves the pen
        package let advance: Double
        /// The position of the glyph's scalar in the string's `unicodeScalars`
        package let index: String.Index
    }

    /// The glyphs in the order of their scalars in the string
    package let glyphs: [Glyph]
    /// The total advance of all the glyphs
    package let width: Double
    /// The scalars the font has no glyph for, in the order they first appear, without repeats
    package let missing: [Unicode.Scalar]
}
