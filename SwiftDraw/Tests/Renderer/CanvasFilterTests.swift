//
//  CanvasFilterTests.swift
//  SwiftDraw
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
@testable import SwiftDraw
import SwiftDrawDOM
import Testing

/// The filters of a render tree that a SwiftUI GraphicsContext draws, and what maps to them.
struct CanvasFilterTests {

    static let blur = #"<filter id="f"><feGaussianBlur stdDeviation="2"/></filter>"#
    static let blurred = #"<rect width="20" height="20" fill="red" filter="url(#f)"/>"#

    @Test
    func filterIsMarkedForCanvas() throws {
        let tree = try Self.makeTree(Self.svg(Self.blur, Self.blurred))

        #expect(Self.describe(tree) == "group*(filter*)[draw(setFill,fill)]")
        #expect(tree.canvasFilterCount == 1)
        #expect(tree.hasCanvasFilters)
    }

    @Test
    func groupsAroundFilterAreMarked() throws {
        let tree = try Self.makeTree(
            Self.svg(
                Self.blur + #"<clipPath id="c"><rect width="30" height="30"/></clipPath>"#,
                #"""
                <rect width="5" height="5" fill="red"/>
                <g transform="translate(10 10)" clip-path="url(#c)">
                    <rect width="20" height="20" fill="blue" filter="url(#f)"/>
                    <rect width="5" height="5"/>
                </g>
                <g transform="translate(40 0)"><rect width="5" height="5" fill="red"/></g>
                """#
            )
        )

        #expect(
            Self.describe(tree) == """
                draw(setFill,fill) \
                group*(translate,clip)[group*(filter*)[draw(setFill,fill)] draw(setFill,fill)] \
                group(translate)[draw(setFill,fill)]
                """
        )
    }

    @Test
    func opacityGroupAroundFilterIsMarked() throws {
        let tree = try Self.makeTree(
            Self.svg(Self.blur, #"<g opacity="0.5">\#(Self.blurred)<rect width="5" height="5"/></g>"#)
        )

        #expect(Self.describe(tree) == "group*(opacity)[group*(filter*)[draw(setFill,fill)] draw(setFill,fill)]")
    }

    @Test
    func nestedFiltersAreMarked() throws {
        let tree = try Self.makeTree(
            Self.svg(Self.blur, #"<g filter="url(#f)">\#(Self.blurred)<rect width="5" height="5"/></g>"#)
        )

        #expect(Self.describe(tree) == "group*(filter*)[group*(filter*)[draw(setFill,fill)] draw(setFill,fill)]")
        #expect(tree.canvasFilterCount == 2)
    }

    @Test
    func unfilteredTreeHasNoCanvasFilters() throws {
        let tree = try Self.makeTree(Self.svg("", #"<rect width="20" height="20" fill="red"/>"#))

        #expect(!tree.hasCanvasFilters)
        #expect(Self.describe(tree) == "draw(setFill,fill)")
    }

    // what a GraphicsContext draws a little differently, having no step that clips or clamps between filters
    @Test(
        arguments: [
            // two primitives that move pixels
            #"<feGaussianBlur stdDeviation="2"/><feOffset dx="3"/>"#,
            #"<feOffset dx="3"/><feGaussianBlur stdDeviation="2"/>"#,
            // a shadow cast by what a blur moved
            #"<feGaussianBlur stdDeviation="2"/><feDropShadow dx="3" dy="4" stdDeviation="2"/>"#,
            // colours taken out of 0...1
            #"<feColorMatrix type="saturate" values="3"/>"#,
            #"<feColorMatrix type="hueRotate" values="120"/>"#,
            #"<feComponentTransfer><feFuncR type="linear" slope="3"/></feComponentTransfer>"#,
            // a blur that differs between directions
            #"<feGaussianBlur stdDeviation="2 0"/>"#,
            #"<feGaussianBlur stdDeviation="6 2"/>"#,
        ] as [String]
    )
    func filterThatDiffersMapsOnlyWhenPreferred(primitives: String) throws {
        #expect(try Self.makeFilters(primitives) == nil)
        #expect(try Self.makeFilters(primitives, mode: .preferred) != nil)
        #expect(try Self.makeFilters(primitives, mode: .software) == nil)
    }

    @Test(
        arguments: [
            // an alpha above 1, which a GraphicsContext multiplies colours by
            #"<feColorMatrix type="matrix" values="1 0 0 0 0  0 1 0 0 0  0 0 1 0 0  0 0 0 18 -7"/>"#,
            // a blur that differs between directions and another that moves pixels
            #"<feGaussianBlur stdDeviation="6 2"/><feOffset dx="3"/>"#,
            #"<feMorphology radius="1"/>"#,
        ] as [String]
    )
    func filterThatIsWrongDoesNotMapWhenPreferred(primitives: String) throws {
        #expect(try Self.makeFilters(primitives, mode: .preferred) == nil)
    }

    @Test
    func blurThatDiffersBetweenDirectionsStretchesItsLayer() throws {
        let wide = try #require(try Self.makeFilters(#"<feGaussianBlur stdDeviation="6 2"/>"#, mode: .preferred))
        #expect(wide == [.stretchedBlur(stdDeviationX: 6, stdDeviationY: 2, isLinear: true)])
        let stretch = try #require(wide[0].stretch)
        #expect(stretch.x.isApproximately(3, tolerance: 0.001))
        #expect(stretch.y == 1)
        #expect(stretch.stdDeviation == 2)

        // a direction that is not blurred is blurred by a thirty-second of the other
        let tall = try #require(try Self.makeFilters(#"<feGaussianBlur stdDeviation="0 8"/>"#, mode: .preferred))
        let tallStretch = try #require(tall[0].stretch)
        #expect(tallStretch.x == 1)
        #expect(tallStretch.y.isApproximately(32, tolerance: 0.001))
        #expect(tallStretch.stdDeviation.isApproximately(0.25, tolerance: 0.001))
    }

    @Test
    func softwareFiltersMarksNone() throws {
        let tree = try Self.makeTree(Self.svg(Self.blur, Self.blurred), options: .softwareFilters)

        #expect(Self.describe(tree) == "group(filter)[draw(setFill,fill)]")
        #expect(!tree.hasCanvasFilters)
    }

    // a GraphicsContext is not given a mask, nor draws within a filter of SwiftDraw's
    @Test(
        arguments: [
            // a mask
            #"<g mask="url(#m)"><rect width="20" height="20" fill="red" filter="url(#f)"/></g>"#,
            // a filter without an equivalent
            #"<g filter="url(#morph)"><rect width="20" height="20" fill="red" filter="url(#f)"/></g>"#,
            // a mask on the filtered element itself
            #"<rect width="20" height="20" fill="red" filter="url(#f)" mask="url(#m)"/>"#,
        ] as [String]
    )
    func filterWithinMaskOrSoftwareFilterIsNotMarked(body: String) throws {
        let defs =
            Self.blur + #"""
                <mask id="m"><rect width="30" height="30" fill="white"/></mask>
                <filter id="morph"><feMorphology radius="1"/></filter>
                """#
        #expect(try !Self.makeTree(Self.svg(defs, body)).hasCanvasFilters)
    }

    @Test
    func filterWithoutEquivalentIsNotMarked() throws {
        let tree = try Self.makeTree(
            Self.svg(
                Self.blur + #"<filter id="morph"><feMorphology radius="1"/></filter>"#,
                Self.blurred + #"<rect width="5" height="5" filter="url(#morph)"/>"#
            )
        )

        #expect(Self.describe(tree) == "group*(filter*)[draw(setFill,fill)] group(filter)[draw(setFill,fill)]")
        #expect(tree.canvasFilterCount == 1)
    }

    // MARK: - canvasFilters

    @Test
    func blurMaps() throws {
        let linear = try Self.makeFilters(#"<feGaussianBlur stdDeviation="2"/>"#)
        #expect(linear == [.blur(stdDeviation: 2, isLinear: true)])
        #expect(
            try Self.makeFilters(
                #"<feGaussianBlur stdDeviation="3"/>"#,
                attributes: #"color-interpolation-filters="sRGB""#
            )
                == [.blur(stdDeviation: 3, isLinear: false)]
        )
    }

    @Test
    func colorMatrixIsAppliedToBitmap() throws {
        let filters = try #require(
            try Self.makeFilters(
                #"<feColorMatrix type="matrix" values="0 1 0 0 0  1 0 0 0 0  0 0 1 0 0  0 0 0 1 0"/>"#,
                attributes: #"color-interpolation-filters="sRGB""#
            )
        )

        let matrix: [LayerTree.Float] = [0, 1, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 1, 0]
        #expect(filters == [.rasterize, .colorMatrix(matrix, isLinear: false)])
    }

    @Test
    func colorMatrixAfterBlurNeedsNoBitmap() throws {
        let filters = try #require(
            try Self.makeFilters(#"<feGaussianBlur stdDeviation="2"/><feColorMatrix type="saturate" values="0"/>"#)
        )

        #expect(filters.count == 2)
        #expect(filters.first == .blur(stdDeviation: 2, isLinear: true))
        #expect(!filters.contains(.rasterize))
    }

    @Test
    func linearComponentTransferMapsToColorMatrix() throws {
        let filters = try #require(
            try Self.makeFilters(
                #"""
                <feComponentTransfer>
                    <feFuncR type="linear" slope="0.5" intercept="0.25"/>
                    <feFuncB type="table" tableValues="1 0"/>
                </feComponentTransfer>
                """#,
                mode: .preferred
            )
        )

        let matrix: [LayerTree.Float] = [0.5, 0, 0, 0, 0.25, 0, 1, 0, 0, 0, 0, 0, -1, 0, 1, 0, 0, 0, 1, 0]
        #expect(filters == [.rasterize, .colorMatrix(matrix, isLinear: true)])
    }

    @Test
    func offsetMaps() throws {
        #expect(try Self.makeFilters(#"<feOffset dx="3" dy="-4"/>"#) == [.offset(dx: 3, dy: -4)])
    }

    @Test
    func dropShadowMaps() throws {
        let filters = try #require(
            try Self.makeFilters(#"<feDropShadow dx="3" dy="4" stdDeviation="2" flood-color="blue"/>"#)
        )

        let blue = LayerTree.Color.rgba(r: 0, g: 0, b: 1, a: 1, space: .srgb)
        #expect(filters == [.dropShadow(color: blue, stdDeviation: 2, dx: 3, dy: 4)])
    }

    // FilterBitmap clamps the result of every primitive; a GraphicsContext only clamps a bitmap
    @Test
    func colorMatrixAfterColorMatrixIsAppliedToBitmap() throws {
        let filters = try #require(
            try Self.makeFilters(
                #"<feColorMatrix type="saturate" values="3"/><feColorMatrix type="saturate" values="0.5"/>"#,
                mode: .preferred
            )
        )

        #expect(filters.count == 4)
        #expect(filters[0] == .rasterize)
        #expect(filters[2] == .rasterize)
    }

    @Test(
        arguments: [
            // opacity()
            "0 0 0 0.5 0",
            // luminance to alpha
            "0.2125 0.7154 0.0721 0 0",
        ] as [String]
    )
    func alphaWithinRangeMaps(row: String) throws {
        let matrix = #"<feColorMatrix type="matrix" values="1 0 0 0 0  0 1 0 0 0  0 0 1 0 0  \#(row)"/>"#
        #expect(try Self.makeFilters(matrix) != nil)
    }

    // The shadow is merged below its input in the colour space of the filter, which a GraphicsContext
    // does in sRGB: the same only where the input is opaque.
    @Test(
        arguments: [
            (#"fill="red""#, "", true),
            (#"fill="red" fill-opacity="0.5""#, "", false),
            (#"fill="red" opacity="0.5""#, "", true),
            (#"fill="red" stroke="rgba(0, 0, 0, 0.5)""#, "", false),
            (#"fill="url(#fade)""#, "", false),
            (#"fill="url(#solid)""#, "", true),
            (#"fill="red" fill-opacity="0.5""#, #"color-interpolation-filters="sRGB""#, true),
        ] as [(String, String, Bool)]
    )
    func dropShadowInLinearRGBMapsForOpaqueSource(paint: String, attributes: String, maps: Bool) throws {
        let defs = #"""
            <linearGradient id="fade"><stop stop-color="red"/><stop offset="1" stop-opacity="0.5"/></linearGradient>
            <linearGradient id="solid"><stop stop-color="red"/><stop offset="1" stop-color="blue"/></linearGradient>
            <filter id="f" \#(attributes)><feDropShadow dx="3" dy="4" stdDeviation="2"/></filter>
            """#
        let commands = try Self.makeTree(
            Self.svg(defs, #"<rect width="20" height="20" \#(paint) filter="url(#f)"/>"#)
        )
        let filter = try #require(commands.nodes.lazy.compactMap(\.filterLayer).first)

        #expect((filter.canvasFilters != nil) == maps)
    }

    // a drop shadow and an inner shadow as design tools write them
    static let shadowPrimitives = #"""
        <feFlood flood-opacity="0" result="BackgroundImageFix"/>
        <feColorMatrix in="SourceAlpha" values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 127 0" result="hardAlpha"/>
        <feOffset dx="3" dy="5"/>
        <feGaussianBlur stdDeviation="2.5"/>
        <feComposite in2="hardAlpha" operator="out"/>
        <feColorMatrix values="0 0 0 0 0 0 0 0 0 0.5 0 0 0 0 0 0 0 0 0.6 0"/>
        <feBlend mode="normal" in2="BackgroundImageFix" result="effect1_dropShadow"/>
        <feBlend mode="normal" in="SourceGraphic" in2="effect1_dropShadow" result="shape"/>
        <feColorMatrix in="SourceAlpha" values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 127 0" result="hardAlpha"/>
        <feOffset dx="6" dy="4"/>
        <feGaussianBlur stdDeviation="3"/>
        <feComposite in2="hardAlpha" operator="arithmetic" k2="-1" k3="1"/>
        <feColorMatrix values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0 0 0 0.75 0"/>
        <feBlend mode="normal" in2="shape"/>
        """#

    @Test
    func shadowsOfOpaqueSourceMap() throws {
        let filters = try Self.makeFilters(Self.shadowPrimitives, attributes: #"color-interpolation-filters="sRGB""#)

        // the inner shadow first: the drop shadow is cast by the alpha it keeps
        #expect(
            filters == [
                .innerShadow(color: .rgba(r: 0, g: 0, b: 1, a: 0.75, space: .srgb), stdDeviation: 3, dx: 6, dy: 4),
                .dropShadow(color: .rgba(r: 0, g: 0.5, b: 0, a: 0.6, space: .srgb), stdDeviation: 2.5, dx: 3, dy: 5),
            ]
        )
    }

    @Test(
        arguments: [
            // merged in linearRGB
            ("", "", #"fill="red""#),
            // an alpha that is not all or nothing
            (#"color-interpolation-filters="sRGB""#, "", #"fill="red" fill-opacity="0.5""#),
            // a second shadow below the source, which the first would cast a shadow of too
            (
                #"color-interpolation-filters="sRGB""#,
                #"<feDropShadow dx="1" dy="1" stdDeviation="1"/>"#,
                #"fill="red""#
            ),
            // a shadow clipped to part of the region
            (#"color-interpolation-filters="sRGB" primitiveUnits="objectBoundingBox""#, "", #"fill="red""#),
        ] as [(String, String, String)]
    )
    func shadowsThatDifferAreNotMapped(attributes: String, extra: String, paint: String) throws {
        var primitives = Self.shadowPrimitives + extra
        if attributes.contains("primitiveUnits") {
            primitives = primitives.replacingOccurrences(
                of: #"<feOffset dx="6" dy="4"/>"#,
                with: #"<feOffset dx="0.1" dy="0.1" x="0" y="0" width="0.5" height="0.5"/>"#
            )
        }
        let defs = #"<filter id="f" \#(attributes)>\#(primitives)</filter>"#
        let commands = try Self.makeTree(
            Self.svg(defs, #"<rect width="20" height="20" \#(paint) filter="url(#f)"/>"#)
        )
        let filter = try #require(commands.nodes.lazy.compactMap(\.filterLayer).first)

        #expect(filter.canvasFilters == nil)
    }

    // as Inkscape writes a drop shadow: a colour within the source, blurred and then offset
    @Test
    func shadowColouredWithinSourceMaps() throws {
        let primitives = #"""
            <feFlood flood-opacity="0.5" flood-color="rgb(0,0,255)" result="flood"/>
            <feComposite in="flood" in2="SourceGraphic" operator="in" result="composite1"/>
            <feGaussianBlur in="composite1" stdDeviation="3" result="blur"/>
            <feOffset dx="6" dy="4" result="offset"/>
            <feComposite in="SourceGraphic" in2="offset" operator="over"/>
            """#
        let shadow = CanvasFilter.dropShadow(
            color: .rgba(r: 0, g: 0, b: 1, a: 0.5, space: .srgb),
            stdDeviation: 3,
            dx: 6,
            dy: 4
        )

        #expect(try Self.makeFilters(primitives, attributes: #"color-interpolation-filters="sRGB""#) == [shadow])
        // below an opaque source, so the same merged in linearRGB
        #expect(try Self.makeFilters(primitives) == [shadow])
    }

    // as Illustrator writes a drop shadow: the alpha of the source blurred and then offset, in linearRGB
    @Test
    func shadowOffsetAfterItsBlurMaps() throws {
        let primitives = #"""
            <feGaussianBlur in="SourceAlpha" stdDeviation="2" result="blur"/>
            <feOffset dx="4" dy="5" in="blur" result="offsetBlurredAlpha"/>
            <feMerge><feMergeNode in="offsetBlurredAlpha"/><feMergeNode in="SourceGraphic"/></feMerge>
            """#

        #expect(
            try Self.makeFilters(primitives) == [
                .dropShadow(color: .rgba(r: 0, g: 0, b: 0, a: 1, space: .srgb), stdDeviation: 2, dx: 4, dy: 5)
            ]
        )
    }

    // a shadow within the source is blended with it, in the colour space of the filter
    @Test
    func innerShadowMergedInLinearRGBMapsOnlyWhenPreferred() throws {
        let primitives = #"""
            <feColorMatrix in="SourceAlpha" values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 127 0" result="hardAlpha"/>
            <feOffset dx="3" dy="3"/>
            <feGaussianBlur stdDeviation="2"/>
            <feComposite in2="hardAlpha" operator="arithmetic" k2="-1" k3="1"/>
            <feColorMatrix values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0.6 0"/>
            <feBlend mode="normal" in2="SourceGraphic"/>
            """#
        let shadow = CanvasFilter.innerShadow(
            color: .rgba(r: 0, g: 0, b: 0, a: 0.6, space: .srgb),
            stdDeviation: 2,
            dx: 3,
            dy: 3
        )

        #expect(try Self.makeFilters(primitives) == nil)
        #expect(try Self.makeFilters(primitives, mode: .preferred) == [shadow])
        #expect(try Self.makeFilters(primitives, attributes: #"color-interpolation-filters="sRGB""#) == [shadow])
    }

    // a colour matrix gives its colour in the space of the filter, and black is the same in both
    @Test(
        arguments: [
            ("0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0.5 0", true),
            ("0 0 0 0 1 0 0 0 0 0 0 0 0 0 0 0 0 0 0.5 0", false),
        ] as [(String, Bool)]
    )
    func shadowColouredInLinearRGBMapsWhenBlack(values: String, maps: Bool) throws {
        let primitives = #"""
            <feOffset in="SourceAlpha" dx="3" dy="3"/>
            <feGaussianBlur stdDeviation="2"/>
            <feColorMatrix values="\#(values)"/>
            <feBlend mode="normal" in="SourceGraphic"/>
            """#

        #expect((try Self.makeFilters(primitives) != nil) == maps)
        #expect((try Self.makeFilters(primitives, mode: .preferred) != nil) == maps)
        #expect(try Self.makeFilters(primitives, attributes: #"color-interpolation-filters="sRGB""#) != nil)
    }

    @Test(
        arguments: [
            // the source within the flood: the source as it is
            #"<feComposite in="SourceGraphic" in2="flood" operator="in"/><feOffset dx="3" dy="3"/>"#,
            // a shadow above the source
            #"""
            <feComposite in="flood" in2="SourceGraphic" operator="in"/><feOffset dx="3" dy="3" result="shadow"/>
            <feComposite in="shadow" in2="SourceGraphic" operator="over"/>
            """#,
            // blurred twice
            #"""
            <feComposite in="flood" in2="SourceGraphic" operator="in"/><feGaussianBlur stdDeviation="2"/>
            <feGaussianBlur stdDeviation="2" result="shadow"/>
            <feComposite in="SourceGraphic" in2="shadow" operator="over"/>
            """#,
        ] as [String]
    )
    func shadowColouredOtherwiseIsNotMapped(primitives: String) throws {
        let flood = #"<feFlood flood-color="blue" flood-opacity="0.5" result="flood"/>"#
        let attributes = #"color-interpolation-filters="sRGB""#

        #expect(try Self.makeFilters(flood + primitives, attributes: attributes) == nil)
        #expect(try Self.makeFilters(flood + primitives, attributes: attributes, mode: .preferred) == nil)
    }

    @Test
    func groupWithTranslucentChildIsNotOpaque() throws {
        let body = #"""
            <g filter="url(#f)">
                <rect width="20" height="20" fill="red"/>
                <g><g opacity="0.5"><rect width="5" height="5" fill="blue"/></g></g>
            </g>
            """#
        let filter = #"<filter id="f"><feDropShadow dx="3" dy="4" stdDeviation="2"/></filter>"#
        let commands = try Self.makeTree(Self.svg(filter, body))
        let layer = try #require(commands.nodes.lazy.compactMap(\.filterLayer).first)

        #expect(!layer.sourceIsOpaque)
    }

    // A GraphicsContext blurs along the axes of the canvas. Each case: the groups around the filter,
    // whether a blur that differs between directions is marked (when preferred), and whether one that is
    // the same in every direction is.
    @Test(
        arguments: [
            (#"<g>"#, true, true),
            (#"<g transform="translate(5 5) scale(2 -3)">"#, true, true),
            // turned groups that ended before it
            (#"<g><g transform="rotate(30)"><g transform="skewX(10)"/></g>"#, true, true),
            // however small the scale
            (#"<g transform="scale(0.000001 0.000002)">"#, true, true),
            (#"<g transform="rotate(90)">"#, false, true),
            (#"<g transform="scale(2)"><g transform="rotate(30)">"#, false, true),
            (#"<g transform="scale(0.000001) rotate(45)">"#, false, true),
            (#"<g transform="skewX(10)">"#, false, false),
            (#"<g transform="rotate(45) scale(3 1)">"#, false, false),
            (#"<g transform="scale(3 1)"><g transform="rotate(45)">"#, false, false),
            (#"<g transform="scale(0.000003 0.000001) rotate(45)">"#, false, false),
        ] as [(String, Bool, Bool)]
    )
    func blurIsMarkedWhereCanvasBlursAsItDoes(open: String, isStretchedMarked: Bool, isMarked: Bool) throws {
        let wide = #"<filter id="f"><feGaussianBlur stdDeviation="6 2"/></filter>"#
        func count(_ text: String) -> Int { open.components(separatedBy: text).count - 1 }
        let depth = count("<g") - count("/>") - count("</g>")
        let body = open + Self.blurred + String(repeating: "</g>", count: depth)

        let stretched = try Self.makeTree(Self.svg(wide, body), options: .preferSwiftUIFilters)
        let exact = try Self.makeTree(Self.svg(Self.blur, body))
        let preferred = try Self.makeTree(Self.svg(Self.blur, body), options: .preferSwiftUIFilters)

        #expect(stretched.hasCanvasFilters == isStretchedMarked)
        #expect(stretched.hasStretchedCanvasFilters == isStretchedMarked)
        #expect(exact.hasCanvasFilters == isMarked)
        // close enough when its filters are preferred
        #expect(preferred.hasCanvasFilters)
        #expect(!preferred.hasStretchedCanvasFilters)
    }

    @Test
    func transformOfFilteredElementTurnsItsBlur() throws {
        let wide = #"<filter id="f"><feGaussianBlur stdDeviation="6 2"/></filter>"#
        let turned = Self.blurred.replacingOccurrences(of: "<rect ", with: #"<rect transform="rotate(45)" "#)

        #expect(try !Self.makeTree(Self.svg(wide, turned), options: .preferSwiftUIFilters).hasCanvasFilters)
        #expect(try Self.makeTree(Self.svg(Self.blur, turned)).hasCanvasFilters)
    }

    // filters that do not blur are the same however they are turned
    @Test
    func offsetIsMarkedBelowSkew() throws {
        let offset = #"<filter id="f"><feOffset dx="3" dy="4"/></filter>"#
        let body = #"<g transform="skewX(10)">"# + Self.blurred + "</g>"

        #expect(try Self.makeTree(Self.svg(offset, body)).hasCanvasFilters)
    }

    // the second shadow is cast by the first too, which is not clipped to the region before it is
    @Test
    func dropShadowAfterDropShadowMapsOnlyWhenPreferred() throws {
        let shadows = #"""
            <feDropShadow dx="3" dy="4" stdDeviation="2"/><feDropShadow dx="-3" dy="-4" stdDeviation="1"/>
            """#
        let sRGB = #"color-interpolation-filters="sRGB""#

        #expect(try Self.makeFilters(shadows, attributes: sRGB) == nil)
        #expect(try Self.makeFilters(shadows, attributes: sRGB, mode: .preferred)?.count == 2)
    }

    // in linearRGB a GraphicsContext adds a constant multiplied by the alpha once too often
    @Test
    func linearColorMatrixWithConstantMapsOnlyWhenPreferred() throws {
        let matrix = #"<feColorMatrix values="0.5 0 0 0 0.5  0 0.5 0 0 0  0 0 1 0 0  0 0 0 1 0"/>"#
        let sRGB = #"color-interpolation-filters="sRGB""#

        #expect(try Self.makeFilters(matrix) == nil)
        #expect(try Self.makeFilters(matrix, mode: .preferred) != nil)
        #expect(try Self.makeFilters(matrix, attributes: sRGB) != nil)
    }

    // a GraphicsContext draws the groups around a filter by recursion
    @Test
    func filterNestedTooDeepIsNotMarked() throws {
        func nested(_ depth: Int) -> String {
            let open = String(repeating: #"<g opacity="0.5">"#, count: depth)
            return open + Self.blurred + #"<rect width="5" height="5"/>"# + String(repeating: "</g>", count: depth)
        }

        #expect(try Self.makeTree(Self.svg(Self.blur, nested(20))).hasCanvasFilters)
        #expect(try !Self.makeTree(Self.svg(Self.blur, nested(200))).hasCanvasFilters)
    }

    @Test(
        arguments: [
            // a blur that differs between directions
            #"<feGaussianBlur stdDeviation="2 0"/>"#,
            // primitives without an equivalent
            #"<feMorphology radius="1"/>"#,
            #"<feFlood flood-color="red"/>"#,
            #"<feComponentTransfer><feFuncR type="gamma" exponent="2"/></feComponentTransfer>"#,
            // a matrix that gives transparent pixels an alpha fills the filter region
            #"<feColorMatrix type="matrix" values="1 0 0 0 0  0 1 0 0 0  0 0 1 0 0  0 0 0 1 0.5"/>"#,
            // an alpha above 1, which a GraphicsContext multiplies colours by, or below 0
            #"<feColorMatrix type="matrix" values="1 0 0 0 0  0 1 0 0 0  0 0 1 0 0  0 0 0 18 -7"/>"#,
            #"<feColorMatrix type="matrix" values="1 0 0 0 0  0 1 0 0 0  0 0 1 0 0  0 0 0 3 0"/>"#,
            #"<feColorMatrix type="matrix" values="1 0 0 0 0  0 1 0 0 0  0 0 1 0 0  -1 0 0 1 0"/>"#,
            #"<feComponentTransfer><feFuncA type="linear" slope="2"/></feComponentTransfer>"#,
            // two primitives that move pixels: the first is clipped to the filter region before the second
            #"<feGaussianBlur stdDeviation="2"/><feOffset dx="3"/>"#,
            #"<feOffset dx="3"/><feGaussianBlur stdDeviation="2"/>"#,
            #"<feGaussianBlur stdDeviation="2"/><feGaussianBlur stdDeviation="2"/>"#,
            // not a chain: the blur is drawn below the source it was made from
            #"<feGaussianBlur stdDeviation="2" result="b"/><feMerge><feMergeNode in="b"/><feMergeNode in="SourceGraphic"/></feMerge>"#,
            // a subregion smaller than the filter region
            #"<feGaussianBlur stdDeviation="2" x="0" y="0" width="5" height="5"/>"#,
        ] as [String]
    )
    func filterWithoutEquivalentDoesNotMap(primitives: String) throws {
        #expect(try Self.makeFilters(primitives) == nil)
    }

    static func svg(_ defs: String, _ body: String) -> String {
        #"<svg width="100" height="100" xmlns="http://www.w3.org/2000/svg"><defs>\#(defs)</defs>\#(body)</svg>"#
    }

    static func makeTree(_ xml: String, options: SVG.Options = .default) throws -> RenderTree<CGTextTypes> {
        let svg = try DOM.SVG.parse(data: Data(xml.utf8))
        let layer = LayerTree.Builder(svg: svg).makeLayer()
        let formatter = CoordinateFormatter(delimeter: .commaSpace, precision: .capped(max: 2))
        let generator = LayerTree.CommandGenerator(
            provider: CGTextProvider(formatter: formatter),
            size: LayerTree.Size(svg.width, svg.height),
            options: options
        )
        return generator.renderTree(for: layer, colorConverter: .default)
    }

    // the filter layer of a rect drawn with the primitives
    static func makeFilters(
        _ primitives: String,
        attributes: String = "",
        mode: CanvasFilterMode = .exact
    ) throws -> [CanvasFilter]? {
        let tree = try makeTree(svg(#"<filter id="f" \#(attributes)>\#(primitives)</filter>"#, blurred))
        for case .group(let group, _) in tree.nodes {
            if let filter = group.filter {
                return filter.canvasFilters(mode)
            }
        }
        Issue.record("no filter layer")
        return nil
    }

    /// The tree as text: `group*` is drawn by a GraphicsContext, as is its filter when `filter*`.
    static func describe(_ tree: RenderTree<CGTextTypes>) -> String {
        var text = ""
        tree.walk(tree.nodes.indices) {
            switch $0 {
            case .begin(let group, _):
                var parts = group.transform.map(name)
                if group.clip != nil { parts.append("clip") }
                if group.opacity != nil { parts.append("opacity") }
                if group.mask != nil { parts.append("mask") }
                if group.filter != nil { parts.append(group.canvasFilters == nil ? "filter" : "filter*") }
                text += "group\(group.hasCanvasFilters ? "*" : "")(\(parts.joined(separator: ",")))["
            case .draw(let commands, _):
                text += "draw(\(commands.map(name).joined(separator: ","))) "
            case .end:
                if text.hasSuffix(" ") { text.removeLast() }
                text += "] "
            }
            return true
        }
        return text.trimmingCharacters(in: .whitespaces)
    }

    static func name(_ command: RendererCommand<CGTextTypes>) -> String {
        String(String(describing: command).prefix { $0 != "(" })
    }
}

private extension RenderTree.Node {
    var filterLayer: LayerTree.FilterLayer? {
        if case .group(let group, _) = self { return group.filter }
        return nil
    }
}
