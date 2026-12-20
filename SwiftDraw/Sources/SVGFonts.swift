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

/// Fonts an SVG can use that it doesn't embed, and the families to use for the families it asks for.
///
/// Fonts are chosen while the SVG is parsed, so pass the same configuration wherever an SVG is loaded or
/// rendered. It is immutable: create one and reuse it. Files are read the first time one of their faces is
/// used and kept for the life of the configuration. Nothing is registered with the system.
///
/// The SVG's own `@font-face` rules win over supplied faces of the same family, and supplied faces win
/// over installed fonts.
public final class SVGFonts: Sendable {

    /// Faces of families the SVG may name, matched by weight and style as `@font-face` rules are.
    public let faces: [Face]

    /// The families to try, in order, for a generic family or a family name the SVG asks for. Each may
    /// name supplied faces or installed fonts; they are not looked up in `families` again.
    public let families: [Family: [String]]

    private let loaded: Mutex<[Int: LoadedFace]>

    public init(faces: [Face] = [], families: [Family: [String]] = [:]) {
        self.faces = faces
        self.families = families
        self.loaded = Mutex([:])
    }

    /// A family the SVG asks for: a CSS generic family or a family name.
    public enum Family: Hashable, Sendable {
        case keyword(Keyword)
        case name(String)

        public enum Keyword: String, Hashable, Sendable, CaseIterable {
            case serif
            case sansSerif = "sans-serif"
            case monospace
            case cursive
            case fantasy
        }
    }

    /// One face of a family: a TrueType or OpenType font, or a WOFF or WOFF2 font on Apple platforms.
    public struct Face: Hashable, Sendable {
        public var family: String
        public var source: Source
        /// The CSS weight of the face, 1–1000.
        public var weight: Int
        public var style: Style

        public init(family: String, source: Source, weight: Int = 400, style: Style = .normal) {
            self.family = family
            self.source = source
            self.weight = weight
            self.style = style
        }

        /// A face read from a font file the first time it is used.
        public init(family: String, fileURL: URL, weight: Int = 400, style: Style = .normal) {
            self.init(family: family, source: .fileURL(fileURL), weight: weight, style: style)
        }

        /// A face from font data already in memory.
        public init(family: String, data: Data, weight: Int = 400, style: Style = .normal) {
            self.init(family: family, source: .data(data), weight: weight, style: style)
        }

        /// A face read from a font file in a bundle, such as `"BrandSans-Bold.woff2"`, the first time it is used.
        public init(
            family: String,
            filename: String,
            in bundle: Bundle = .main,
            weight: Int = 400,
            style: Style = .normal
        ) {
            self.init(family: family, source: .file(named: filename, in: bundle), weight: weight, style: style)
        }

        /// Where a face's font comes from.
        public struct Source: Hashable, Sendable {
            enum Storage: Hashable, Sendable {
                case fileURL(URL)
                case data(Data)
            }

            let storage: Storage

            /// A font file, read the first time the face is used.
            public static func fileURL(_ url: URL) -> Source {
                Source(storage: .fileURL(url))
            }

            /// Font data already in memory.
            public static func data(_ data: Data) -> Source {
                Source(storage: .data(data))
            }

            /// A font file in a bundle, read the first time the face is used. A file the bundle doesn't
            /// contain can't be read, so its face is skipped.
            public static func file(named filename: String, in bundle: Bundle = .main) -> Source {
                let url =
                    bundle.url(forResource: filename, withExtension: nil)
                    ?? bundle.bundleURL.appendingPathComponent(filename)
                return .fileURL(url)
            }
        }

        public enum Style: Hashable, Sendable {
            case normal
            case italic
            case oblique
        }
    }
}

// MARK: - Resolving faces

extension SVGFonts {

    /// A supplied face of a family, by its index in `faces`.
    struct Candidate {
        var index: Int
        var weight: ClosedRange<Int>
        var style: DOM.FontStyle
    }

    func candidates(for family: String) -> [Candidate] {
        faces.indices.compactMap { index in
            let face = faces[index]
            guard face.family == family else { return nil }
            let weight = min(max(face.weight, 1), 1000)
            return Candidate(index: index, weight: weight...weight, style: face.style.domStyle)
        }
    }

    func families(for family: DOM.FontFamily) -> [String]? {
        switch family {
        case .keyword(let keyword):
            return Family.Keyword(rawValue: keyword.rawValue).flatMap { families[.keyword($0)] }
        case .name(let name):
            return families[.name(name)]
        }
    }

    /// The font data of a face; nil when it can't be read.
    func fontData(at index: Int) -> Data? {
        load(at: index).data
    }

    /// The first face whose full name or PostScript name is `name`, ignoring case (`local()` in `@font-face`).
    func fontData(named name: String) -> Data? {
        let name = name.lowercased()
        for index in faces.indices {
            let face = load(at: index)
            if let data = face.data, face.names.contains(name) {
                return data
            }
        }
        return nil
    }

    private func load(at index: Int) -> LoadedFace {
        if let face = loaded.withLock({ $0[index] }) {
            return face
        }
        // read outside the lock; two threads may both read a face, and either result is kept
        let face = LoadedFace(source: faces[index].source)
        return loaded.withLock { loaded in
            if let existing = loaded[index] { return existing }
            loaded[index] = face
            return face
        }
    }

    struct LoadedFace: Sendable {
        var data: Data?
        /// The full and PostScript names, lowercased
        var names: Set<String>

        init(source: Face.Source) {
            let data: Data?
            switch source.storage {
            case .data(let d):
                data = Self.decode(d)
            case .fileURL(let url):
                data = (try? Data(contentsOf: url, options: .mappedIfSafe)).flatMap(Self.decode)
            }
            self.data = data
            self.names = Set((data.map(FontNameTable.names(in:)) ?? []).map { $0.lowercased() })
        }

        /// TrueType or OpenType data, decoding WOFF and WOFF2
        static func decode(_ data: Data) -> Data? {
            switch data.prefix(4) {
            case Data("wOFF".utf8):
                #if canImport(Compression)
                return try? WOFFDecoder.decodeWOFF(data)
                #else
                return nil
                #endif
            case Data("wOF2".utf8):
                #if canImport(Compression)
                return try? WOFFDecoder.decodeWOFF2(data)
                #else
                return nil
                #endif
            default:
                return data
            }
        }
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

private extension SVGFonts.Face.Style {
    var domStyle: DOM.FontStyle {
        switch self {
        case .normal: return .normal
        case .italic: return .italic
        case .oblique: return .oblique
        }
    }
}
