//
//  FontFaceContentsOfTests.swift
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

import Foundation
import SwiftDrawWOFF
import Testing

/// `FontFace(contentsOf:)` is SwiftDraw's own, uncached version of swift-woff2's (see `WOFF/VENDORED.md`), so it is
/// tested here rather than by the copied suite.
struct FontFaceContentsOfTests {

    @Test
    func readsFontFile() throws {
        let url = try Bundle.test.url(forResource: "Roboto-Regular.ttf")
        let font = try FontFace(contentsOf: url)
        #expect(font.postScriptName == "RobotoRegular")
        #expect(font.outlineFormat == .trueType)
    }

    @Test
    func missingFileThrowsResourceNotFound() {
        let url = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("\(UUID().uuidString).ttf")
        #expect(throws: FontFaceError.resourceNotFound(url.lastPathComponent)) {
            try FontFace(contentsOf: url)
        }
    }
}
