//
//  SVGOutput.swift
//  swift-bezier-path
//
//  Created by Simon Whitty on 19/12/26.
//  Copyright 2026 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/swift-bezier-path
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

//  Test-only: writes SVGs to <package>/TestOutput and keeps a gallery page,
//  TestOutput/index.html, listing every SVG written so far.

import Foundation
import Testing

enum SVGOutput {

    /// `<package>/TestOutput`, found from this file's location.
    static let directory: URL = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()  // Support
        .deletingLastPathComponent()  // Tests
        .deletingLastPathComponent()  // package root
        .appendingPathComponent("TestOutput", isDirectory: true)

    /// Writes `document` to `TestOutput/<name>.svg` and attaches it to the
    /// current test, so it also appears in Xcode's test report.
    /// `name` may contain folders, such as `"bounds/circle"`.
    @discardableResult
    static func write(_ document: SVGDocument, to name: String) -> URL {
        let svg = document.render()
        let url = directory.appendingPathComponent(name + ".svg")
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try Data(svg.utf8).write(to: url, options: writingOptions)
            try writeIndex()
        } catch {
            Issue.record("Could not write \(url.path): \(error)")
        }
        Attachment.record(svg, named: name.replacingOccurrences(of: "/", with: "-") + ".svg")
        return url
    }

    /// Atomic, because tests running in parallel rewrite the index at the same time, and on Windows a plain write
    /// fails while another test has the file open. WASI has no atomic writes, as it has no temporary files.
    #if os(WASI)
    private static let writingOptions: Data.WritingOptions = []
    #else
    private static let writingOptions: Data.WritingOptions = .atomic
    #endif

    /// Rebuilt after every write, so it lists every SVG in the folder,
    /// including ones from earlier runs.
    private static func writeIndex() throws {
        let files = (try FileManager.default.subpathsOfDirectory(atPath: directory.path))
            .filter { $0.hasSuffix(".svg") }
            .sorted()

        var sections: [(String, [String])] = []
        for file in files {
            let folder = file.contains("/") ? String(file[..<file.lastIndex(of: "/")!]) : ""
            if sections.last?.0 == folder {
                sections[sections.count - 1].1.append(file)
            } else {
                sections.append((folder, [file]))
            }
        }

        var html = """
            <!doctype html>
            <meta charset="utf-8">
            <title>BezierPath test output</title>
            <style>
              body { font: 14px -apple-system, system-ui, sans-serif; margin: 24px; background: #f6f7f9; color: #111827; }
              h1 { font-size: 20px; }
              h2 { font-size: 16px; margin-top: 32px; }
              .grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(260px, 1fr)); gap: 16px; }
              figure { margin: 0; background: #fff; border: 1px solid #e5e7eb; border-radius: 8px; padding: 8px; }
              figure img { width: 100%; height: auto; display: block; }
              figcaption { font: 12px ui-monospace, Menlo, monospace; margin-top: 6px; overflow-wrap: anywhere; }
              a { color: inherit; text-decoration: none; }
            </style>
            <h1>BezierPath test output</h1>
            <p>\(files.count) SVGs. Reload after a test run; click one to open it full size.</p>

            """
        for (folder, files) in sections {
            html += "<h2>\(folder.isEmpty ? "(root)" : folder)</h2>\n<div class=\"grid\">\n"
            for file in files {
                let name = (file as NSString).lastPathComponent.replacingOccurrences(of: ".svg", with: "")
                html +=
                    "<figure><a href=\"\(file)\"><img src=\"\(file)\" loading=\"lazy\"><figcaption>\(name)</figcaption></a></figure>\n"
            }
            html += "</div>\n"
        }
        try Data(html.utf8).write(to: directory.appendingPathComponent("index.html"), options: writingOptions)
    }
}
