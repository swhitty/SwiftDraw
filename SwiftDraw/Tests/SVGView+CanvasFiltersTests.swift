//
//  SVGView+CanvasFiltersTests.swift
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

#if canImport(SwiftUI) && (os(macOS) || os(iOS))
import CoreGraphics
import Foundation
import ImageIO
@testable import SwiftDraw
import SwiftDrawDOM
import SwiftUI
import Testing

// ImageRenderer needs a window server some test hosts do not have
@MainActor
enum ImageRendering {
    static var isAvailable: Bool {
        guard #available(macOS 13.0, iOS 16.0, *) else { return false }
        let renderer = SwiftUI.ImageRenderer(content: Color.red.frame(width: 4, height: 4))
        return renderer.cgImage != nil
    }
}

/// Filters drawn by SwiftUI, compared with the filters CoreGraphics is given.
@Suite(.enabled("ImageRenderer draws nothing here") { await ImageRendering.isAvailable })
@MainActor
struct SVGViewCanvasFiltersTests {

    // filters that all map when SwiftUI's are preferred: a blur in linearRGB, a colour matrix in sRGB
    // (whose colours leave 0...1, so SwiftDraw draws it otherwise) and a drop shadow, under a transform, a
    // clip and a group opacity
    static let mapped = #"""
        <svg width="160" height="100" viewBox="0 0 160 100" xmlns="http://www.w3.org/2000/svg">
            <defs>
                <filter id="blur" x="-0.3" y="-0.3" width="1.6" height="1.6"><feGaussianBlur stdDeviation="3"/></filter>
                <linearGradient id="g"><stop stop-color="#ff006e"/><stop offset="1" stop-color="#3a86ff"/></linearGradient>
                <clipPath id="clip"><rect x="0" y="0" width="150" height="90"/></clipPath>
            </defs>
            <rect width="160" height="100" fill="#f4f1ea"/>
            <g transform="translate(10 10)" clip-path="url(#clip)">
                <circle cx="25" cy="25" r="18" fill="seagreen" filter="url(#blur)"/>
                <rect x="60" y="5" width="40" height="40" fill="url(#g)" filter="hue-rotate(120deg)"/>
                <g opacity="0.6">
                    <rect x="105" y="5" width="30" height="30" fill="crimson" filter="drop-shadow(4px 5px 2px navy)"/>
                    <rect x="10" y="55" width="120" height="20" fill="steelblue"/>
                </g>
            </g>
        </svg>
        """#

    // a blur that maps beside a filter only CoreGraphics is given
    static let mixed = #"""
        <svg width="120" height="60" viewBox="0 0 120 60" xmlns="http://www.w3.org/2000/svg">
            <defs>
                <filter id="blur"><feGaussianBlur stdDeviation="2"/></filter>
                <filter id="dilate" x="-0.5" y="-0.5" width="2" height="2"><feMorphology operator="dilate" radius="6"/></filter>
            </defs>
            <rect width="120" height="60" fill="white"/>
            <rect x="10" y="15" width="30" height="30" fill="crimson" filter="url(#blur)"/>
            <rect x="75" y="20" width="20" height="20" fill="navy" filter="url(#dilate)"/>
        </svg>
        """#

    @Test
    @available(macOS 13.0, iOS 16.0, *)
    func onlyFiltersDrawnTheSameAreMarkedByDefault() throws {
        let exact = try #require(SVG(xml: Self.mapped))
        let preferred = try #require(SVG(xml: Self.mapped, options: .preferSwiftUIFilters))
        let both = try #require(SVG(xml: Self.mapped, options: [.preferSwiftUIFilters, .softwareFilters]))

        // the blur and the drop shadow; hue-rotate takes colours out of 0...1
        #expect(exact.tree.canvasFilterCount == 2)
        #expect(preferred.tree.canvasFilterCount == 3)
        #expect(!both.hasCanvasFilters)
    }

    @Test
    @available(macOS 13.0, iOS 16.0, *)
    func softwareFiltersOptionHasNoCanvasFilters() throws {
        let native = try #require(SVG(xml: Self.mapped, options: .preferSwiftUIFilters))
        let plain = try #require(SVG(xml: Self.mapped, options: .softwareFilters))

        #expect(native.tree.canvasFilterCount == 3)
        #expect(!plain.hasCanvasFilters)
        #expect(native.commands.count == plain.commands.count)
    }

    @Test
    @available(macOS 13.0, iOS 16.0, *)
    func resizedSVGSharesItsTree() throws {
        let native = try #require(SVG(xml: Self.mapped, options: .preferSwiftUIFilters))
        let resized = native.sized(CGSize(width: 240, height: 75))

        #expect(resized.hasCanvasFilters)
        #expect(CGFilterLayerCache.isSame(resized.tree, native.tree))
        #expect(resized.transform == CGAffineTransform(scaleX: 1.5, y: 0.75))
    }

    @Test
    @available(macOS 13.0, iOS 16.0, *)
    func unmappedFiltersHaveNoCanvasFilters() throws {
        let xml = Self.mixed.replacingOccurrences(of: #"stdDeviation="2""#, with: #"stdDeviation="2 0""#)
        let svg = try #require(SVG(xml: xml))

        #expect(!svg.hasCanvasFilters)
    }

    @Test
    @available(macOS 13.0, iOS 16.0, *)
    func graphicsContextMatchesCoreGraphics() throws {
        let native = try #require(SVG(xml: Self.mapped, options: .preferSwiftUIFilters))
        let reference = try Self.reference(Self.mapped)
        let unfiltered = try Self.reference(Self.mapped, options: .disableFilters)

        let drawn = try #require(
            Self.render(size: native.size) { context, _ in
                context.draw(native)
            }
        )

        #expect(Self.difference(drawn, reference) < 1)
        // the filters change far more of the image than the renderers differ by
        #expect(Self.difference(unfiltered, reference) > 5)
    }

    @Test
    @available(macOS 13.0, iOS 16.0, *)
    func shadowsWithinAndBelowMatchCoreGraphics() throws {
        let xml = #"""
            <svg width="100" height="100" viewBox="0 0 100 100" xmlns="http://www.w3.org/2000/svg">
                <filter id="f" x="5" y="5" width="90" height="90" filterUnits="userSpaceOnUse"
                        color-interpolation-filters="sRGB">
                    <feFlood flood-opacity="0" result="BackgroundImageFix"/>
                    <feColorMatrix in="SourceAlpha" values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 127 0" result="hardAlpha"/>
                    <feOffset dx="3" dy="5"/>
                    <feGaussianBlur stdDeviation="2.5"/>
                    <feColorMatrix values="0 0 0 0 0 0 0 0 0 0.3 0 0 0 0 0 0 0 0 0.6 0"/>
                    <feBlend mode="normal" in2="BackgroundImageFix" result="effect1_dropShadow"/>
                    <feBlend mode="normal" in="SourceGraphic" in2="effect1_dropShadow" result="shape"/>
                    <feColorMatrix in="SourceAlpha" values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 0 127 0" result="hardAlpha"/>
                    <feOffset dx="6" dy="4"/>
                    <feGaussianBlur stdDeviation="3"/>
                    <feComposite in2="hardAlpha" operator="arithmetic" k2="-1" k3="1"/>
                    <feColorMatrix values="0 0 0 0 0 0 0 0 0 0 0 0 0 0 1 0 0 0 0.8 0"/>
                    <feBlend mode="normal" in2="shape"/>
                </filter>
                <rect width="100" height="100" fill="white"/>
                <rect x="25" y="25" width="50" height="50" rx="12" fill="orange" filter="url(#f)"/>
            </svg>
            """#
        let native = try #require(SVG(xml: xml))
        #expect(native.tree.canvasFilterCount == 1)

        let drawn = try #require(
            Self.render(size: native.size) { context, _ in
                context.draw(native)
            }
        )
        let reference = try Self.reference(xml)

        // the edge of the shape differs: its alpha is all or nothing to the filter
        #expect(Self.difference(drawn, reference) < 1.5)
        #expect(Self.difference(try Self.reference(xml, options: .disableFilters), reference) > 10)
    }

    @Test
    @available(macOS 13.0, iOS 16.0, *)
    func graphicsContextDrawsMixedFilters() throws {
        // without a cache CoreGraphics filters what does not map as it is drawn
        let native = try #require(SVG(xml: Self.mixed))
        #expect(native.tree.canvasFilterCount == 1)

        let drawn = try #require(
            Self.render(size: native.size) { context, _ in
                context.draw(native)
            }
        )

        #expect(Self.difference(drawn, try Self.reference(Self.mixed)) < 1)
    }

    @Test
    @available(macOS 13.0, iOS 16.0, *)
    func viewMatchesCoreGraphics() throws {
        let native = try #require(SVG(xml: Self.mapped, options: .preferSwiftUIFilters))

        let drawn = try #require(Self.image(of: SVGView(svg: native)))

        #expect(Self.difference(drawn, try Self.reference(Self.mapped)) < 1)
    }

    @Test
    @available(macOS 13.0, iOS 16.0, *)
    func stretchedViewMatchesCoreGraphics() throws {
        // filters are in user space: a blur is wider along the axis stretched further
        let size = CGSize(width: 240, height: 75)
        let native = try #require(SVG(xml: Self.mapped, options: .preferSwiftUIFilters))

        let drawn = try #require(
            Self.image(of: SVGView(svg: native).resizable().frame(width: size.width, height: size.height))
        )

        #expect(Self.difference(drawn, try Self.reference(Self.mapped, size: size)) < 1)
    }

    // a blur that differs between directions, cut through by a clip
    @Test(arguments: ["8 1", "1 8", "0 6"] as [String])
    @available(macOS 13.0, iOS 16.0, *)
    func stretchedBlurMatchesCoreGraphics(stdDeviation: String) throws {
        let xml = #"""
            <svg width="120" height="120" xmlns="http://www.w3.org/2000/svg">
                <filter id="b" x="-0.5" y="-0.25" width="2" height="1.5">
                    <feGaussianBlur stdDeviation="\#(stdDeviation)"/>
                </filter>
                <clipPath id="c"><rect x="0" y="0" width="100" height="70"/></clipPath>
                <g transform="translate(10 5) scale(1.5 1)" clip-path="url(#c)">
                    <rect x="20" y="40" width="30" height="40" fill="navy" filter="url(#b)"/>
                </g>
            </svg>
            """#
        let native = try #require(SVG(xml: xml, options: .preferSwiftUIFilters))
        #expect(native.tree.canvasFilterCount == 1)

        let drawn = try #require(Self.image(of: SVGView(svg: native)))

        #expect(Self.difference(drawn, try Self.reference(xml)) < 2)
    }

    // the filters are chosen for a canvas the SVG is only scaled and moved on
    @Test(
        arguments: [
            ("6 1", 30.0, 1.0),
            ("3", 45.0, 3.0),
        ] as [(String, Double, Double)]
    )
    @available(macOS 13.0, iOS 16.0, *)
    func turnedContextDrawsSwiftDrawFilters(stdDeviation: String, degrees: Double, stretch: Double) throws {
        let xml = #"""
            <svg width="40" height="40" xmlns="http://www.w3.org/2000/svg">
                <filter id="b" x="-1" y="-1" width="3" height="3"><feGaussianBlur stdDeviation="\#(stdDeviation)"/></filter>
                <rect x="12" y="12" width="16" height="16" fill="navy" filter="url(#b)"/>
            </svg>
            """#
        let native = try #require(SVG(xml: xml, options: .preferSwiftUIFilters))
        let software = try #require(SVG(xml: xml, options: .softwareFilters))
        #expect(native.hasCanvasFilters)
        let size = CGSize(width: 200, height: 200)
        let rect = CGRect(x: -20 * stretch, y: -20, width: 40 * stretch, height: 40)

        func draw(_ svg: SVG) -> [UInt8]? {
            Self.render(size: size) { context, _ in
                context.translateBy(x: 100, y: 100)
                context.rotate(by: .degrees(degrees))
                context.draw(svg, in: rect)
            }
        }

        #expect(Self.difference(try #require(draw(native)), try #require(draw(software))) == 0)
    }

    // CoreGraphics reports the clip of the canvas without the context's transform, so a filter layer or
    // mask sized from it was cut off where the transform moved the drawing from negative coordinates
    @Test(arguments: [SVG.Options.softwareFilters, .default] as [SVG.Options])
    @available(macOS 13.0, iOS 16.0, *)
    func movedContextDrawsFiltersPatternsAndMasksWhole(options: SVG.Options) throws {
        let xml = #"""
            <svg width="60" height="40" xmlns="http://www.w3.org/2000/svg">
                <filter id="b" x="-1" y="-1" width="3" height="3"><feGaussianBlur stdDeviation="3"/></filter>
                <pattern id="p" width="6" height="6" patternUnits="userSpaceOnUse">
                    <path d="M0 0h4v1h-3v2h-1z" fill="crimson"/>
                </pattern>
                <mask id="m"><circle cx="45" cy="28" r="9" fill="white"/></mask>
                <rect x="4" y="4" width="16" height="16" fill="navy" filter="url(#b)"/>
                <rect x="34" y="2" width="22" height="14" fill="url(#p)"/>
                <rect x="30" y="16" width="30" height="24" fill="teal" mask="url(#m)"/>
            </svg>
            """#
        let svg = try #require(SVG(xml: xml, options: options))
        let size = CGSize(width: 200, height: 160)

        let placed = try #require(
            Self.render(size: size) { context, _ in
                context.draw(svg, in: CGRect(x: 40, y: 50, width: 120, height: 80))
            }
        )
        let moved = try #require(
            Self.render(size: size) { context, _ in
                context.translateBy(x: 100, y: 90)
                context.scaleBy(x: 2, y: 2)
                context.draw(svg, in: CGRect(x: -30, y: -20, width: 60, height: 40))
            }
        )
        let movedSlices = try #require(
            Self.render(size: size) { context, _ in
                context.translateBy(x: 100, y: 90)
                context.scaleBy(x: 2, y: 2)
                context.draw(svg, in: CGRect(x: -30, y: -20, width: 60, height: 40), capInsets: EdgeInsets())
            }
        )

        // half a turn about the centre of the canvas, which draws every pixel in the opposite one
        let turned = try #require(
            Self.render(size: size) { context, _ in
                context.translateBy(x: size.width, y: size.height)
                context.rotate(by: .degrees(180))
                context.draw(svg, in: CGRect(x: 40, y: 50, width: 120, height: 80))
            }
        )
        let opposite = stride(from: placed.count - 4, through: 0, by: -4).flatMap { placed[$0..<($0 + 4)] }

        #expect(Self.difference(moved, placed) == 0)
        #expect(Self.difference(movedSlices, placed) == 0)
        #expect(Self.difference(turned, opposite) < 1)
        // something is drawn
        #expect(Self.difference(placed, [UInt8](repeating: 255, count: placed.count)) > 5)
    }

    @Test
    @available(macOS 13.0, iOS 16.0, *)
    func templateViewDrawsPlan() throws {
        // without the background, so the foreground has the shape of what is drawn and blurred
        let background = ##"<rect width="160" height="100" fill="#f4f1ea"/>"##
        let xml = Self.mapped.replacingOccurrences(of: background, with: "")
        let native = try #require(SVG(xml: xml, options: .preferSwiftUIFilters))
        #expect(native.tree.canvasFilterCount == 3)

        let drawn = try #require(
            Self.image(of: SVGView(svg: native).renderingMode(.template).foregroundColor(.black))
        )
        // every colour black, as the template draws them
        let black = xml.replacingOccurrences(of: #"<svg "#, with: #"<svg filter="brightness(0)" "#)
        let expected = try Self.reference(black)

        #expect(Self.difference(drawn, expected) < 1)
        #expect(Self.difference(try Self.reference(black, options: .disableFilters), expected) > 2)
    }

    @Test
    @available(macOS 13.0, iOS 16.0, *)
    func deferredFiltersFillCache() async throws {
        let native = try #require(SVG(xml: Self.mixed))
        let reference = try Self.reference(Self.mixed)
        let rect = CGRect(origin: .zero, size: native.size)
        let cache = CGFilterLayerCache()
        let deferred = Mutex([CGFilterLayerFill]())

        // the first draw leaves the filter CoreGraphics is given for the background
        let first = try #require(
            Self.render(size: native.size) { context, _ in
                let filters = CanvasFilters(cache: cache, defersMisses: true) { fills in
                    deferred.withLock { $0.append(contentsOf: fills) }
                }
                _ = context.drawCanvasFilters(of: native, in: rect, filters: filters)
            }
        )
        let fills = deferred.withLock { $0 }
        #expect(fills.count == 1)
        #expect(cache.count == 0)
        #expect(Self.difference(first, reference) > 1)

        await CGFilterLayerFill.perform(fills)
        #expect(cache.count == 1)

        // the next draw finds it in the cache
        let second = try #require(
            Self.render(size: native.size) { context, _ in
                let filters = CanvasFilters(cache: cache, defersMisses: false) { _ in }
                _ = context.drawCanvasFilters(of: native, in: rect, filters: filters)
            }
        )
        #expect(cache.hitCount == 1)
        #expect(Self.difference(second, reference) < 1)
    }

    // MARK: - Samples

    // Every sample with a filter SwiftUI draws, drawn in one Canvas with its filters and with SwiftDraw's:
    // what keeps the filters marked for it to those it draws the same.
    @Test(
        .enabled(if: FileManager.default.fileExists(atPath: samples.path), "Samples.bundle not reachable"),
        arguments: filterSamples
    )
    @available(macOS 13.0, iOS 16.0, *)
    func sampleDrawnBySwiftUIMatchesSwiftDraw(name: String) throws {
        let data = try Data(contentsOf: Self.samples.appendingPathComponent(name))
        let exact = try #require(SVG(data: data))
        let preferred = try #require(SVG(data: data, options: .preferSwiftUIFilters))
        let software = try #require(SVG(data: data, options: .softwareFilters))
        guard preferred.hasCanvasFilters else { return }

        let size = exact.size
        let rect = CGRect(origin: .zero, size: size)
        let expected = try #require(Self.render(size: size) { context, _ in context.draw(software, in: rect) })

        if exact.hasCanvasFilters {
            let drawn = try #require(Self.render(size: size) { context, _ in context.draw(exact, in: rect) })
            // the edges of inner shadows, at the size of an icon
            #expect(Self.difference(drawn, expected) < 2)
        }
        // close, though not the same
        let drawn = try #require(Self.render(size: size) { context, _ in context.draw(preferred, in: rect) })
        #expect(Self.difference(drawn, expected) < 8)
    }

    nonisolated static let samples = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .appendingPathComponent("Samples.bundle")

    // the samples that mention a filter
    nonisolated static let filterSamples: [String] = {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: samples.path)) ?? []
        return names.filter { $0.hasSuffix(".svg") }.sorted().filter {
            let xml = try? String(contentsOf: samples.appendingPathComponent($0), encoding: .utf8)
            return xml?.contains("filter") == true
        }
    }()

    // MARK: - Helpers

    @available(macOS 13.0, iOS 16.0, *)
    static func render(
        size: CGSize,
        _ draw: @escaping (inout GraphicsContext, CGSize) -> Void
    ) -> [UInt8]? {
        // a colour matrix is applied in the working space of the canvas
        let canvas = Canvas(opaque: false, colorMode: .nonLinear, rendersAsynchronously: false, renderer: draw)
            .frame(width: size.width, height: size.height)
        return image(of: canvas)
    }

    @available(macOS 13.0, iOS 16.0, *)
    static func image(of view: some View) -> [UInt8]? {
        let renderer = SwiftUI.ImageRenderer(content: view)
        renderer.scale = 1
        return renderer.cgImage.flatMap(pixels)
    }

    // the SVG as CoreGraphics draws it, filters included
    static func reference(_ xml: String, options: SVG.Options = .default, size: CGSize? = nil) throws -> [UInt8] {
        var svg = try #require(SVG(xml: xml, options: options))
        if let size {
            svg = svg.sized(size)
        }
        let data = try svg.pngData(scale: 1)
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        let image = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        return try #require(pixels(image))
    }

    // sRGB over white, as a page shows it
    static func pixels(_ image: CGImage) -> [UInt8]? {
        let width = image.width, height = image.height
        guard
            let context = CGContext(
                data: nil,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            )
        else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!, components: [1, 1, 1, 1])!)
        context.fill(bounds)
        context.draw(image, in: bounds)
        guard let data = context.data else { return nil }
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 4))
    }

    /// The percentage of pixels with a channel that differs visibly; 100 when the sizes differ.
    static func difference(_ lhs: [UInt8], _ rhs: [UInt8]) -> Double {
        guard lhs.count == rhs.count, !lhs.isEmpty else { return 100 }
        var differing = 0
        for index in stride(from: 0, to: lhs.count, by: 4) {
            let worst = (0..<3).map { abs(Int(lhs[index + $0]) - Int(rhs[index + $0])) }.max() ?? 0
            if worst > 12 {
                differing += 1
            }
        }
        return Double(differing) / Double(lhs.count / 4) * 100
    }
}
#endif
