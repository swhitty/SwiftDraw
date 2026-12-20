//
//  TrueTypeText.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 20/12/26.
//  Copyright 2026 Simon Whitty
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

#if !canImport(CoreText)
import Foundation
import SwiftDrawBezierPath
import SwiftDrawDOM
import SwiftDrawWOFF
#if !canImport(Darwin)
import Synchronization
#endif

/// Crude text where CoreText is missing (Linux, Windows, Android, WASI), so that SF Symbol export can
/// turn a glyph or two into outlines: one glyph per character, laid out by advance width, with no
/// shaping, kerning, ligatures or synthesized bold and oblique.
///
/// Glyphs come from faces (`GlyphFace`), which font sources (`FontSource`) give for the fonts of the
/// text, asked in order: `@font-face` and `SVGFonts` TrueType data, then the system's fonts. Layout uses only each
/// glyph's advance; its outline is read when the text is drawn, so another source of the same glyphs
/// changes their shapes and nothing else.
enum TrueTypeText {

    /// A face to draw with, and whether it is a fallback rather than one of the text's own fonts
    struct Face {
        var glyphs: any GlyphFace
        var isFallback: Bool

        var name: String { glyphs.name }
    }

    /// The face a run of shaped text was drawn with, so that a caller can say which font it used
    struct FaceUsage: Equatable {
        var fontName: String
        /// not one of the text's own fonts
        var isFallback: Bool
        /// characters that no face has, drawn with the first face's `.notdef` glyph
        var missing: [Unicode.Scalar] = []
    }

    /// Shapes `text` one glyph per Unicode scalar, each from the first face that has it
    static func makeShapedText(
        _ text: String,
        with attributes: LayerTree.TextAttributes
    ) -> [LayerTree.Builder.ShapedRun] {
        shape(text, with: attributes).runs
    }

    /// The shaped runs of `text` and the face each run used
    static func shape(
        _ text: String,
        with attributes: LayerTree.TextAttributes
    ) -> (runs: [LayerTree.Builder.ShapedRun], usage: [FaceUsage]) {
        let faces = makeFaces(for: attributes)
        guard !faces.isEmpty else { return ([], []) }
        var runs = [LayerTree.Builder.ShapedRun]()
        var usage = [FaceUsage]()
        var x = LayerTree.Float(0)
        var index = 0
        for scalar in text.unicodeScalars {
            var face = faces[0]
            var glyph: GlyphID?
            for candidate in faces {
                if let found = candidate.glyphs.glyph(for: scalar) {
                    face = candidate
                    glyph = found
                    break
                }
            }
            let scale = attributes.size / LayerTree.Float(face.glyphs.unitsPerEm)
            let advance = LayerTree.Float(face.glyphs.advance(of: glyph ?? .notdef)) * scale
            let shaped = LayerTree.Builder.ShapedGlyph(
                glyph: (glyph ?? .notdef).rawValue,
                x: x,
                advance: advance,
                index: index
            )
            if runs.last?.fontName != face.name {
                runs.append(LayerTree.Builder.ShapedRun(fontName: face.name, glyphs: []))
                usage.append(FaceUsage(fontName: face.name, isFallback: face.isFallback))
            }
            runs[runs.count - 1].glyphs.append(shaped)
            if glyph == nil {
                usage[usage.count - 1].missing.append(scalar)
            }
            x += advance
            index += scalar.utf16.count
        }
        return (runs, usage)
    }

    /// The outlines of `text` laid out from `point` on the baseline; nil when no font is found
    static func makePath(
        for text: String,
        at point: LayerTree.Point,
        with attributes: LayerTree.TextAttributes
    ) -> LayerTree.Path? {
        let faces = makeFaces(for: attributes)
        guard !faces.isEmpty else { return nil }
        let path = LayerTree.Path()
        for run in makeShapedText(text, with: attributes) {
            guard let face = faces.first(where: { $0.name == run.fontName }) else { continue }
            for glyph in run.glyphs {
                let origin = LayerTree.Point(point.x + glyph.x, point.y - glyph.y)
                appendOutline(
                    of: GlyphID(glyph.glyph),
                    in: face.glyphs,
                    size: attributes.size,
                    at: origin,
                    to: path
                )
            }
        }
        return path
    }

    /// The outlines of a run of glyphs at their positions; nil when its font is not found
    static func makePath(for run: LayerTree.GlyphRun) -> LayerTree.Path? {
        let faces = makeFaces(for: run.attributes)
        guard let face = faces.first(where: { $0.name == run.fontName }) else { return nil }
        let path = LayerTree.Path()
        for (glyph, position) in zip(run.glyphs, run.positions) {
            appendOutline(
                of: GlyphID(glyph),
                in: face.glyphs,
                size: run.attributes.size,
                at: position,
                scaleX: run.scaleX,
                to: path
            )
        }
        return path
    }

    /// A glyph's outline at `size`, its origin at `origin` (y down), stretched by `scaleX` about it
    static func appendOutline(
        of glyph: GlyphID,
        in face: any GlyphFace,
        size: LayerTree.Float,
        at origin: LayerTree.Point,
        scaleX: LayerTree.Float = 1,
        to path: LayerTree.Path
    ) {
        let scale = Double(size) / Double(face.unitsPerEm)
        func point(_ p: GlyphOutline.Point) -> LayerTree.Point {
            LayerTree.Point(origin.x + LayerTree.Float(p.x * scale) * scaleX, origin.y - LayerTree.Float(p.y * scale))
        }
        var current = origin
        var start = origin
        for segment in face.outline(of: glyph) {
            switch segment {
            case let .move(to):
                current = point(to)
                start = current
                path.move(to: current)
            case let .line(to):
                current = point(to)
                path.line(to: current)
            case let .quadratic(control, to):
                // a quadratic as a cubic: each control point 2/3 of the way to the quadratic's
                let end = point(to)
                let control = point(control)
                path.curve(
                    to: end,
                    control1: LayerTree.Point(
                        current.x + (control.x - current.x) * 2 / 3,
                        current.y + (control.y - current.y) * 2 / 3
                    ),
                    control2: LayerTree.Point(end.x + (control.x - end.x) * 2 / 3, end.y + (control.y - end.y) * 2 / 3)
                )
                current = end
            case .close:
                path.close()
                current = start
            }
        }
    }
}

// MARK: - Faces and sources

/// The glyphs of one font: the glyph ids of a run index them. Outlines are in font units, y up.
protocol GlyphFace: Sendable {
    /// The name the face's glyph runs carry, to find it again when they are drawn
    var name: String { get }
    var unitsPerEm: Int { get }
    /// The face's glyph for a character, nil when it has none
    func glyph(for scalar: Unicode.Scalar) -> GlyphID?
    func advance(of glyph: GlyphID) -> Int
    func outline(of glyph: GlyphID) -> GlyphOutline
}

/// Somewhere faces come from, asked in turn for each font of the text
protocol FontSource: Sendable {
    /// The face of one of the text's fonts nearest the weight and slant asked for; nil when this source lacks it
    mutating func face(for font: LayerTree.TextAttributes.Font, weight: Int, isItalic: Bool) -> (any GlyphFace)?
    /// Faces for the characters the text's own fonts lack, in order
    mutating func fallbackFaces() -> [any GlyphFace]
}

/// A face read from a font file with TrueType outlines
struct TrueTypeFace: GlyphFace {
    var name: String
    var font: FontFace

    var unitsPerEm: Int { font.unitsPerEm }

    func glyph(for scalar: Unicode.Scalar) -> GlyphID? {
        font.glyph(for: scalar)
    }

    func advance(of glyph: GlyphID) -> Int {
        font.advance(of: glyph)
    }

    func outline(of glyph: GlyphID) -> GlyphOutline {
        font.outline(of: glyph)
    }
}

extension TrueTypeText {

    /// The faces to draw `attributes` with, in order: each of its fonts from the first source that has
    /// it, then each source's fallbacks
    static func makeFaces(for attributes: LayerTree.TextAttributes) -> [Face] {
        sources.withLock { sources in
            var faces = [Face]()
            func append(_ face: (any GlyphFace)?, isFallback: Bool) {
                guard let face, !faces.contains(where: { $0.name == face.name }) else { return }
                faces.append(Face(glyphs: face, isFallback: isFallback))
            }
            for font in attributes.font {
                for index in sources.indices {
                    if let face = sources[index].face(
                        for: font,
                        weight: attributes.weight,
                        isItalic: attributes.isItalic
                    ) {
                        append(face, isFallback: false)
                        break
                    }
                }
            }
            for index in sources.indices {
                sources[index].fallbackFaces().forEach { append($0, isFallback: true) }
            }
            return faces
        }
    }

    /// The sources fonts are looked for in, in order
    private static let sources = Mutex<[any FontSource]>([EmbeddedFonts(), SystemFonts()])
}

// MARK: - @font-face

/// TrueType fonts embedded in the document with `@font-face`, or mapped by `SVGFonts`
struct EmbeddedFonts: FontSource {
    /// fonts read from their data, or nil when it could not be read
    private var fonts = [Data: FontFace?]()

    mutating func face(for font: LayerTree.TextAttributes.Font, weight: Int, isItalic: Bool) -> (any GlyphFace)? {
        switch font {
        case .truetype(let data):
            return face(for: data)
        case .synthesized(let font, _):
            return face(for: font, weight: weight, isItalic: isItalic)
        case .name, .postScript:
            return nil
        }
    }

    func fallbackFaces() -> [any GlyphFace] {
        []
    }

    private mutating func face(for data: Data) -> TrueTypeFace? {
        if fonts[data] == nil {
            // parsed once for every render, by the cache that loaded mapped fonts
            let font = try? FontCache.shared.face(for: .data(data))
            if font?.outlineFormat == .cff {
                LogSink.warning("text outlines from CFF fonts are not supported.")
            }
            // only TrueType outlines are read: other fonts are skipped for the next face
            fonts[data] = .some(font?.outlineFormat == .trueType ? font : nil)
        }
        guard let font = fonts[data] ?? nil else { return nil }
        return TrueTypeFace(name: "data:\(font.postScriptName ?? "font"):\(data.count)", font: font)
    }
}

// MARK: - System fonts

/// The TrueType fonts installed in the system's font directories, by family, full or PostScript name
struct SystemFonts: FontSource {

    /// Families installed on Linux, Windows and Android in place of the names SwiftDraw gives the generic
    /// families, and of their common relatives
    static let genericFamilies: [String: [String]] = {
        let serif = ["DejaVu Serif", "Liberation Serif", "Times New Roman", "Noto Serif", "FreeSerif"]
        let sans = ["DejaVu Sans", "Liberation Sans", "Arial", "Roboto", "Noto Sans", "FreeSans"]
        let mono = [
            "DejaVu Sans Mono", "Liberation Mono", "Courier New", "Noto Sans Mono", "Droid Sans Mono", "FreeMono",
        ]
        return [
            "serif": serif, "times": serif, "times new roman": serif,
            "sans-serif": sans, "helvetica": sans, "helvetica neue": sans, "arial": sans,
            "monospace": mono, "courier": mono, "courier new": mono, "menlo": mono,
        ]
    }()

    static var directories: [String] {
        #if os(WASI)
        return []
        #elseif os(Windows)
        return [(ProcessInfo.processInfo.environment["WINDIR"] ?? "C:\\Windows") + "\\Fonts"]
        #elseif os(Android)
        return ["/system/fonts", "/product/fonts"]
        #else
        var directories = ["/usr/share/fonts", "/usr/local/share/fonts"]
        if let home = ProcessInfo.processInfo.environment["HOME"] {
            directories += [home + "/.fonts", home + "/.local/share/fonts"]
        }
        return directories
        #endif
    }

    /// An installed font, read once for its names, weight and slant
    struct Entry {
        var path: String
        var names: Set<String>
        var weight: Int
        var isItalic: Bool
    }

    /// installed fonts, found on first use
    private var entries: [Entry]?
    /// fonts read by path, or nil when they could not be read
    private var loaded = [String: FontFace?]()

    mutating func face(for font: LayerTree.TextAttributes.Font, weight: Int, isItalic: Bool) -> (any GlyphFace)? {
        switch font {
        case .name(let name):
            let key = name.lowercased()
            return face(families: [key] + (Self.genericFamilies[key] ?? []), weight: weight, isItalic: isItalic)
        case .postScript(let name):
            return face(families: [name], weight: weight, isItalic: isItalic)
        case .synthesized(let font, _):
            return face(for: font, weight: weight, isItalic: isItalic)
        case .truetype:
            return nil
        }
    }

    /// The sans-serif fallbacks, then any installed font (the first by path)
    mutating func fallbackFaces() -> [any GlyphFace] {
        var faces = [any GlyphFace]()
        if let sans = face(families: Self.genericFamilies["sans-serif"]!, weight: 400, isItalic: false) {
            faces.append(sans)
        }
        for entry in loadEntries() {
            if let any = load(entry.path) {
                faces.append(any)
                break
            }
        }
        return faces
    }

    /// The installed face of the first of `families` found, nearest in weight and slant
    private mutating func face(families: [String], weight: Int, isItalic: Bool) -> TrueTypeFace? {
        let entries = loadEntries()
        for family in families.map({ $0.lowercased() }) {
            let best = entries.filter { $0.names.contains(family) }.min { a, b in
                Self.distance(a, weight: weight, isItalic: isItalic)
                    < Self.distance(b, weight: weight, isItalic: isItalic)
            }
            if let best, let face = load(best.path) {
                return face
            }
        }
        return nil
    }

    private static func distance(_ entry: Entry, weight: Int, isItalic: Bool) -> Int {
        abs(entry.weight - weight) + (entry.isItalic == isItalic ? 0 : 1000)
    }

    private mutating func load(_ path: String) -> TrueTypeFace? {
        if loaded[path] == nil {
            loaded[path] = .some(Self.readFont(at: path))
        }
        guard let font = loaded[path] ?? nil else { return nil }
        return TrueTypeFace(name: path, font: font)
    }

    /// The font at `path`, or nil when it can't be read or has no TrueType outlines (CFF or bitmap fonts)
    private static func readFont(at path: String) -> FontFace? {
        guard let font = try? FontFace(contentsOf: URL(fileURLWithPath: path)),
            font.outlineFormat == .trueType
        else {
            return nil
        }
        return font
    }

    private mutating func loadEntries() -> [Entry] {
        if let entries { return entries }
        var entries = [Entry]()
        for directory in Self.directories {
            guard let enumerator = FileManager.default.enumerator(atPath: directory) else { continue }
            var paths = [String]()
            while let file = enumerator.nextObject() as? String {
                let lowercased = file.lowercased()
                if lowercased.hasSuffix(".ttf") || lowercased.hasSuffix(".otf") {
                    paths.append(directory + "/" + file)
                }
            }
            for path in paths.sorted() {
                // only the names are kept: the font is read again when it is drawn
                guard let font = Self.readFont(at: path) else { continue }
                let names = [font.familyName, font.fullName, font.postScriptName].compactMap { $0?.lowercased() }
                entries.append(Entry(path: path, names: Set(names), weight: font.weight, isItalic: font.isItalic))
            }
        }
        self.entries = entries
        return entries
    }
}
#endif
