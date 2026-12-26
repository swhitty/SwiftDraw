//
//  CommandLine.Arguments.swift
//  SwiftDraw
//
//  Created by Simon Whitty on 7/12/18.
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

extension CommandLine {

    enum Modifier: String {
        case format
        case output
        case size
        case insets
        case scale
        case precision
        case api
        case ultralight
        case ultralightInsets
        case ultralightStrokeWidth
        case black
        case blackInsets
        case blackStrokeWidth
        case hideUnsupportedFilters
        case disableFilters
        case softwareFilters
        case legacy
        case quiet

        var hasValue: Bool {
            switch self {
            case .hideUnsupportedFilters, .disableFilters, .softwareFilters, .legacy, .quiet:
                return false
            default:
                return true
            }
        }

        static func make(from text: String) -> Self? {
            if let modifier = Modifier(rawValue: text) {
                return modifier
            }

            switch text {
            case "ultralight-insets":
                return .ultralightInsets
            case "ultralight-stroke-width":
                return .ultralightStrokeWidth
            case "black-insets":
                return .blackInsets
            case "black-stroke-width":
                return .blackStrokeWidth
            case "hide-unsupported-filters":
                return .hideUnsupportedFilters
            case "disable-filters":
                return .disableFilters
            case "software-filters":
                return .softwareFilters
            default:
                return nil
            }
        }
    }

    static func parseModifiers(from args: [String]) throws -> [Modifier: String?] {
        var args = args
        var modifiers = [Modifier: String?]()
        while let pair = try args.takeModifier() {
            if modifiers.keys.contains(pair.0) == false {
                modifiers[pair.0] = pair.1
            } else {
                throw Error.invalid
            }
        }

        guard args.isEmpty else {
            throw CommandLine.Error.invalid
        }

        return modifiers
    }

    public enum Error: Swift.Error {
        case invalid
        case unsupported
        case fileNotFound
    }
}

private extension Array where Element == String {

    mutating func takeModifier() throws -> (CommandLine.Modifier, String?)? {
        guard !isEmpty else {
            return nil
        }

        guard self[0].hasPrefix("--"),
            let modifier = CommandLine.Modifier.make(from: String(self[0].dropFirst(2)))
        else {
            throw CommandLine.Error.invalid
        }

        if modifier.hasValue {
            guard count > 1 else {
                throw CommandLine.Error.invalid
            }
            defer { removeFirst(2) }
            return (modifier, self[1])
        } else {
            removeFirst(1)
            return (modifier, nil)
        }
    }
}
