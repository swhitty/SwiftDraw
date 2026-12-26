//
//  CommandLine.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 23/11/18.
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

import Foundation
import SwiftDraw

extension SwiftDraw.CommandLine {

    static func run(
        with args: [String] = Swift.CommandLine.arguments,
        baseDirectory: URL = .currentDirectory
    ) -> ExitCode {

        guard let config = try? parseConfiguration(from: args, baseDirectory: baseDirectory) else {
            Log.error("Invalid Syntax.")
            printHelp()
            return .error
        }

        Log.handler = Log.standardStreams(minimumLevel: config.logLevel)

        let data: Data
        do {
            data = try processImage(with: config)
        } catch Error.fileNotFound {
            Log.error("Failure: File does not exist.")
            return .error
        } catch {
            Log.error("Failure: \(error.localizedDescription)")
            printHelp()
            return .error
        }

        do {
            try data.write(to: config.output)
            Log.info("Created: \(config.output.path)")
        } catch _ {
            Log.error("Failure: \(config.output.path)")
        }

        return .ok
    }

    static func printHelp() {
        Log.info(
            """

            swiftdraw, version 0.31.0
            copyright (c) 2026 Simon Whitty

            usage: swiftdraw <file.svg> [--format png | pdf | jpeg | swift | sfsymbol] [--size wxh] [--scale 1x | 2x | 3x]

            <file> svg file to be processed

            Options:
             --format      format to output image: png | pdf | jpeg | swift | sfsymbol
             --size        size of output image: 100x200
             --scale       scale of output image: 1x | 2x | 3x
             --insets      crop inset of output image: top,left,bottom,right
             --precision   maximum number of decimal places
             --output      optional path of output file
             --quiet       suppress warnings and progress, reporting failures only
             --font        map a font family to another family or a font file, repeatable: <family>=<name-or-path>
                           e.g. --font sans-serif=Inter --font Helvetica=./Inter.woff2

             --hide-unsupported-filters   hide elements with unsupported filters.
             --disable-filters            draw elements with filters without applying them.
             --software-filters           swiftui code only: leave out the filters SwiftUI would draw, as other code does.

            Available keys for --format swift:
             --api                api of generated code:  swiftui | appkit | uikit

            Available keys for --format sfsymbol:
             --insets                   alignment of regular variant: top,left,bottom,right | auto
             --size                     size category to generate: small, medium large. (default is small)
             --ultralight               svg file of ultralight variant
             --ultralight-insets        alignment of ultralight variant: top,left,bottom,right | auto
             --ultralight-stroke-width  auto-generate ultralight variant by scaling regular stroke-width: 0.5 | 50%
             --black                    svg file of black variant
             --black-insets             alignment of black variant: top,left,bottom,right | auto
             --black-stroke-width       auto-generate black variant by scaling regular stroke-width: 2.0 | 200%
             --legacy                   use the original, less precise alignment logic from earlier swiftdraw versions.

            Notes:
             An explicit --ultralight or --black file always wins over the matching stroke-width flag.
             Stroke-width scaling has no effect on shapes that lack a stroke (a warning is printed).


            """
        )
    }
}

extension SwiftDraw.CommandLine {

    // Represents the exit codes to the command line. See `man sysexits` for more information.
    enum ExitCode: Int32 {
        case ok = 0  // EX_OK
        case error = 70  // EX_SOFTWARE
    }
}

private extension URL {
    static var currentDirectory: URL {
        return URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
    }
}

private extension CommandLine.Size {

    var cgValue: CGSize? {
        switch self {
        case .default:
            return nil
        case .custom(width: let width, height: let height):
            return CGSize(width: CGFloat(width), height: CGFloat(height))
        }
    }

    var renderSize: CGTextRenderer.Size? {
        switch self {
        case .default:
            return nil
        case .custom(width: let width, height: let height):
            return (width: width, height: height)
        }
    }
}
