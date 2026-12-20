//
//  WOFFDecoder.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 2/12/26.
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

#if canImport(Compression)
package import Foundation

/// SwiftDraw's entry point for decoding WOFF and WOFF2 fonts, on platforms with Compression.
///
/// The other files are vendored from swift-woff2 (see `WOFF/VENDORED.md`). Their declarations that are `public`
/// upstream are `package` here, so SwiftDraw's targets use `FontFace`, `GlyphID`, `GlyphOutline`, `TextLayout` and
/// `FontFaceError` directly; nothing in this module is exported to SwiftDraw's clients.
package enum WOFFDecoder {

    /// Decodes a WOFF file to TrueType or OpenType data.
    package static func decodeWOFF(_ data: Data) throws -> Data {
        try WOFF(data: data).fontData
    }

    /// Decodes a WOFF2 file to TrueType or OpenType data.
    package static func decodeWOFF2(_ data: Data) throws -> Data {
        try WOFF2(data: data).fontData
    }
}
#endif
