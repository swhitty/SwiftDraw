//
//  SVGFonts.swift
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

import SwiftDrawDOM
import SwiftDrawWOFF
public import Foundation

#if !canImport(Darwin)
import Synchronization
#endif

/// The fonts to use for the font families an SVG asks for, without registering fonts with the system.
///
/// Each family, a CSS generic family such as `sans-serif` or a family name such as `Helvetica`, maps to targets
/// tried in order: another family, such as an installed font, or the faces of a font from files, data or a bundle. Fonts are chosen while
/// an SVG is parsed, so pass the same configuration wherever an SVG is loaded or rendered, or set
/// ``SVGFonts/default`` once at launch.
///
/// ```swift
/// SVGFonts.default = SVGFonts([
///     .sansSerif: [
///         .faces([.resource("Inter-Regular.woff2"), .resource("Inter-Bold.woff2")]),
///         .family(.name("Helvetica")),
///     ],
///     .name("Times"): [.file(URL(fileURLWithPath: "/fonts/SourceSerif.ttf"))],
/// ])
/// ```
///
/// The SVG's own `@font-face` rules win over a mapping. Font files are read and decoded once, through a cache
/// shared by every configuration and by `@font-face` fonts, the first time one of their faces is used.
///
/// TrueType and OpenType fonts load on every platform; WOFF and WOFF2 fonts only where `Compression` is available
/// (Apple platforms). Without CoreText (Linux, Windows, Android), SF Symbol export outlines text only from fonts
/// with TrueType outlines (`glyf`), not CFF, and an installed font is found only in the system's font directories.
/// Text none of whose families is found there falls back to the `serif` mapping, then `sans-serif` and `monospace`.
public final class SVGFonts: Sendable {

    /// The targets to try, in order, for each family an SVG may ask for.
    public let mappings: [Family: [Target]]

    public init(_ mappings: [Family: [Target]] = [:]) {
        self.mappings = mappings
    }

    /// The fonts used wherever none are passed. Set it once, at launch, before SVGs are loaded: an SVG that was
    /// already parsed keeps the fonts it was parsed with.
    public static var `default`: SVGFonts? {
        get { defaultFonts.withLock { $0 } }
        set { defaultFonts.withLock { $0 = newValue } }
    }

    private static let defaultFonts = Mutex<SVGFonts?>(nil)

    /// A family an SVG asks for: a CSS generic family or a family name.
    public enum Family: Hashable, Sendable, CustomStringConvertible {
        case serif
        case sansSerif
        case monospace
        case cursive
        case fantasy
        /// A family by name, such as `"Helvetica"`, even one spelled like a generic family.
        case name(String)

        /// A generic family by its CSS keyword (`serif`, `sans-serif`, `monospace`, `cursive` or `fantasy`, in any
        /// case), otherwise a family name.
        public init(_ string: String) {
            if let keyword = DOM.FontFamily.Keyword(rawValue: string.lowercased()) {
                self.init(keyword)
            } else {
                self = .name(string)
            }
        }

        init(_ family: DOM.FontFamily) {
            switch family {
            case .keyword(let keyword): self.init(keyword)
            case .name(let name): self = .name(name)
            }
        }

        init(_ keyword: DOM.FontFamily.Keyword) {
            switch keyword {
            case .serif: self = .serif
            case .sansSerif: self = .sansSerif
            case .monospace: self = .monospace
            case .cursive: self = .cursive
            case .fantasy: self = .fantasy
            }
        }

        /// The family as the SVG names it
        var domFamily: DOM.FontFamily {
            switch self {
            case .serif: return .keyword(.serif)
            case .sansSerif: return .keyword(.sansSerif)
            case .monospace: return .keyword(.monospace)
            case .cursive: return .keyword(.cursive)
            case .fantasy: return .keyword(.fantasy)
            case .name(let name): return .name(name)
            }
        }

        public var description: String {
            switch self {
            case .serif: return DOM.FontFamily.Keyword.serif.rawValue
            case .sansSerif: return DOM.FontFamily.Keyword.sansSerif.rawValue
            case .monospace: return DOM.FontFamily.Keyword.monospace.rawValue
            case .cursive: return DOM.FontFamily.Keyword.cursive.rawValue
            case .fantasy: return DOM.FontFamily.Keyword.fantasy.rawValue
            case .name(let name): return name
            }
        }
    }

    /// A font to try for a family. A target that can't be loaded is skipped for the next.
    public enum Target: Hashable, Sendable {
        /// Another family, used as if the SVG had asked for it: its own mapping, the SVG's `@font-face` fonts or the
        /// installed family (by family name, such as `"Inter"`, or one face by PostScript name, such as
        /// `"Inter-Bold"`), or a generic family's built-in font. A family already being resolved is not mapped
        /// again, so mappings can't loop.
        case family(Family)

        /// The faces of one family. Of the faces nearest the normal width, the one nearest the weight and style asked
        /// for is used, and bold or oblique is synthesized only when it has neither.
        case faces([Face])

        /// A font file, such as a `.ttf`, `.otf`, `.woff` or `.woff2`.
        public static func file(_ url: URL) -> Target {
            .faces([.file(url)])
        }

        /// Font data already in memory.
        public static func data(_ data: Data) -> Target {
            .faces([.data(data)])
        }

        /// A font file in a bundle, such as `"Inter-Regular.woff2"`.
        public static func resource(_ name: String, in bundle: Bundle = .main) -> Target {
            .faces([.resource(name, in: bundle)])
        }
    }

    /// Where one face of a font is: a TrueType or OpenType font, or a WOFF or WOFF2 font where `Compression` is
    /// available. Nothing is read until the face is first used; its family, weight and style are read from the font.
    public enum Face: Hashable, Sendable {
        /// A font file, read the first time the face is used.
        case file(URL)
        /// Font data already in memory.
        case data(Data)

        /// A font file in a bundle, such as `"Inter-Regular.woff2"`. A face the bundle doesn't have is skipped.
        public static func resource(_ name: String, in bundle: Bundle = .main) -> Face {
            .file(bundle.url(forResource: name, withExtension: nil) ?? bundle.bundleURL.appendingPathComponent(name))
        }
    }
}

// MARK: - Resolving faces

extension FontFace {

    /// How many `OS/2` width classes the font is from the normal width, 5
    var widthDistance: Int { abs(width - 5) }
}

extension SVGFonts {

    /// The fonts given for `fonts` where they are not nil, otherwise the default.
    static func resolve(_ fonts: SVGFonts?) -> SVGFonts? {
        fonts ?? .default
    }

    /// A face, loaded through `FontCache.shared`, with the weight, width and style read from it
    struct LoadedFace {
        var sfnt: Data
        var font: FontFace
        var weight: ClosedRange<Int>
        var style: DOM.FontStyle
    }

    /// The faces of a target that load; a face that can't is skipped.
    static func load(_ faces: [Face]) -> [LoadedFace] {
        faces.compactMap(load)
    }

    static func load(_ face: Face) -> LoadedFace? {
        let key: FontCache.Key
        switch face {
        case .file(let url): key = .url(url.standardizedFileURL)
        case .data(let data): key = .data(data)
        }
        guard let font = try? FontCache.shared.face(for: key),
            let sfnt = try? FontCache.shared.sfnt(for: key)
        else {
            return nil
        }
        let weight = min(max(font.weight, 1), 1000)
        return LoadedFace(sfnt: sfnt, font: font, weight: weight...weight, style: font.isItalic ? .italic : .normal)
    }

    /// The bytes of the first mapped face whose full name or PostScript name is `name`, ignoring case (`local()`
    /// in `@font-face`)
    func fontData(named name: String) -> Data? {
        for targets in mappings.values {
            for case .faces(let faces) in targets {
                for face in faces {
                    guard let loaded = Self.load(face) else { continue }
                    let names = [loaded.font.fullName, loaded.font.postScriptName].compactMap { $0 }
                    if names.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame }) {
                        return loaded.sfnt
                    }
                }
            }
        }
        return nil
    }

    /// Compares configurations by identity, holding the one it was made with so that a later
    /// configuration allocated at the same address can't be mistaken for it.
    struct Identity: Hashable, Sendable {
        let fonts: SVGFonts?

        init(_ fonts: SVGFonts?) {
            self.fonts = fonts
        }

        static func == (lhs: Identity, rhs: Identity) -> Bool {
            lhs.fonts === rhs.fonts
        }

        func hash(into hasher: inout Hasher) {
            hasher.combine(fonts.map(ObjectIdentifier.init))
        }
    }
}
