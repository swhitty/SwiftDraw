//
//  SystemFontsTests.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 21/12/26.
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
import Testing
@testable import SwiftDraw

/// Installed fonts, found in a folder of each test's own
final class SystemFontsTests {

    private let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("system-fonts-\(UUID().uuidString)")
    private let roboto: Data

    init() throws {
        roboto = try Data(contentsOf: Bundle.test.url(forResource: "Roboto-Regular.ttf"))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: directory)
    }

    private func install(_ data: Data, at path: String) throws {
        let url = directory.appendingPathComponent(path)
        try FileManager.default.createDirectory(
            at: url.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        try data.write(to: url)
    }

    /// The path of the face found for Roboto, within the folder
    private func face(weight: Int = 400, isItalic: Bool = false) -> String? {
        var fonts = SystemFonts(directories: [directory.path])
        let face = fonts.face(for: .name("Roboto"), weight: weight, isItalic: isItalic)
        return face.map { String($0.name.dropFirst(directory.path.count + 1)) }
    }

    @Test
    func fontsAreFoundInSubdirectories() throws {
        try install(roboto, at: "truetype/roboto/Roboto.TTF")
        try install(Data("not a font".utf8), at: "truetype/README")
        #expect(SystemFonts.fontPaths(in: directory.path) == [directory.path + "/truetype/roboto/Roboto.TTF"])
        #expect(face() == "truetype/roboto/Roboto.TTF")
    }

    @Test
    func missingDirectoryHasNoFonts() {
        #expect(SystemFonts.fontPaths(in: directory.path + "/none").isEmpty)
    }

    // creating a link needs a privilege on Windows
    #if !os(Windows)
    @Test
    func fontsAreFoundInLinkedDirectories() throws {
        try install(roboto, at: "elsewhere/Roboto.ttf")
        let fonts = directory.appendingPathComponent("fonts")
        try FileManager.default.createDirectory(at: fonts, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(
            at: fonts.appendingPathComponent("custom"),
            withDestinationURL: directory.appendingPathComponent("elsewhere")
        )
        #expect(SystemFonts.fontPaths(in: fonts.path) == [fonts.path + "/custom/Roboto.ttf"])
    }

    @Test
    func linkToAParentDirectoryEnds() throws {
        try install(roboto, at: "a/Roboto.ttf")
        try FileManager.default.createSymbolicLink(
            at: directory.appendingPathComponent("a/loop"),
            withDestinationURL: directory
        )
        #expect(SystemFonts.fontPaths(in: directory.path) == [directory.path + "/a/Roboto.ttf"])
    }
    #endif

    @Test
    func boldFaceWithoutOS2IsMatched() throws {
        try install(roboto.withoutOS2(macStyle: 0), at: "a.ttf")
        try install(roboto.withoutOS2(macStyle: 0x1), at: "b.ttf")
        #expect(face() == "a.ttf")
        #expect(face(weight: 700) == "b.ttf")
    }

    @Test
    func faceOfNormalWidthIsPreferred() throws {
        try install(roboto.withOS2(weight: 700, width: 3), at: "a-condensed.ttf")
        try install(roboto, at: "b.ttf")
        #expect(face() == "b.ttf")
        #expect(face(weight: 700) == "b.ttf")
    }
}
#endif
