import AppKit
import ImageIO
import SwiftDraw
import SwiftUI
import UniformTypeIdentifiers

let usage = """
    usage: canvas-render <in.svg> <out.png> [--size WxH] [--scale 2] [--color-mode linear|nonLinear]
           canvas-render --benchmark <in.svg>... [--size WxH] [--scale 2] [--color-mode M] [--software-filters|--prefer-swiftui-filters]

    Renders an SVG as SwiftDraw's SVGView draws it in SwiftUI, with ImageRenderer.
      --size WxH          points to stretch the image to (default: the SVG's own size)
      --scale 2           pixels per point
      --color-mode M      draw with GraphicsContext.draw(_:in:) in a Canvas of that colour mode, instead of
                          SVGView. It evaluates SwiftDraw's own filters on every draw, where SVGView draws
                          without them first, evaluates them in the background and keeps the results.
      --software-filters  SVG.Options.softwareFilters: SwiftDraw's own filters, not SwiftUI's
      --prefer-swiftui-filters
                          SVG.Options.preferSwiftUIFilters: every filter SwiftUI has an equivalent of
      --benchmark         draw each file and print, as tab-separated values, the time (and the CPU time of
                          the whole process) of its first draw, a redraw and a draw at a new size, in
                          milliseconds, and how far it raised the most memory the process has used, in MB (one
                          file a run for a figure of its own)
    """

func fail(_ message: String, code: Int32 = 1) -> Never {
    FileHandle.standardError.write(Data("canvas-render: \(message)\n".utf8))
    exit(code)
}

struct Arguments {
    var inputs: [URL]
    var output: URL?
    var benchmark = false
    var softwareFilters = false
    var prefersSwiftUIFilters = false
    var size: CGSize?
    var scale = 2.0
    var colorMode: ColorRenderingMode?

    init(_ args: [String]) {
        var paths: [String] = []
        var iterator = args.makeIterator()
        while let a = iterator.next() {
            switch a {
            case "--size":
                let parts = (iterator.next() ?? "").split(separator: "x").compactMap { Double($0) }
                guard parts.count == 2, parts[0] > 0, parts[1] > 0 else {
                    fail("--size needs WxH\n\n\(usage)", code: 2)
                }
                size = CGSize(width: parts[0], height: parts[1])
            case "--scale":
                let text = (iterator.next() ?? "").replacingOccurrences(of: "x", with: "")
                guard let value = Double(text), value > 0 else { fail("--scale needs a number\n\n\(usage)", code: 2) }
                scale = value
            case "--color-mode":
                switch iterator.next() {
                case "linear": colorMode = .linear
                case "nonLinear": colorMode = .nonLinear
                default: fail("--color-mode needs linear or nonLinear\n\n\(usage)", code: 2)
                }
            case "--benchmark": benchmark = true
            case "--software-filters": softwareFilters = true
            case "--prefer-swiftui-filters": prefersSwiftUIFilters = true
            case _ where a.hasPrefix("-"):
                fail("unknown option \(a)\n\n\(usage)", code: 2)
            default:
                paths.append(a)
            }
        }
        guard benchmark ? !paths.isEmpty : paths.count == 2 else { fail(usage, code: 2) }
        inputs = paths.prefix(benchmark ? paths.count : 1).map { URL(fileURLWithPath: $0) }
        output = benchmark ? nil : URL(fileURLWithPath: paths[1])
    }

    func makeSVG(_ input: URL) -> SVG {
        guard let data = try? Data(contentsOf: input) else { fail("cannot read \(input.path)") }
        // the options by their values, which an older SwiftDraw ignores: this builds against any
        var options = SVG.Options.default
        if softwareFilters {
            options.insert(SVG.Options(rawValue: 1 << 2))
        }
        if prefersSwiftUIFilters {
            options.insert(SVG.Options(rawValue: 1 << 3))
        }
        guard let svg = SVG(data: data, options: options) else { fail("cannot parse \(input.path)") }
        return svg
    }
}

@MainActor
func makeView(_ svg: SVG, arguments: Arguments, scaledBy factor: Double = 1) -> AnyView {
    var size = arguments.size ?? svg.size
    size = CGSize(width: size.width * factor, height: size.height * factor)
    if let colorMode = arguments.colorMode {
        return AnyView(
            Canvas(opaque: false, colorMode: colorMode, rendersAsynchronously: false) { context, size in
                context.draw(svg, in: CGRect(origin: .zero, size: size))
            }
            .frame(width: size.width, height: size.height)
        )
    }
    return AnyView(SVGView(svg: svg).resizable().frame(width: size.width, height: size.height))
}

/// The image's pixels as sRGB, to tell when two draws are the same and to write them without a profile surprise.
func makePixels(_ image: CGImage) -> (context: CGContext, data: Data)? {
    guard
        let space = CGColorSpace(name: CGColorSpace.sRGB),
        let context = CGContext(
            data: nil,
            width: image.width,
            height: image.height,
            bitsPerComponent: 8,
            bytesPerRow: image.width * 4,
            space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
    else { return nil }
    context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    guard let bytes = context.data else { return nil }
    return (context, Data(bytes: bytes, count: image.width * image.height * 4))
}

@MainActor
func run(_ arguments: Arguments) async -> Int32 {
    guard let output = arguments.output else { return benchmark(arguments) }
    let svg = arguments.makeSVG(arguments.inputs[0])
    let renderer = ImageRenderer(content: makeView(svg, arguments: arguments))
    renderer.scale = arguments.scale
    renderer.isOpaque = false

    // SVGView draws a filter it has not evaluated yet without it, evaluates it in the background and
    // draws again, so draw until the picture has stopped changing.
    guard let first = renderer.cgImage, var pixels = makePixels(first) else { fail("nothing was drawn") }
    var quiet = 0
    let deadline = ContinuousClock.now + .seconds(5)
    while quiet < 4, ContinuousClock.now < deadline {
        try? await Task.sleep(for: .milliseconds(50))
        guard let image = renderer.cgImage, let next = makePixels(image) else { break }
        quiet = next.data == pixels.data ? quiet + 1 : 0
        pixels = next
    }

    guard
        let image = pixels.context.makeImage(),
        let destination = CGImageDestinationCreateWithURL(
            output as CFURL,
            UTType.png.identifier as CFString,
            1,
            nil
        )
    else { fail("cannot write \(output.path)") }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { fail("cannot write \(output.path)") }
    return 0
}

// MARK: - benchmark

/// Wall and process CPU time, in milliseconds.
struct Cost {
    var wall: Double
    var cpu: Double

    static func measure(_ body: () -> Void) -> Cost {
        let wall = clock_gettime_nsec_np(CLOCK_UPTIME_RAW)
        let cpu = clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID)
        autoreleasepool(invoking: body)
        return Cost(
            wall: Double(clock_gettime_nsec_np(CLOCK_UPTIME_RAW) - wall) / 1e6,
            cpu: Double(clock_gettime_nsec_np(CLOCK_PROCESS_CPUTIME_ID) - cpu) / 1e6
        )
    }

    static func median(_ costs: [Cost]) -> Cost {
        func middle(_ values: [Double]) -> Double { values.sorted()[values.count / 2] }
        return Cost(wall: middle(costs.map(\.wall)), cpu: middle(costs.map(\.cpu)))
    }

    var text: String { String(format: "%.2f\t%.2f", wall, cpu) }
}

/// The most memory this process has used, in MB.
func peakMemory() -> Double {
    var info = rusage_info_v4()
    let result = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) {
            proc_pid_rusage(getpid(), RUSAGE_INFO_V4, $0)
        }
    }
    return result == 0 ? Double(info.ri_lifetime_max_phys_footprint) / 1_048_576 : 0
}

@MainActor
func benchmark(_ arguments: Arguments) -> Int32 {
    /// Draws and reads back the pixels, as a display would need them.
    func draw(_ renderer: ImageRenderer<AnyView>) {
        guard let image = renderer.cgImage else { return }
        _ = makePixels(image)
    }
    // SwiftUI's own start up is not the image's cost
    draw(ImageRenderer(content: AnyView(Color.clear.frame(width: 8, height: 8))))

    print("file\tfirst ms\tcpu\tredraw ms\tcpu\tresize ms\tcpu\tpeak MB")
    for input in arguments.inputs {
        let baseline = peakMemory()
        // a first draw: nothing evaluated or kept yet
        let first = Cost.median(
            (0..<5).map { _ in
                let renderer = ImageRenderer(content: makeView(arguments.makeSVG(input), arguments: arguments))
                renderer.scale = arguments.scale
                return Cost.measure { draw(renderer) }
            }
        )
        let svg = arguments.makeSVG(input)
        let renderer = ImageRenderer(content: makeView(svg, arguments: arguments))
        renderer.scale = arguments.scale
        draw(renderer)
        let redraw = Cost.median((0..<30).map { _ in Cost.measure { draw(renderer) } })
        // a window being resized: every frame a new size, from the image's own to half as large again
        let resize = Cost.median(
            (1...30).map { step in
                renderer.content = makeView(svg, arguments: arguments, scaledBy: 1 + Double(step) / 60)
                return Cost.measure { draw(renderer) }
            }
        )
        let name = input.deletingPathExtension().lastPathComponent
        let peak = String(format: "%.0f", max(0, peakMemory() - baseline))
        print("\(name)\t\(first.text)\t\(redraw.text)\t\(resize.text)\t\(peak)")
    }
    return 0
}

let arguments = Arguments(Array(ProcessInfo.processInfo.arguments.dropFirst()))
exit(await run(arguments))
