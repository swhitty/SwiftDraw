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
import SwiftDrawDOM
import SwiftDrawWOFF
#if !canImport(Darwin)
import Synchronization
#endif

/// Crude text where CoreText is missing (Linux, Windows, Android, WASI), so that SF Symbol export can
/// turn a glyph or two into outlines: one glyph per character from a TrueType font's `cmap`, laid out
/// by advance width, with no shaping, kerning, ligatures or synthesized bold and oblique. Fonts come
/// from `@font-face` (TrueType data), then the system's font directories by family name.
enum TrueTypeText {

    /// A font and the name its glyph runs carry, to find it again when they are drawn
    struct Face {
        var name: String
        var font: TrueTypeFont
    }

    /// Shapes `text` one glyph per Unicode scalar, each from the first face that has it
    static func makeShapedText(
        _ text: String,
        with attributes: LayerTree.TextAttributes
    ) -> [LayerTree.Builder.ShapedRun] {
        let faces = makeFaces(for: attributes)
        guard !faces.isEmpty else { return [] }
        var runs = [LayerTree.Builder.ShapedRun]()
        var x = LayerTree.Float(0)
        var index = 0
        for scalar in text.unicodeScalars {
            var face = faces[0]
            var glyph = UInt16(0)
            for candidate in faces {
                let found = candidate.font.glyph(for: scalar)
                if found != 0 {
                    face = candidate
                    glyph = found
                    break
                }
            }
            let scale = attributes.size / LayerTree.Float(face.font.unitsPerEm)
            let advance = LayerTree.Float(face.font.advance(of: glyph)) * scale
            let shaped = LayerTree.Builder.ShapedGlyph(glyph: glyph, x: x, advance: advance, index: index)
            if runs.last?.fontName == face.name {
                runs[runs.count - 1].glyphs.append(shaped)
            } else {
                runs.append(LayerTree.Builder.ShapedRun(fontName: face.name, glyphs: [shaped]))
            }
            x += advance
            index += scalar.utf16.count
        }
        return runs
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
                appendOutline(of: glyph.glyph, in: face.font, size: attributes.size, at: origin, to: path)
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
                of: glyph,
                in: face.font,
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
        of glyph: UInt16,
        in font: TrueTypeFont,
        size: LayerTree.Float,
        at origin: LayerTree.Point,
        scaleX: LayerTree.Float = 1,
        to path: LayerTree.Path
    ) {
        let scale = Double(size) / Double(font.unitsPerEm)
        func point(_ x: Double, _ y: Double) -> LayerTree.Point {
            LayerTree.Point(origin.x + LayerTree.Float(x * scale) * scaleX, origin.y - LayerTree.Float(y * scale))
        }
        var current = origin
        var start = origin
        for segment in font.outline(of: glyph) {
            switch segment {
            case let .move(x, y):
                current = point(x, y)
                start = current
                path.move(to: current)
            case let .line(x, y):
                current = point(x, y)
                path.line(to: current)
            case let .quad(x, y, cx, cy):
                // a quadratic as a cubic: each control point 2/3 of the way to the quadratic's
                let end = point(x, y)
                let control = point(cx, cy)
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

// MARK: - Fonts

extension TrueTypeText {

    /// The faces to draw `attributes` with, in order: each of its fonts that is found, then the
    /// sans-serif fallbacks, then any installed font
    static func makeFaces(for attributes: LayerTree.TextAttributes) -> [Face] {
        state.withLock { state in
            var faces = [Face]()
            func append(_ face: Face?) {
                guard let face, !faces.contains(where: { $0.name == face.name }) else { return }
                faces.append(face)
            }
            for font in attributes.font {
                append(state.face(for: font, weight: attributes.weight, isItalic: attributes.isItalic))
            }
            append(state.systemFace(families: genericFamilies["sans-serif"]!, weight: 400, isItalic: false))
            append(state.anySystemFace())
            return faces
        }
    }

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

    static var fontDirectories: [String] {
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

    private static let state = Mutex(FontState())

    /// An installed font, read once for its names, weight and slant
    struct SystemFont {
        var path: String
        var names: Set<String>
        var weight: Int
        var isItalic: Bool
    }

    struct FontState {
        /// installed fonts, found on first use
        var system: [SystemFont]?
        /// fonts read by path, or nil when they could not be read
        var loaded = [String: TrueTypeFont?]()
        var embedded = [Data: TrueTypeFont?]()

        mutating func face(
            for font: LayerTree.TextAttributes.Font,
            weight: Int,
            isItalic: Bool
        ) -> Face? {
            switch font {
            case .truetype(let data):
                return embeddedFace(data)
            case .name(let name):
                let key = name.lowercased()
                return systemFace(
                    families: [key] + (TrueTypeText.genericFamilies[key] ?? []),
                    weight: weight,
                    isItalic: isItalic
                )
            case .postScript(let name):
                return systemFace(families: [name.lowercased()], weight: weight, isItalic: isItalic)
            case .synthesized(let font, _):
                return face(for: font, weight: weight, isItalic: isItalic)
            }
        }

        mutating func embeddedFace(_ data: Data) -> Face? {
            if embedded[data] == nil {
                do {
                    embedded[data] = .some(try TrueTypeFont(data: data))
                } catch TrueTypeFont.Error.unsupportedOutlines {
                    LogSink.warning("text outlines from CFF fonts are not supported.")
                    embedded[data] = .some(nil)
                } catch {
                    embedded[data] = .some(nil)
                }
            }
            guard let font = embedded[data] ?? nil else { return nil }
            return Face(name: "data:\(font.postScriptName ?? "font"):\(data.count)", font: font)
        }

        /// The installed face of the first of `families` found (by family, full or PostScript name),
        /// nearest in weight and slant
        mutating func systemFace(families: [String], weight: Int, isItalic: Bool) -> Face? {
            let system = loadSystemFonts()
            for family in families.map({ $0.lowercased() }) {
                let candidates = system.filter { $0.names.contains(family) }
                let best = candidates.min { a, b in
                    distance(a, weight: weight, isItalic: isItalic) < distance(b, weight: weight, isItalic: isItalic)
                }
                if let best, let face = loadFace(at: best.path) {
                    return face
                }
            }
            return nil
        }

        /// Any installed font, the first by path
        mutating func anySystemFace() -> Face? {
            for font in loadSystemFonts() {
                if let face = loadFace(at: font.path) { return face }
            }
            return nil
        }

        func distance(_ font: SystemFont, weight: Int, isItalic: Bool) -> Int {
            abs(font.weight - weight) + (font.isItalic == isItalic ? 0 : 1000)
        }

        mutating func loadFace(at path: String) -> Face? {
            if loaded[path] == nil {
                loaded[path] = .some(Self.readFont(at: path))
            }
            guard let font = loaded[path] ?? nil else { return nil }
            return Face(name: path, font: font)
        }

        static func readFont(at path: String) -> TrueTypeFont? {
            guard let data = try? Data(contentsOf: URL(fileURLWithPath: path), options: .mappedIfSafe) else {
                return nil
            }
            return try? TrueTypeFont(data: data)
        }

        mutating func loadSystemFonts() -> [SystemFont] {
            if let system { return system }
            var fonts = [SystemFont]()
            for directory in TrueTypeText.fontDirectories {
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
                    fonts.append(
                        SystemFont(
                            path: path,
                            names: Set(names),
                            weight: font.weight,
                            isItalic: font.isItalic
                        )
                    )
                }
            }
            system = fonts
            return fonts
        }
    }
}
#endif
