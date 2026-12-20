//
//  FontCache.swift
//  swift-woff2
//
//  Created by Simon Whitty on 8/2/26.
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

package import Foundation
import SwiftDrawDOM

#if canImport(CoreGraphics)
package import CoreGraphics
#endif

#if !canImport(Darwin)
import Synchronization
#endif

/// The fonts loaded by `FontFace` and by the SwiftUI, UIKit and AppKit extensions, shared so that each font is read
/// and decoded once.
///
/// Loading has two stages. The first, on every platform, reads the font and decodes WOFF or WOFF2 to TrueType or
/// OpenType bytes; `FontFace` is parsed from those bytes when it's first asked for. The second, only where
/// CoreGraphics is available, makes a `CGFont` from the bytes when one is first asked for, without registering it
/// with CoreText.
///
/// Memory the system can't purge counts against `budget`, and the least recently used fonts are dropped to keep
/// within it:
/// - A TrueType or OpenType file loaded from a URL costs nothing and is never dropped: its bytes are the
///   memory-mapped file, which the system can purge under memory pressure and read again.
/// - A WOFF or WOFF2 file loaded from a URL costs its decoded bytes, which are on the heap. The mapped file is
///   released once it's decoded.
/// - A font passed as `Data` costs that data and any decoded bytes.
package final class FontCache: Sendable {

    package static let shared = FontCache()

    package enum Key: Hashable, Sendable {
        /// A font file, read memory-mapped
        case url(URL)
        /// Font data passed in directly
        case data(Data)
    }

    /// The bytes the cache keeps that the system can't purge, before it drops the least recently used fonts
    package let budget: Int

    private let state = Mutex(State())

    package init(budget: Int = 32 * 1024 * 1024) {
        self.budget = budget
    }

    fileprivate struct State {
        var entries = [Key: Entry]()
        /// The bytes counted against `budget`
        var size = 0
        var clock = 0
    }

    struct Entry {
        /// The TrueType or OpenType bytes
        let sfnt: Data
        /// The bytes the entry holds that the system can't purge, counted against the budget
        let size: Int
        /// The `FontFace` read from `sfnt`, once it's asked for
        var face: Result<FontFace, FontFaceError>?
        #if canImport(CoreGraphics)
        /// The `CGFont` made from `sfnt`, once it's asked for; nil inside when CoreGraphics can't read it
        var graphicsFont: GraphicsFont?
        #endif
        /// When the entry was last used, to drop the least recently used
        var lastUse = 0
    }

    // MARK: - Stage 1: load and decode

    /// The `FontFace` for a font, loading and decoding it the first time
    package func face(for key: Key) throws(FontFaceError) -> FontFace {
        let face = state.withLock { state -> Result<FontFace, FontFaceError> in
            var entry: Entry
            do throws(FontFaceError) {
                entry = try state.loadEntry(for: key, budget: budget)
            } catch {
                return .failure(error)
            }
            if let cached = entry.face {
                return cached
            }
            let face: Result<FontFace, FontFaceError>
            do throws(FontFaceError) {
                face = .success(try FontFace(sfnt: entry.sfnt))
            } catch {
                face = .failure(error)
            }
            entry.face = face
            state.entries[key] = entry
            return face
        }
        return try face.get()
    }

    /// The TrueType or OpenType bytes of a font, loading and decoding it the first time
    package func sfnt(for key: Key) throws(FontFaceError) -> Data {
        let sfnt = state.withLock { state -> Result<Data, FontFaceError> in
            do throws(FontFaceError) {
                return .success(try state.loadEntry(for: key, budget: budget).sfnt)
            } catch {
                return .failure(error)
            }
        }
        return try sfnt.get()
    }

    // MARK: - Inspection

    /// Whether the cache holds a font
    package func contains(_ key: Key) -> Bool {
        state.withLock { $0.entries[key] != nil }
    }
}

private extension FontCache.State {

    /// The entry for a font, loading and decoding it the first time
    mutating func loadEntry(for key: FontCache.Key, budget: Int) throws(FontFaceError) -> FontCache.Entry {
        clock += 1
        if var entry = entries[key] {
            entry.lastUse = clock
            entries[key] = entry
            return entry
        }

        let sfnt: Data
        let size: Int
        switch key {
        case .url(let url):
            let data: Data
            do {
                data = try Data(contentsOf: url, options: .mappedIfSafe)
            } catch {
                throw .resourceNotFound(url.lastPathComponent)
            }
            sfnt = try FontFace.decodeSFNT(data)
            // a TrueType or OpenType file stays mapped, while decoded WOFF or WOFF2 bytes are on the heap
            size = sfnt.count == data.count ? 0 : sfnt.count
        case .data(let data):
            sfnt = try FontFace.decodeSFNT(data)
            // a TrueType font is kept as given, so its bytes are counted once
            size = data.count + (sfnt.count == data.count ? 0 : sfnt.count)
        }

        let entry = FontCache.Entry(sfnt: sfnt, size: size, lastUse: clock)
        entries[key] = entry
        self.size += size
        dropLeastRecentlyUsed(keeping: key, budget: budget)
        return entry
    }

    /// Drops the least recently used fonts that count against the budget until the rest fit, except `key`, which
    /// is kept even when it doesn't fit alone
    mutating func dropLeastRecentlyUsed(keeping key: FontCache.Key, budget: Int) {
        while size > budget {
            let oldest = entries.filter { $0.value.size > 0 && $0.key != key }.min {
                $0.value.lastUse < $1.value.lastUse
            }
            guard let oldest else { return }
            entries[oldest.key] = nil
            size -= oldest.value.size
        }
    }
}

extension FontCache.Key {

    /// The key of a font file in a bundle, or nil when the bundle doesn't have it
    package static func resource(_ name: String, in bundle: Bundle) -> Self? {
        bundle.url(forResource: name, withExtension: nil).map { .url($0.standardizedFileURL) }
    }
}

// MARK: - Stage 2: CGFont

#if canImport(CoreGraphics)
extension FontCache {

    /// A `CGFont`, which CoreGraphics may use from any thread
    struct GraphicsFont: @unchecked Sendable {
        var font: CGFont?
    }

    /// The `CGFont` for a font, loading the font and making the `CGFont` from its bytes the first time; nil when it
    /// can't be loaded or CoreGraphics can't read it. The font is not registered with CoreText.
    package func graphicsFont(for key: Key) -> CGFont? {
        let font = state.withLock { state -> GraphicsFont in
            guard var entry = try? state.loadEntry(for: key, budget: budget) else { return GraphicsFont() }
            if let cached = entry.graphicsFont {
                return cached
            }
            let font = GraphicsFont(font: CGDataProvider(data: entry.sfnt as CFData).flatMap { CGFont($0) })
            entry.graphicsFont = font
            state.entries[key] = entry
            return font
        }
        return font.font
    }
}
#endif
