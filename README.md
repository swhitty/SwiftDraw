[![Build](https://github.com/swhitty/SwiftDraw/actions/workflows/build.yml/badge.svg)](https://github.com/swhitty/SwiftDraw/actions/workflows/build.yml)
[![CodeCov](https://codecov.io/gh/swhitty/SwiftDraw/graphs/badge.svg)](https://codecov.io/gh/swhitty/SwiftDraw)
[![Platforms](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fswhitty%2FSwiftDraw%2Fbadge%3Ftype%3Dplatforms)](https://swiftpackageindex.com/swhitty/SwiftDraw)
[![Swift 6.2](https://img.shields.io/endpoint?url=https%3A%2F%2Fswiftpackageindex.com%2Fapi%2Fpackages%2Fswhitty%2FSwiftDraw%2Fbadge%3Ftype%3Dswift-versions)](https://swiftpackageindex.com/swhitty/SwiftDraw)

# Introduction

**SwiftDraw** displays SVG images natively in SwiftUI, UIKit and AppKit. It includes a pure-Swift SVG parser and renderer, plus a command-line tool for converting SVGs to PNG, PDF, custom SF Symbols and Swift source code.

- [Usage](#usage)
  - [SwiftUI](#swiftui)
  - [Loading and Transforming SVGs](#loading-and-transforming-svgs)
  - [UIKit](#uikit)
  - [AppKit](#appkit)
- [Command Line Tool](#command-line-tool)
  - [Installation](#installation)
  - [SF Symbol](#sf-symbol)
    - [Alignment](#alignment)
  - [Swift Code Generation](#swift-code-generation)
- [Credits](#credits)

## Usage

### SwiftUI

`SVGView` works much like SwiftUI’s built-in `Image` view:

```swift
import SwiftDraw

SVGView("sample.svg")
```

By default, the SVG is rendered at its intrinsic size. To make it flexible within layouts, mark it as resizable:

```swift
SVGView("sample.svg")
    .resizable()
    .scaledToFit()
```

`SVGView` works just like `Image`:

- `.scaledToFit()` to scale proportionally so the SVG fits inside its container.  
- `.scaledToFill()` to fill the entire container, cropping if necessary.  
- `.resizable(resizingMode: .tile)` to repeat the SVG as tiles across the available space.

SVGs can also be rendered as templates, replacing every non-transparent pixel with the current foreground style:

```swift
SVGView("spider.svg")
    .renderingMode(.template)
    .foregroundStyle(
        LinearGradient(
            colors: [.blue, .purple],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    )
```

| `.original` | `.template` |
|:-----------:|:-----------:|
| <img src="Documentation/spider-original.webp" width="200" alt="Spider SVG rendered using original mode" /> | <img src="Documentation/spider-template.webp" width="200" alt="Spider SVG rendered with a blue-to-purple gradient using template mode" /> |

When loading by name, `SVGView` maintains an internal cache for efficient repeated lookups.  
For more predictable performance (avoiding cache lookups or parsing), you can pass in an already-constructed `SVG` instance:

```swift
var image: SVG

var body: some View {
    SVGView(svg: image)
}
```

Remote SVGs can be loaded using `AsyncSVGView`:

```swift
AsyncSVGView(url: URL(string: "https://example.com/image.svg"))
    .resizable()
    .scaledToFit()
```

For custom loading and error states, use the phase-based initializer:

```swift
AsyncSVGView(url: url) { phase in
    switch phase {
    case .empty:
        ProgressView()
    case .success(let svg):
        SVGView(svg: svg)
    case .failure:
        Image(systemName: "exclamationmark.triangle")
    }
}
```

### Loading and Transforming SVGs

SVG images can be loaded and rasterized to `UIImage` or `NSImage`:

```swift
let svg = SVG(named: "sample.svg", in: .main)!
imageView.image = svg.rasterize()
```

Transformations can be added before rasterizing:

```swift
let svg = SVG(named: "fish.svg")!   // 100x100
    .expanded(left: 10, right: 10)  // 120x100
    .scaled(2)                      // 240x200

imageView.image = svg.rasterize()   // 240x200
```

### UIKit

Create a `UIImage` directly from an SVG within a bundle, `Data` or file `URL`:

```swift
import SwiftDraw
let image = UIImage(svgNamed: "sample.svg")
```

### AppKit

Create an `NSImage` directly from an SVG within a bundle, `Data` or file `URL`:

```swift
import SwiftDraw
let image = NSImage(svgNamed: "sample.svg")
```

### Fonts

An SVG's text uses the fonts it embeds with `@font-face`, then installed fonts. `SVGFonts` maps the font families an SVG asks for to other fonts, without registering anything with the system. A family is a generic family (`serif`, `sans-serif`, `monospace`, `cursive`, `fantasy`) or a family name, and maps to targets tried in order:

```swift
SVGFonts.default = SVGFonts([
    .sansSerif: [
        .faces([
            .resource("Inter-Regular.woff2"),
            .resource("Inter-Bold.woff2"),
            .resource("Inter-Italic.woff2")
        ]),
        .family("Helvetica")
    ],
    "Helvetica": [.file(interURL)],
    .monospace: [.family("Menlo")],
    .cursive: [.family(.serif)]
])
```

- A target is another family (`.family("Inter")`, `.family(.serif)`), used as if the SVG had asked for it: its own mapping, the SVG's `@font-face` fonts or the installed font (a family or a PostScript name), or a generic family's built-in font. A family already being resolved isn't mapped again, so mappings can't loop. Or it is font faces from a file (`.file(url)`), data (`.data(data)`) or a file in a bundle (`.resource(name, in:)`, the main bundle by default). A target that can't be loaded is skipped for the next.
- `.faces([...])` gives several faces of one font. Each face's weight and style are read from the font. Faces are matched as `@font-face` rules are, and only the bold or italic a face lacks is synthesized.
- The SVG's own `@font-face` rules win over a mapping. `local("Name")` also finds a mapped face by its full name or PostScript name.
- Font files are read and decoded once, through one cache shared with `@font-face` fonts. WOFF and WOFF2 are decoded only where `Compression` is available (Apple platforms).

Fonts are chosen while an SVG is parsed. Set `SVGFonts.default` once at launch, or pass `fonts:` to override it for one SVG. Create each `SVGFonts` once and reuse it: `SVGGCache` keys loaded SVGs by the instance.

```swift
SVGView("label.svg", fonts: fonts)
let svg = SVG(named: "label.svg", fonts: fonts)
let image = svg?.rasterize()
```

`AsyncSVGView`, `CGTextRenderer` and `SFSymbolRenderer` take `fonts:` too; `UIImage` and `NSImage` initialisers use the default, so rasterize an `SVG` to pass other fonts. SF Symbol export turns text into outlines, so the mapped fonts are part of the symbol:

```swift
let renderer = SFSymbolRenderer(
    size: .small,
    options: .default,
    insets: .init(),
    insetsUltralight: .init(),
    insetsBlack: .init(),
    precision: 3,
    isLegacyInsets: false,
    fonts: fonts
)
let symbol = try renderer.render(regular: url, ultralight: nil, black: nil)
```

On Linux, Windows and Android, where there is no CoreText, SF Symbol export outlines text from TrueType fonts itself:

- Mapped `.ttf` files and data work as on Apple platforms. Fonts with CFF outlines (most `.otf` files) can't be outlined, so their text is skipped for the next target.
- WOFF and WOFF2 targets can't be decoded without `Compression`, so they are skipped.
- A `.family` target naming an installed font is found only if the font is in the system's font directories (such as `/usr/share/fonts`).

### Diagnostics

Unsupported content and parsing errors are reported while an SVG is parsed and rendered. These messages are written to the standard streams by default; `Log.handler` routes them somewhere else instead:

```swift
import SwiftDraw

Log.handler = { level, message in
    switch level {
    case .info:    logger.info("\(message)")
    case .warning: logger.warning("\(message)")
    case .error:   logger.error("\(message)")
    }
}
```

Or silences them entirely:

```swift
Log.handler = Log.silent
```

Assign the handler once during startup, before any SVG is loaded. The command line tool exposes the same control with `--quiet`, which reports failures only.

## Command line tool

The command line tool converts SVGs to other formats: PNG, JPEG, SFSymbol and Swift source code.

```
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
```

```bash
$ swiftdraw simple.svg --format png --scale 3x
```

```bash
$ swiftdraw simple.svg --format pdf
```

#### Resolving relative dimensions

When the root `<svg>` uses percent values (`width="100%"`) or omits `width`/`height` entirely, SwiftDraw cannot determine the canvas size from the file alone. In those cases provide an explicit canvas size with `--size`, which acts as the viewport that percent values resolve against and as a fallback when both `width`/`height` and `viewBox` are missing:

```bash
$ swiftdraw responsive.svg --format png --size 800x600
```

If the SVG already declares a `viewBox`, missing `width`/`height` fall back to its dimensions automatically and `--size` is not required.

### Installation

You can install the `swiftdraw` command-line tool on macOS using [Homebrew](http://brew.sh/). Assuming you already have Homebrew installed, just type:

```bash
$ brew install swiftdraw
```

To update to the latest version once installed:

```bash
$ brew upgrade swiftdraw
```

Alternatively download the latest command line tool [here](https://github.com/swhitty/SwiftDraw/releases/latest/download/SwiftDraw.dmg.zip).

### SF Symbol

Custom SF Symbols can be created from a single SVG.  SwiftDraw expands strokes, winds paths using the [non-zero rule](https://en.wikipedia.org/wiki/Nonzero-rule) and aligns elements generating a symbol that can be imported directly into Xcode.

<big><pre>
$ swiftdraw [key.svg](https://github.com/swhitty/SwiftDraw/blob/main/Samples.bundle/key/key.svg) --format sfsymbol
</pre></big>
<img src="https://github.com/swhitty/SwiftDraw/blob/main/Samples.bundle/key/key-single.svg" width="400" />

Optional variants `--ultralight` and `--black` can also be provided:

<big><pre>
$ swiftdraw [key.svg](https://github.com/swhitty/SwiftDraw/blob/main/Samples.bundle/key/key.svg) --format sfsymbol --ultralight [key-ultralight.svg](https://github.com/swhitty/SwiftDraw/blob/main/Samples.bundle/key/key-ultralight.svg) --black [key-black.svg](https://github.com/swhitty/SwiftDraw/blob/main/Samples.bundle/key/key-black.svg)
</pre></big>
<img src="https://github.com/swhitty/SwiftDraw/blob/main/Samples.bundle/key/key-symbol.svg" width="400" />

#### Alignment

By default, SwiftDraw automatically sizes and aligns the content to the template guides.  The auto alignment insets are output by the tool:

```bash
$ swiftdraw simple.svg --format sfsymbol --insets auto
Alignment: --insets 0,-22.8571,0,-22.8571
```

Insets can be provided in the form `--insets top,left,bottom,right` specifying a `Double` or `auto` for each edge:

```bash
$ swiftdraw simple.svg --format sfsymbol --insets 40,auto,40,auto
Alignment: --insets 40,-11.4286,40,-11.4286
```

Insets are measured inwards from each edge of the SVG, in its own units, and mark out the rectangle that is aligned to the template. Its top and bottom are placed on the cap height and baseline, which sets the scale, and its left and right become the margins. Positive top and bottom insets let content extend above the cap height and below the baseline; negative left and right insets add space beside the symbol.

Variants can also be aligned using `--ultralight-insets` and `--black-insets`.

#### Auto-generated weight variants

When matching ultralight or black SVGs are not available, SwiftDraw can synthesize them from the regular SVG by scaling every `stroke-width` value before strokes are expanded. Both decimal and percent forms are accepted:

```bash
$ swiftdraw key.svg --format sfsymbol \
    --ultralight-stroke-width 50% \
    --black-stroke-width 2.0
```

Notes:
 - An explicit `--ultralight` or `--black` SVG always wins over the matching `--*-stroke-width` flag. A warning is printed if both are supplied.
 - The scaler walks element attributes, inline styles, and `<style>` rules. If the regular SVG has no `stroke-width` values to scale, a warning is printed and the regular paths are reused unchanged.
 - Only `stroke-width` is scaled today. Future work could add scaling for related attributes (for example, dash arrays).

### Swift Code Generation

Swift source code can also be generated from an SVG using the tool:

```bash
$ swiftdraw simple.svg --format swift
```

```xml
<?xml version="1.0" encoding="utf-8"?>
<svg version="1.1" xmlns="http://www.w3.org/2000/svg" width="160" height="160">
  <rect width="160" height="160" fill="snow" />
  <path d="m 80 30 a 50 50 0 1 0 50 50 h -50 z" fill="pink" stroke="black" stroke-width="2"/>
</svg>
```

```swift
struct SimpleView: View {

  var body: some View {
    if isResizable {
      canvas
        .frame(idealWidth: 160.0, idealHeight: 160.0)
    } else {
      canvas
        .frame(width: 160.0, height: 160.0)
    }
  }

  private var isResizable = false

  func resizable() -> Self {
     var copy = self 
     copy.isResizable = true
     return copy
  }

  var canvas: some View {
    Canvas(
      opaque: false,
      colorMode: .linear,
      rendersAsynchronously: false
    ) { context, size in
      let scale = CGSize(width: size.width / 160.0, height: size.height / 160.0)                                  
      context.withCGContext { ctx in
        ctx.scaleBy(x: scale.width, y: scale.height)
        let rgb = CGColorSpaceCreateDeviceRGB()
        let color1 = CGColor(colorSpace: rgb, components: [1, 0.98, 0.98, 1])!
        ctx.setFillColor(color1)
        ctx.fill(CGRect(x: 0, y: 0, width: 160, height: 160))
        let color2 = CGColor(colorSpace: rgb, components: [1, 0.753, 0.796, 1])!
        ctx.setFillColor(color2)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 80, y: 30))
        path.addCurve(to: CGPoint(x: 30, y: 80),
                       control1: CGPoint(x: 52.39, y: 30),
                       control2: CGPoint(x: 30, y: 52.39))
        path.addCurve(to: CGPoint(x: 80, y: 130),
                       control1: CGPoint(x: 30, y: 107.61),
                       control2: CGPoint(x: 52.39, y: 130))
        path.addCurve(to: CGPoint(x: 130, y: 80),
                       control1: CGPoint(x: 107.61, y: 130),
                       control2: CGPoint(x: 130, y: 107.61))
        path.addLine(to: CGPoint(x: 80, y: 80))
        path.closeSubpath()
        ctx.addPath(path)
        ctx.fillPath()
        ctx.setLineCap(.butt)
        ctx.setLineJoin(.miter)
        ctx.setLineWidth(2)
        ctx.setMiterLimit(4)
        let color3 = CGColor(colorSpace: rgb, components: [0, 0, 0, 1])!
        ctx.setStrokeColor(color3)
        ctx.addPath(path)
        ctx.strokePath()    
      }
    }
  }
}
```

Source code can be generated using [www.whileloop.com/swiftdraw](https://www.whileloop.com/swiftdraw).


# Credits

SwiftDraw is primarily the work of [Simon Whitty](https://github.com/swhitty).

([Full list of contributors](https://github.com/swhitty/SwiftDraw/graphs/contributors))
