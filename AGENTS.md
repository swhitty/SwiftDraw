# AGENTS.md

Guidance for coding agents working in this repository.

## Layout

- `DOM/` — `SwiftDrawDOM`: XML/SVG parser producing DOM types. Tests in `DOM/Tests`.
- `SwiftDraw/` — the library: DOM → `LayerTree` → renderers (`Renderer/`: CoreGraphics, Swift code generation, SF Symbols), plus SwiftUI/UIKit/AppKit API. Tests in `SwiftDraw/Tests`.
- `WOFF/` — `SwiftDrawWOFF`: swift-woff2 vendored at `package` access (`WOFF/VENDORED.md` says which commit and what was changed). Fonts from files and data (`@font-face`, `SVGFonts`) load through its `FontCache`, which decodes WOFF and WOFF2 where `Compression` is available (Apple platforms) and makes each `CGFont` once; `FontFace` reads TrueType fonts' metrics, names and glyphs on every platform, and glyph outlines only where there is no CoreText, where they give SF Symbol export text outlines (`SwiftDraw/Sources/Utilities/TrueTypeText.swift`). Tests in `SwiftDraw/Tests/WOFF`, where the font fixtures are.
- `BezierPath/` — `SwiftDrawBezierPath`: arcs, stroke outlines, boolean operations, hit testing and winding, vendored from swift-bezier-path and reached only through the `PathOperations` facade. `Tools/vendor-bezier-path.sh` makes the copy and applies `BezierPath/vendor.patch`, and shims in `BezierPath/Sources/Compatibility` let it build wherever SwiftDraw does; don't edit the copied files by hand. Upstream's own tests of the copy are in `BezierPath/Tests`, and the facade's in `SwiftDraw/Tests/BezierPath`. `BezierPath/README.md` says what was copied and changed.
- `CommandLine/` — the `swiftdrawcli` executable (SVG → PNG/PDF/JPEG/Swift/SF Symbol).
- `Samples.bundle/` — sample SVGs covering supported features; used for rendering comparisons.
- `Tools/swiftdraw-diff/` — dev-only package that compares SwiftDraw's rendering with WebKit and resvg (see below). Not part of the main package.
- `Tools/webkit-render/` — dev-only SVG → PNG renderer using WebKit, run by `swiftdraw-diff`.
- `Tools/canvas-render/` — dev-only SVG → PNG renderer that draws an `SVGView` with SwiftUI, run by `swiftdraw-diff --canvas`. It can also time the drawing (`--benchmark`).

## Build and test

```bash
swift build
swift test
```

The library is cross-platform: CI builds and tests on macOS, Linux (Swift 6.2 and later), Windows and Android. Code in `SwiftDraw/Sources` that uses Apple frameworks must be guarded, usually with `#if canImport(CoreGraphics)`. Passing on macOS is not enough: Linux and Windows have no CoreGraphics, so `SVG` is a stub there and AppKit does not import Foundation for you. Before opening a pull request that touches sources or tests, run the tests on Linux too:

```bash
./container-run-tests.sh
```

SwiftDraw decodes WOFF and WOFF2 on Linux with the system zlib and Brotli, so building it there needs `zlib1g-dev` and `libbrotli-dev`; the script installs them when the image has none. The script runs `swift test` in a `swift:6.4` container (Apple's `container` tool, as CI's `linux_swift_6_4` job) and passes extra arguments on, e.g. `--filter SVGHostileTests`. CI also builds with Swift 6.2, whose type checker fails on some code 6.4 accepts (for example a `@Test(arguments:)` array of tuples without an explicit type), so run that too when you add tests or generic code:

```bash
SWIFT_VERSION=6.2 ./container-run-tests.sh
``` Tests that must run everywhere should go through `DOM.SVG.parse` and `LayerTree` (with `LayerTreeProvider`) rather than `SVG(data:)`.

### Formatting

The layout is set by `.swift-format`, for the `swift format` command that ships with Swift. Format the files you changed before committing, or everything with:

```bash
swift format format --in-place --recursive .
```

`swift format lint --strict --recursive .` lists anything left over, such as an end-of-line comment that pushes its line past the limit; move the comment onto its own line.

- Indent with 4 spaces, never tabs (`.editorconfig` sets this for editors). Lines are at most 120 characters.
- When a call, signature or collection literal doesn't fit on one line, put each argument on its own line and the closing bracket on a line of its own:

  ```swift
  func renderCommands(
      for shape: Shape,
      stroke: StrokeAttributes
  ) -> [RendererCommand<P.Types>] {
  ```

- Don't write `self.` where Swift doesn't need it. Inside an `init`, always use `self.` for the type's own properties and methods. `swift format` doesn't check this, so follow it by hand.
- Code inside a multi-line string literal, such as generated Swift or SVG test input, keeps its own indentation.

`.git-blame-ignore-revs` lists the commits that only reformatted code. Run `git config blame.ignoreRevsFile .git-blame-ignore-revs` once so `git blame` skips them; GitHub's blame view skips them automatically.

### Locking

Guard shared mutable state with `Mutex` (`DOM/Sources/Mutex.swift`, `package` in SwiftDrawDOM), not `NSLock`, `os_unfair_lock`, `DispatchQueue` or `@unchecked Sendable` with a hand-rolled lock. Keep the state inside the mutex (`Mutex(State())` and `withLock { $0… }`) so it can't be read without holding the lock, and a class holding only a `Mutex` and immutable properties can be plain `Sendable`. It backports `Synchronization.Mutex` on Darwin and is `Synchronization.Mutex` elsewhere, so on Linux a file that calls `withLock` must import `Synchronization` itself:

```swift
#if !canImport(Darwin)
import Synchronization
#endif
```

### Writing tests

All tests use Swift Testing (`import Testing`, `@Test`, `#expect`, `#require`); there is no XCTest, so convert tests brought in from other branches or pull requests. Each suite is an implicit one: a plain `struct` (a `class` only when a test needs `deinit`) holding `@Test` functions named for the behaviour without a `test` prefix, with no free-standing `@Test` functions. Use `@Suite` only to set a trait such as `.serialized` or `.timeLimit`, never just for a display name. Use `@Test(arguments:)` instead of looping over inputs or writing near-duplicate tests. Compare floating-point values with `#expect(a.isApproximately(b, tolerance: 0.001))` (`SwiftDraw/Tests/Utilities/FloatingPoint+Approximately.swift`).

Swift Testing runs tests in parallel. Give each test its own state (caches, temporary file names, renderers) rather than sharing globals, or mark the suite `@Suite(.serialized)` when it must touch global state such as the log sink. Tests that draw with AppKit or UIKit (`NSImage`, `UIImage`, views) need `@MainActor`.

## Checking rendering changes

Unit tests don't catch most visual regressions. For any change under `SwiftDraw/Sources` or `DOM/Sources` that can affect rendered output, run `swiftdraw-diff`. It renders `Samples.bundle` with SwiftDraw at `main` and with your working copy, scores both against WebKit (Safari's engine) and, with `--resvg`, against [resvg](https://github.com/linebender/resvg), and reports what changed. It needs macOS 26 with a logged-in GUI session (for WebKit).

Neither reference is the truth. WebKit renders SVG as an `<img>`, which lacks some SVG 2 and CSS features (CSS filter functions, markers on all shapes, context paint, `mix-blend-mode`) and offsets middle- and end-anchored text. resvg supports more of SVG but has gaps of its own (for example `color(display-p3 …)`). A second reference shows where WebKit falls short, so pass `--resvg` when resvg is installed (`brew install resvg`).

From the repo root:

```bash
swift build -c release -q --package-path Tools/swiftdraw-diff
```

```bash
Tools/swiftdraw-diff/.build/release/swiftdraw-diff compare --base main --resvg Samples.bundle
```

swiftdraw-diff runs three renderers and diffs their PNGs:

- `webkit-render` (`Tools/webkit-render`, built on first use) renders each SVG and decides its size: the browser's natural size, clamped to `--max` and rounded to whole points. Every renderer draws at that size.
- `swiftdrawcli`, built from this repo for each revision. The working copy is rebuilt on every run, so uncommitted changes are always included; a commit's build is cached by SHA in `~/Library/Caches/swiftdraw-diff`, so the first compare against a new base takes about a minute and later ones reuse it.
- `resvg` from `PATH`, with SwiftDraw's fallback fonts (Times, Helvetica, Courier) and CSS's 16px default font size so text is comparable.

`--swiftdraw-path`, `--webkit-render-path` and `--resvg-path` use a given binary instead. WebKit, resvg and committed SwiftDraw renders are cached too; pass `--no-cache` to render everything.

To score one revision without comparing, drop `compare`: `swiftdraw-diff Samples.bundle --resvg` scores the working copy, `--head 0.30.0` a tag or branch.

### The SwiftUI path

`swiftdrawcli` draws straight into a bitmap. `SVGView`, `GraphicsContext.draw(_:in:)` and generated SwiftUI code draw in a SwiftUI `Canvas`, which differs: SwiftUI applies the filters it has an equivalent of (unless `SVG.Options.softwareFilters`), and the canvas's `CGContext` is not a bitmap (it interpolates gradient colours premultiplied by their alpha, for one). For a change that can affect it (`SVGView*.swift`, `CanvasPlan.swift`, filters, gradients), also run with `--canvas`:

```bash
Tools/swiftdraw-diff/.build/release/swiftdraw-diff compare --canvas --base main --resvg Samples.bundle
```

`--canvas` renders both revisions with `canvas-render` (`Tools/canvas-render`), an `SVGView` drawn by `ImageRenderer`, in place of `swiftdrawcli`; everything else is the same. `canvas-render` uses SwiftDraw's public API only and is built from this checkout against each revision, so a base from before it existed works. It does not cover generated SwiftUI code, which draws the same commands but drops the filters SwiftUI has no equivalent of.

To time the SwiftUI path, `canvas-render --benchmark` prints the time and CPU time of a first draw, a redraw and a draw at a new size, and the peak memory, for each file:

```bash
swift build -c release -q --package-path Tools/canvas-render
```

```bash
Tools/canvas-render/.build/release/canvas-render --benchmark Samples.bundle/snake.svg Samples.bundle/monkey.svg --size 512x512
```

Add `--software-filters` for SwiftDraw's own filters. `SVGView` draws those in the background and keeps the results, so its frames stay cheap while the work shows only as CPU time and memory; add `--color-mode nonLinear` to draw with `GraphicsContext.draw(_:in:)`, which evaluates them on every draw. To compare with another revision, build against it: `SWIFTDRAW_PATH=<checkout> swift build -c release --package-path Tools/canvas-render --scratch-path <dir>`.

A directory is searched recursively, and each file is named by its path inside it (`text/text-anchor/simple-case`), as are its outputs. So the whole [resvg test suite](https://github.com/linebender/resvg/tree/main/crates/resvg/tests/tests) is one run: `swiftdraw-diff <resvg>/crates/resvg/tests/tests --resvg`. To score against the suite's own PNGs instead, pass `--resvg-png sibling --scale 2` (they are 300×300, and WebKit sizes the 200×200 viewBox-only tests at 150×150 points). Add `--resvg` as well (recommended): the resvg CLI then renders the files whose PNG is missing or a different size, and every file containing `<text>`. The suite's PNGs were drawn with its own Noto fonts, while the CLI is given SwiftDraw's fallback fonts and a 16px default size. With `--resvg-png` alone, text is compared against those PNGs and the summary says so. Each file's resvg source is shown in the summary (`resvg CLI`) and recorded as `resvgSource` (`png` or `cli`) in `scores.json` and `compare.json`.

### Reading the result

- Exit code `1` means at least one file **regressed**: it moved further from a reference by more than `--tolerance` percentage points (default 0.5) without moving closer to the other, or it stopped rendering. Exit `0` means no regressions; `2` means the tool failed.
- The summary lists **Regressed**, **Mixed**, **Improved**, **No second reference** and **Changed** files. Each shows `base% → head%` and the change against WebKit and, with `--resvg`, against resvg. Unchanged files are only counted.
- **Mixed** means closer to one reference and further from the other, such as fixing something WebKit gets wrong. It does not fail the run; check those files by eye.
- **No second reference** means further from a reference while the other could not be used for that file (resvg failed, or its `--resvg-png` image is missing or the wrong size). Without it a fix for a WebKit bug looks like a regression, so it does not fail the run; check those files by eye.
- **Text is judged by resvg.** With `--resvg`, a file containing `<text>` is categorised by its resvg score alone, and where all three renderers differ its verdict is **SwiftDraw bug** rather than unclear. WebKit's `<img>` path shifts middle- and end-anchored text by a few units, while Chrome, resvg and SwiftDraw agree. Its WebKit score is still shown, marked `webkit*` in compare and `*` in report; `compare.json` and `scores.json` record `textReference` and, per file, `text` (and `judgedBy` in compare). Without resvg, text is judged by WebKit as before.
- With `--resvg`, each file also gets a verdict, shown as `base → head` when it changes. Two images count as the same below `--match` percent (default 1).
  - **pass**: SwiftDraw matches both references.
  - **pass, WebKit differs**: SwiftDraw matches resvg, and WebKit is the odd one out.
  - **pass, resvg differs**: SwiftDraw matches WebKit, and resvg is the odd one out. Often a feature that WebKit's `<img>` path and SwiftDraw both lack.
  - **SwiftDraw bug**: the references agree, and SwiftDraw matches neither. For text, also when all three differ.
  - **unclear**: all three differ (never for text).
  - compare also prints how many files have each verdict at base and at head.
- Judge by the change between base and head, not the absolute score. Many samples are already imperfect (e.g. `display`, `use`, `mask-composite`); a file staying at a high score is not a regression.
- Text is compared with WebKit's font smoothing off (`-webkit-font-smoothing: antialiased`), because SwiftDraw fills glyph outlines and macOS smoothing makes WebKit's glyphs heavier. Pass `--font-smoothing` to compare against WebKit's default, as browsers show it. Text samples still keep a few percent from glyph positioning; judge them by eye at `--scale 3`.
- A **Redrawn** list means WebKit first drew an image blank (a timing glitch under load) and it was scored from a later draw. That's informational. An image that stays blank after the retries is scored as blank, so a real blank render still shows up as a regression.
- Ignore `Warning: <…> is not supported` lines; they come from SwiftDraw's logging.

### Keeping it cheap

- Read the terminal summary first; it is usually enough.
- To see what changed, view only the PNGs for the files the summary lists, in `Tools/swiftdraw-diff/.build/compare/report/`. The renders are `base/<name>.png`, `head/<name>.png`, `webkit/<name>.png` and `resvg/<name>.png`, and the original is `svg/<name>.svg`. Diffs are in `diff/`: `<name>.change.png` shows base → head, and `<name>.webkit.png` and `<name>.resvg.png` show head against each reference.
- Read `compare.json` (or `scores.json` without `compare`) only if you need numbers the summary doesn't show.
- Don't pass `--html` and don't read `index.html`: it embeds every image (tens of MB) and is meant for people.

### Reviewing a pull request

Fetch it without checking it out, then compare from the merge-base so changes merged to `main` since the PR branched aren't reported against it:

```bash
git fetch origin main pull/123/head:pr/123
```

```bash
Tools/swiftdraw-diff/.build/release/swiftdraw-diff compare --base "$(git merge-base origin/main pr/123)" --head pr/123 --resvg Samples.bundle
```

If the PR adds samples, run it again on the PR's copy at `Tools/swiftdraw-diff/.build/compare/head-src/Samples.bundle`.

## Samples

When adding support for an SVG feature or fixing a rendering bug, add a small focused SVG to `Samples.bundle` that exercises it. That is what lets `swiftdraw-diff` catch future regressions.
