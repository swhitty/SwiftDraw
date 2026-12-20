//
//  SVGPathParserTests.swift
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

import Testing
@testable import SwiftDrawBezierPath

struct SVGPathParserTests {

    @Test
    func parsesAbsoluteCommands() throws {
        let segments = try SVGPathParser.parse("M 10 20 L 30 40 C 1 2 3 4 5 6 Z")
        #expect(
            segments == [
                .move(to: Point(10, 20)),
                .line(to: Point(30, 40)),
                .curve(to: Point(5, 6), control1: Point(1, 2), control2: Point(3, 4)),
                .close,
            ]
        )
    }

    @Test
    func extraPairsAfterMoveAreLines() throws {
        let segments = try SVGPathParser.parse("M 0 0 10 10 20 0")
        #expect(
            segments == [
                .move(to: Point(0, 0)),
                .line(to: Point(10, 10)),
                .line(to: Point(20, 0)),
            ]
        )
    }

    @Test
    func commandsRepeatImplicitly() throws {
        let segments = try SVGPathParser.parse("M 0 0 L 1 1 2 2 C 1 1 2 2 3 3 4 4 5 5 6 6")
        #expect(
            segments == [
                .move(to: Point(0, 0)),
                .line(to: Point(1, 1)),
                .line(to: Point(2, 2)),
                .curve(to: Point(3, 3), control1: Point(1, 1), control2: Point(2, 2)),
                .curve(to: Point(6, 6), control1: Point(4, 4), control2: Point(5, 5)),
            ]
        )
    }

    @Test
    func parsesCompactNumbers() throws {
        let segments = try SVGPathParser.parse("M10-20L1e2,.5-.5.25z")
        #expect(
            segments == [
                .move(to: Point(10, -20)),
                .line(to: Point(100, 0.5)),
                .line(to: Point(-0.5, 0.25)),
                .close,
            ]
        )
    }

    @Test(arguments: [
        "T 1 2",  // smooth quadratic: not supported
        "m 1 2",  // relative commands
        "M 0 0 H 10",  // horizontal line
        "M 0 0 A 1 1 0 0 1 2 2",  // arc
        "10 10",  // no command
        "M 1",  // missing y
        "M 0 0 Z 5 5",  // numbers after Z
    ])
    func rejectsUnsupportedOrMalformedData(_ data: String) {
        #expect(throws: SVGPathParser.Error.self) {
            try SVGPathParser.parse(data)
        }
    }

    @Test(arguments: PathFixture.all)
    func roundTrips(_ fixture: PathFixture) throws {
        let path = fixture.path
        #expect(try BezierPath(svgPathData: path.svgPathData) == path)
    }
}
