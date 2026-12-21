# Vendored swift-woff2

`WOFF/Sources` is a copy of [swift-woff2](https://github.com/swhitty/swift-woff2) at commit
[`ee70a80cf36118cadcec79d8be5f8cd80adf4631`](https://github.com/swhitty/swift-woff2/commit/ee70a80cf36118cadcec79d8be5f8cd80adf4631),
built as SwiftDraw's `SwiftDrawWOFF` target. It is not in SwiftDraw's products, and nothing in it is `public`.
The target enables the experimental `Lifetimes` feature in `Package.swift`, as swift-woff2's does, because its font
reader (`SFNTReader`) is a non-escapable `Span`.

## Files

| swift-woff2 | SwiftDraw |
| --- | --- |
| `Sources/WOFF/*.swift` | `WOFF/Sources/*.swift` |
| `Sources/FontFace/*.swift` | `WOFF/Sources/FontFace/*.swift` |
| `Sources/FontCache.swift` | `WOFF/Sources/FontCache.swift` |

Left out:

- `Sources/Font+Loading.swift`, `Sources/UIFont+Loading.swift` and `Sources/NSFont+Loading.swift`
- `Sources/CZlib` and `Sources/CBrotli`, the Linux system-library targets for zlib and Brotli. SwiftDraw adds no
  system dependency: WOFF and WOFF2 decoding is only for platforms with Compression.

## Local changes

1. Every `public` declaration is `package`, including `public import Foundation` → `package import Foundation`.
   After copying, the rewrite is:

   ```bash
   sed -i '' -E 's/^([[:space:]]*)public /\1package /' WOFF/Sources/*.swift WOFF/Sources/FontFace/*.swift
   ```

   `FontCache.swift` has no `public` declarations upstream; change 5 makes it `package`.

2. `Data+Zlib.swift` and `Data+Brotli.swift`: each `os(Linux)` condition also requires the system library, so that
   without the `CZlib` and `CBrotli` targets those paths compile out and decompression throws, as on other platforms
   without Compression:
   - `#elseif os(Linux)` → `#elseif os(Linux) && canImport(CZlib)` (`canImport(CBrotli)` in `Data+Brotli.swift`),
     both for the import and in `decompressZlib`/`decompressBrotli`
   - `#if os(Linux) && !canImport(Compression)` → `#if os(Linux) && canImport(CZlib) && !canImport(Compression)`
     (`canImport(CBrotli)` in `Data+Brotli.swift`)

   On Apple platforms nothing changes. Elsewhere `WOFF` and `WOFF2` still compile and `FontCache` decodes through
   them, so a WOFF font whose tables are all stored uncompressed decodes, while any other WOFF or WOFF2 font throws
   and is skipped.

3. `FontFace/FontFace.swift`, the initializers that went through `FontCache.shared`:
   - `init(data:)` calls `try self.init(sfnt: Self.decodeSFNT(data))`, uncached.
   - `init(contentsOf:)` reads the file with `Data(contentsOf: url, options: .mappedIfSafe)` (throwing
     `.resourceNotFound(url.lastPathComponent)` when it can't), then calls `init(sfnt:)` the same way, uncached.
   - `init(filename:in:)` is removed.
   - The doc comments' sentences about caching and sharing with SwiftUI, UIKit and AppKit are removed.

4. Glyph outlines are compiled only where there is no CoreText, by `#if !canImport(CoreText)` … `#endif` around:
   - `FontFace/GlyphOutline.swift`, the whole file, between its license header and its code
   - `FontFace/FontFace+glyf.swift`, every member of its extension after `TrueTypeOutlines`, which stays so that
     `outlineFormat` still reports `.trueType`
   - `FontFace/FontFace.swift`, `outline(of:)` and its doc comment

   SwiftDraw only outlines glyphs where CoreText can't, and Swift's metadata keeps unused code in Apple binaries even
   with `-dead_strip`. The rest of `FontFace` (metrics, names, `cmap`, advances, `layout`) is compiled everywhere.

5. `FontCache.swift`, which SwiftDraw uses for its load and decode stage only:
   - `FontCache`, `Key`, `shared`, `budget`, `init(budget:)`, `face(for:)`, `contains(_:)` and `Key.resource(_:in:)`
     are `package`, with `package import Foundation`, since SwiftDraw calls them.
   - `NSLock` with `@unchecked Sendable` is a `Mutex` holding the entries, size and clock in a `State` struct, and
     `FontCache` is plain `Sendable`, as SwiftDraw's AGENTS.md requires. It is SwiftDraw's `Mutex`
     (`DOM/Sources/Mutex.swift`, so `SwiftDrawWOFF` depends on `SwiftDrawDOM` and the file imports it), which
     backports `Synchronization.Mutex` on Darwin; on Linux the file imports `Synchronization`.
     swift-woff2 can adopt `Mutex` once it requires Swift 6.5, where `Synchronization.Mutex` back-deploys, and this
     edit then goes away on re-sync.
   - Stage 2, registering fonts with CoreText (`registeredPostScriptName(for:)`, `register(_:)`, `isAvailable(_:)`,
     `registration(_:)`, `isRegistered(_:)`, `Registration` and the registration lock), is removed: SwiftDraw never
     registers fonts for the process. In its place, `graphicsFont(for:)` makes a `CGFont` from the decoded bytes the
     first time one is asked for and keeps it on the entry, `#if canImport(CoreGraphics)`. This could also go
     upstream, alongside registration.
   - `sfnt(for:)` returns the decoded TrueType or OpenType bytes of a font.
   - The type's doc comment describes the two stages SwiftDraw has.

   `FontFace`'s own initializers stay uncached (change 3): SwiftDraw goes through `FontCache.shared` where it wants
   the cache.

6. `FontFace/FontFace.swift` reads the style of a font without an `OS/2` table, such as macOS's Courier, from `head`'s
   macStyle, as it already did for italic: `weight` is 700 when it is marked bold. `width` is added, from `OS/2`
   usWidthClass or macStyle. Both could go upstream.

Every other line is as upstream has it. SwiftDraw's `.swift-format` is the same as swift-woff2's, and `swift format`
changes nothing in the copied files.

## Tests

swift-woff2's `Tests/FontFace/*.swift` are copied to `SwiftDraw/Tests/WOFF/FontFace`, using the same fixtures in
`SwiftDraw/Tests/Test.bundle`. Their local changes:

1. `@testable import WOFF2` → `@testable import SwiftDrawWOFF`.
2. In `FontFaceTests.swift`, `TrueType fonts report TrueType outlines` (its arguments include a WOFF2 file),
   `reads WOFF and WOFF2` and `WOFF2 reads the same glyphs as its TTF` are wrapped in `#if canImport(Compression)`,
   since SwiftDraw decodes WOFF and WOFF2 only there.
3. Whatever reads outlines is wrapped in `#if !canImport(CoreText)`, like the code it tests (change 4): in
   `FontFaceTests.swift` the outline tests, the `#expect` lines that compare outlines, and the `Bounds`,
   `outline(for:)` and `GlyphOutline` helpers; in `FontFaceMalformedTests.swift` the outline reads and the
   `reads a hand-built square` and `composite glyph that repeats itself stops` tests. Everything else runs on every
   platform.
4. `FontFaceCoreTextTests.swift`: `outline matches CoreText` and its `glyphs` arguments are removed, since outlines
   are not compiled where CoreText is. swift-woff2's copy of that test checks every glyph against CoreText.

`SwiftDraw/Tests/WOFF/FontFaceContentsOfTests.swift` is SwiftDraw's own, and tests the uncached
`init(contentsOf:)` (change 3 above), and `FontFaceStyleTests.swift` the weight, width and slant (change 6).

## Re-syncing

1. Delete the copied files (everything in `WOFF/Sources`), and copy the files above from the
   new swift-woff2 commit.
2. Apply the `public` → `package` rewrite (change 1) and re-apply changes 2 to 6.
3. Copy `Tests/FontFace/*.swift` to `SwiftDraw/Tests/WOFF/FontFace` and re-apply the test changes.
4. Check that the only differences from upstream are these changes, then update the commit at the top of this file.
5. `swift test` on macOS and `./container-run-tests.sh` on Linux, and `swiftdraw-diff compare` for the WOFF samples.
