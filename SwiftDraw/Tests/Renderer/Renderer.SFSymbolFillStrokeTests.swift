//
//  Renderer.SFSymbolFillStrokeTests.swift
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

#if canImport(CoreGraphics)
import CoreGraphics
import SwiftDrawDOM
import Testing
@testable import SwiftDraw

struct RendererSFSymbolFillStrokeTests {

    // issue 228
    @Test(
        arguments: [
            (#"<circle cx="12" cy="12" r="5" fill="black" stroke="black" stroke-width="6"/>"#, 16, 16),
            (#"<circle cx="12" cy="12" r="5" stroke="black" stroke-width="6"/>"#, 16, 16),
            (#"<ellipse cx="12" cy="12" rx="5" ry="3" stroke="black" stroke-width="2"/>"#, 12, 8),
            (#"<rect x="6" y="6" width="12" height="10" stroke="black" stroke-width="2"/>"#, 14, 12),
            (#"<path d="M6 6H18V16H6Z" stroke="black" stroke-width="2" paint-order="stroke"/>"#, 14, 12),
            (#"<path d="M4 12H20" stroke="black" stroke-width="2"/>"#, 16, 2),
        ] as [(String, LayerTree.Float, LayerTree.Float)]
    )
    func strokeIsMergedWithFill(shape: String, width: LayerTree.Float, height: LayerTree.Float) throws {
        let paths = try getPaths(shape)
        let path = try #require(paths.first).path
        #expect(paths.count == 1)
        #expect(path.subpaths.count == 1)
        #expect(path.bounds.width.isApproximately(width, tolerance: 0.01))
        #expect(path.bounds.height.isApproximately(height, tolerance: 0.01))
    }

    // CoreGraphics leaves a hole in the stroke of a circle smaller than its stroke
    @Test(arguments: [1, 2, 3, 4, 8] as [LayerTree.Float])
    func dotSmallerThanItsStrokeIsSolid(strokeWidth: LayerTree.Float) throws {
        let paths = try getPaths(
            #"<circle cx="12" cy="12" r=".5" fill="black" stroke="black" stroke-width="\#(strokeWidth)"/>"#
        )
        let path = try #require(paths.first).path
        #expect(paths.count == 1)
        #expect(path.subpaths.count == 1)
        #expect(path.bounds.width.isApproximately(1 + strokeWidth, tolerance: 0.01))
    }

    @Test(arguments: [1, 1.02, 2, 4, 8] as [LayerTree.Float])
    func strokedDotSmallerThanItsStrokeIsSolid(strokeWidth: LayerTree.Float) throws {
        let paths = try getPaths(
            #"<circle cx="12" cy="12" r=".5" fill="none" stroke="black" stroke-width="\#(strokeWidth)"/>"#
        )
        let path = try #require(paths.first).path
        #expect(paths.count == 1)
        #expect(path.subpaths.count == 1)
        #expect(path.bounds.width.isApproximately(1 + strokeWidth, tolerance: 0.01))
    }

    @Test(
        arguments: [
            #"<circle cx="12" cy="12" r="5" fill="none" stroke="black" stroke-width="6"/>"#,
            #"<rect x="6" y="6" width="12" height="10" fill="none" stroke="black" stroke-width="2"/>"#,
            #"<path d="M4 4H20V20H4Z" fill="none" stroke="black" stroke-width="2"/>"#,
        ]
    )
    func strokeKeepsItsHole(shape: String) throws {
        let paths = try getPaths(shape)
        let path = try #require(paths.first).path
        #expect(path.subpaths.count == 2)
        #expect(!CGProvider().createPath(from: .path(path)).contains(CGPoint(x: 12, y: 12)))
    }

    // a stroke that is covered by the strokes around it is still part of the shape: the counters of the B stay open
    @Test(arguments: [1, 2, 3.8] as [LayerTree.Float])
    func overlappingStrokesKeepTheirCounters(strokeWidth: LayerTree.Float) throws {
        let d =
            "M6.75 3.744h-.753v8.25h7.125a4.125 4.125 0 0 0 0-8.25zm0 0v.38m0 16.122h6.747a4.5 4.5 0 0 0 0-9.001h-7.5v9z"
            + "m0 0v-.37m0-15.751h6a3.75 3.75 0 1 1 0 7.5h-6m0-7.5v7.5m0 0v8.25m0-8.25h6.375a4.125 4.125 0 0 1 0 8.25H6.75"
            + "m.747-15.38h4.875a3.375 3.375 0 0 1 0 6.75H7.497zm0 7.5h5.25a3.75 3.75 0 0 1 0 7.5h-5.25z"
        let paths = try getPaths(
            #"<path d="\#(d)" fill="none" stroke="black" stroke-width="\#(strokeWidth)" stroke-linejoin="round"/>"#
        )
        let cgPath = CGProvider().createPath(from: .path(try #require(paths.first).path))
        #expect(!cgPath.contains(CGPoint(x: 10, y: 7.9)), "upper counter")
        #expect(!cgPath.contains(CGPoint(x: 10, y: 15.9)), "lower counter")
        #expect(cgPath.contains(CGPoint(x: 6.75, y: 12)), "stem")
    }

    // the dot is a ring in the lightest weight, so the hole is kept but has no size in the others
    @Test func hiddenHoleIsCollapsedWhenOtherVariantsShowIt() throws {
        let template = try renderScaled(
            #"<circle cx="12" cy="12" r=".5" fill="none" stroke="black" stroke-width="1.2"/>"#
        )
        func holeWidth(_ variant: SFSymbolTemplate.Variant) throws -> LayerTree.Float {
            let path = try #require(variant.contents.paths.first)
            let subpaths = try LayerTree.Builder.createPath(from: path).subpaths
            #expect(subpaths.count == 2)
            return try #require(subpaths.map(\.bounds.width).min())
        }
        #expect(try holeWidth(template.ultralight) > 0.5)
        #expect(try holeWidth(template.regular) == 0)
        #expect(try holeWidth(template.black) == 0)
    }

    @Test(
        arguments: [
            #"stroke="none" stroke-width="6""#,
            #"stroke="black" stroke-width="0""#,
            #"stroke="black" stroke-width="6" stroke-opacity="0""#,
        ]
    )
    func invisibleStrokeIsIgnored(attributes: String) throws {
        let paths = try getPaths(#"<circle cx="12" cy="12" r="5" \#(attributes)/>"#)
        let path = try #require(paths.first).path
        #expect(paths.count == 1)
        #expect(path.bounds.width.isApproximately(10, tolerance: 0.01))
    }

    @Test(arguments: ["evenodd", "nonzero"])
    func holeIsNarrowedByStroke(rule: String) throws {
        let hole = rule == "evenodd" ? "M8 8H16V16H8Z" : "M8 8V16H16V8Z"
        let paths = try getPaths(
            #"<path d="M4 4H20V20H4Z \#(hole)" fill-rule="\#(rule)" stroke="black" stroke-width="2"/>"#
        )
        let path = try #require(paths.first).path
        #expect(paths.count == 1)
        #expect(path.subpaths.count == 2)
        #expect(path.bounds.width.isApproximately(18, tolerance: 0.01))
        let cgPath = CGProvider().createPath(from: .path(path))
        #expect(!cgPath.contains(CGPoint(x: 12, y: 12)))
        #expect(cgPath.contains(CGPoint(x: 8.5, y: 12)))
    }

    @Test func layerClassIsKept() throws {
        let paths = try getPaths(
            #"<circle class="multicolor-0:custom" cx="12" cy="12" r="5" stroke="black" stroke-width="6"/>"#
        )
        let path = try #require(paths.first)
        #expect(paths.count == 1)
        #expect(path.class == "multicolor-0:custom")
        #expect(path.path.bounds.width.isApproximately(16, tolerance: 0.01))
    }

    @Test func strokeScaledVariantsAreInterpolatable() throws {
        let template = try renderScaled(
            #"""
            <circle cx="6" cy="12" r=".5" stroke="black" stroke-width="2"/>
            <rect x="12" y="6" width="6" height="8" rx="1" stroke="black" stroke-width="2"/>
            """#
        )
        for variant in [template.ultralight, template.regular, template.black] {
            #expect(variant.contents.paths.count == 2)
        }
    }

    // the heavier stroke closes the hole, so the merged variants would have different structures
    @Test func strokeIsSeparateWhenMergedVariantsDiffer() throws {
        let template = try renderScaled(
            #"<path d="M4 4H20V20H4Z M9 9V15H15V9Z" stroke="black" stroke-width="3"/>"#
        )
        for variant in [template.ultralight, template.regular, template.black] {
            #expect(variant.contents.paths.count == 2)
        }
    }

    // only the shape whose structure differs is kept separate
    @Test func strokeModeIsChosenPerShape() throws {
        let template = try renderScaled(
            #"""
            <circle cx="12" cy="12" r="5" stroke="black" stroke-width="2"/>
            <path d="M4 4H20V20H4Z M9 9V15H15V9Z" stroke="black" stroke-width="3"/>
            """#
        )
        for variant in [template.ultralight, template.regular, template.black] {
            #expect(variant.contents.paths.count == 3)
        }
    }

    // only one variant has a stroke, so its paths have a different structure
    @Test func strokeIsOmittedWhenItCannotBeInterpolated() throws {
        let regular = try parse(#"<path d="M4 4H20V20H4Z M9 9V15H15V9Z"/>"#)
        let black = try parse(
            #"<path d="M4 4H20V20H4Z M9 9V15H15V9Z" stroke="black" stroke-width="8"/>"#
        )
        let paths = SFSymbolRenderer.getVariantPaths(regular: regular, ultralight: nil, black: black)
        #expect(paths.ultralight == nil)
        #expect(paths.regular?.count == 1)
        #expect(paths.black?.count == 1)
        #expect(paths.black?.first?.path.bounds.width.isApproximately(16, tolerance: 0.01) == true)
    }

    private func getPaths(_ content: String) throws -> [SFSymbolRenderer.SymbolPath] {
        try #require(SFSymbolRenderer.getPaths(for: parse(content)))
    }

    private func renderScaled(_ content: String) throws -> SFSymbolTemplate {
        let ultralight = try parse(content)
        StrokeWidthScaler.scale(ultralight, by: .init(multiplier: 0.5))
        let black = try parse(content)
        StrokeWidthScaler.scale(black, by: .init(multiplier: 2.5))
        let renderer = SFSymbolRenderer(
            size: .small,
            options: [],
            insets: .init(),
            insetsUltralight: .init(),
            insetsBlack: .init(),
            precision: 3,
            isLegacyInsets: false
        )
        return try SFSymbolTemplate.parse(
            renderer.render(default: parse(content), ultralight: ultralight, black: black)
        )
    }

    private func parse(_ content: String) throws -> DOM.SVG {
        try DOM.SVG.parse(
            xml:
                #"<svg xmlns="http://www.w3.org/2000/svg" width="24" height="24" viewBox="0 0 24 24">\#(content)</svg>"#
        )
    }
}
#endif
