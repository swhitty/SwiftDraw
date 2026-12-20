//
//  SVG.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 24/5/17.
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

import SwiftDrawDOM
public import Foundation

#if canImport(CoreGraphics)
import CoreGraphics

public final class SVGGCache: Sendable {

    public static let shared = SVGGCache()

    nonisolated(unsafe) private let cache: NSCache<Key, Box<SVG>>

    public init(totalCostLimit: Int = defaultTotalCostLimit) {
        self.cache = NSCache()
        cache.totalCostLimit = totalCostLimit
    }

    /// The SVG cached for a file loaded with these options and fonts.
    public func svg(fileURL: URL, options: SVG.Options = .default, fonts: SVGFonts? = nil) -> SVG? {
        cache.object(forKey: Key(fileURL: fileURL, options: options, fonts: fonts))?.value
    }

    /// Caches an SVG loaded from a file with these options and fonts.
    public func setSVG(_ svg: SVG, for fileURL: URL, options: SVG.Options = .default, fonts: SVGFonts? = nil) {
        cache.setObject(
            Box(svg),
            forKey: Key(fileURL: fileURL, options: options, fonts: fonts),
            cost: svg.commands.estimatedCost
        )
    }

    /// A file and the options and fonts it was loaded with: the same file loaded with others is another SVG.
    /// Fonts are compared by identity, and held so another configuration can't reuse their address.
    final class Key: NSObject {
        let fileURL: URL
        let options: Int
        let fonts: SVGFonts.Identity

        init(fileURL: URL, options: SVG.Options, fonts: SVGFonts?) {
            self.fileURL = fileURL
            self.options = options.rawValue
            self.fonts = SVGFonts.Identity(fonts)
        }

        override func isEqual(_ object: Any?) -> Bool {
            guard let other = object as? Key else { return false }
            return fileURL == other.fileURL && options == other.options && fonts == other.fonts
        }

        override var hash: Int {
            var hasher = Hasher()
            hasher.combine(fileURL)
            hasher.combine(options)
            hasher.combine(fonts)
            return hasher.finalize()
        }
    }

    final class Box<T: Hashable>: NSObject {
        let value: T
        init(_ value: T) { self.value = value }
    }

    public static var defaultTotalCostLimit: Int {
        #if canImport(WatchKit)
        // 2 MB
        return 2 * 1024 * 1024
        #elseif canImport(AppKit)
        // 200 MB
        return 200 * 1024 * 1024
        #else
        // 50 MB
        return 50 * 1024 * 1024
        #endif
    }
}
#endif
