//
//  FontFaceError.swift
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

/// Why a font could not be read
package enum FontFaceError: Error, Hashable, Sendable {
    /// There is no font file with this name in the bundle, or at the URL, or it couldn't be read
    case resourceNotFound(String)
    /// The data is not a TrueType, OpenType, WOFF or WOFF2 font. TrueType collections (`.ttc`) are not supported.
    case unsupportedFormat
    /// The font's header or tables are malformed, or its WOFF or WOFF2 data could not be decompressed
    case invalidData
    /// The font lacks a table it needs, named by its tag
    case missingTable(String)
}
