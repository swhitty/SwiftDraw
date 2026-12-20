//
//  CommandLine.FontTests.swift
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

@testable import SwiftDraw
import Foundation
import Testing

struct CommandLineFontTests {

    /// The fixtures' folder, so `--font` paths can be relative to it
    private let directory: URL

    init() throws {
        directory = try Bundle.test.url(forResource: "Roboto-Regular.ttf").deletingLastPathComponent()
    }

    private func fonts(_ args: String...) throws -> SVGFonts? {
        try CommandLine.parseConfiguration(
            from: ["swiftdraw", "file.svg", "--format", "sfsymbol"] + args,
            baseDirectory: directory
        ).fonts
    }

    private func file(_ name: String) -> URL {
        URL(fileURLWithPath: name, relativeTo: directory).standardizedFileURL
    }

    @Test
    func noFontsByDefault() throws {
        #expect(try fonts() == nil)
    }

    @Test
    func nameMapsKeyword() throws {
        let fonts = try #require(try fonts("--font", "sans-serif=Inter"))
        #expect(fonts.mappings == [.sansSerif: [.family(.name("Inter"))]])
    }

    @Test
    func keywordMapsToKeyword() throws {
        let fonts = try #require(try fonts("--font", "cursive=Serif"))
        #expect(fonts.mappings == [.cursive: [.family(.serif)]])
    }

    @Test
    func fileMapsFamilyName() throws {
        let fonts = try #require(try fonts("--font", "Helvetica=./Roboto-Regular.ttf"))
        #expect(fonts.mappings == [.name("Helvetica"): [.file(file("Roboto-Regular.ttf"))]])
    }

    @Test(arguments: ["Roboto-Regular.ttf", "SourceCodePro-Regular.otf", "Roboto-Regular.woff", "Roboto-Regular.woff2"])
    func fontExtensionsAreFiles(name: String) throws {
        let fonts = try #require(try fonts("--font", "serif=\(name)"))
        #expect(fonts.mappings == [.serif: [.file(file(name))]])
    }

    @Test
    func repeatedFamilyKeepsOrderAndGroupsConsecutiveFiles() throws {
        let fonts = try #require(
            try fonts(
                "--font",
                "sans-serif=Roboto-Regular.ttf",
                "--font",
                "monospace=Menlo",
                "--font",
                "sans-serif=Silkscreen-Regular.ttf",
                "--font",
                "sans-serif=Inter",
                "--font",
                "sans-serif=SourceCodePro-Regular.otf",
                "--size",
                "small"
            )
        )
        #expect(
            fonts.mappings == [
                .sansSerif: [
                    .faces([.file(file("Roboto-Regular.ttf")), .file(file("Silkscreen-Regular.ttf"))]),
                    .family(.name("Inter")),
                    .file(file("SourceCodePro-Regular.otf")),
                ],
                .monospace: [.family(.name("Menlo"))],
            ]
        )
    }

    @Test(arguments: [
        ["--font"], ["--font", "sans-serif"], ["--font", "=Inter"], ["--font", "sans-serif="],
        ["--font", "serif=Missing-\(UUID().uuidString).ttf"],
    ])
    func invalidFontIsRejected(args: [String]) {
        #expect(throws: (any Error).self) {
            try CommandLine.parseConfiguration(
                from: ["swiftdraw", "file.svg", "--format", "sfsymbol"] + args,
                baseDirectory: directory
            )
        }
    }

    @Test
    func mappedFontReachesTheLayerTree() throws {
        let fonts = try fonts("--font", "sans-serif=Silkscreen-Regular.ttf")
        let silkscreen = try Data(contentsOf: file("Silkscreen-Regular.ttf"))
        #expect(
            try SVGFontsTests.fonts(#"<text font-family="sans-serif">a</text>"#, fonts: fonts) == [
                [.truetype(silkscreen)]
            ]
        )
    }
}
