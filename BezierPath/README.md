# SwiftDrawBezierPath

Pure-Swift arcs, stroke outlines, boolean operations, hit testing and winding for SwiftDraw, vendored from
[swift-bezier-path](https://github.com/swhitty/BezierPath) at `2bb5785` on `main` ("Bring back the CoreGraphics
conversion table").

Only the files these operations need are copied: `BezierPath`, its arcs, curves, bounds, intersections, winding,
contour nesting, reorientation, stroking, booleans and measuring, with the line graph, sweep and radix sort they use,
`SegmentContainer`, which lets them read any container of segments, and the CoreGraphics conversions, which compile
only where CoreGraphics exists. Warps, fitting, dashing, clipping and the rest are left out, and so is `LibmShim.swift`, which only bare-metal Embedded Swift needs (and which would need
the `Extern` feature).

Upstream's tests of those files are copied into `Tests` and run as `SwiftDrawBezierPathTests`, with the SVG
fixtures and pictures they share. Their pictures are written to `BezierPath/TestOutput`, which git ignores. Tests of
what isn't copied are left out.

`Tools/vendor-bezier-path.sh` makes the copies:

```bash
Tools/vendor-bezier-path.sh <swift-bezier-path checkout> [revision]
```

They keep upstream's headers and differ from upstream only in that:

- `public` is `package` in the sources, so nothing here is part of SwiftDraw's API.
- The tests import `SwiftDrawBezierPath`, name it in place of the `BezierPath::` module selector (Swift 6.4 only),
  and their cross-checks against BezierKit compile only where it can be
  imported, which in SwiftDraw is nowhere: SwiftDraw has no package dependencies. Their cross-checks against
  CoreGraphics still run on Apple platforms.
- `@inlinable` is dropped from the `SegmentContainer` conformances of standard-library types, which can't inline a
  `package` type's members.
- `swift format` has been run on them.
- `vendor.patch` is applied: about 35 lines added and 100 removed in the sources, and 30 added and 60 removed in the
  tests, so they build with Swift 6.2
  and later on every platform SwiftDraw supports, where upstream needs Swift 6.4 and the OS releases of 2026.
  - `InlineArray<n, Element>` becomes `FixedArray<Element>`, given its count when it is made: an `InlineArray`'s count
    is a generic value, which needs macOS 26 on every compiler. `SmallParameters`, which holds one, is no longer
    `BitwiseCopyable`, and `InlineArray` no longer conforms to `SegmentContainer`.
  - `for segment in span` loops over a `Span`'s indices instead, as iterating a `Span` needs Swift 6.4 and macOS 27.
  - `BezierPath` no longer conforms to `Iterable` (Swift 6.4 and macOS 27), and keeps its `==` without conforming to
    `Equatable`, which only copyable types can before Swift 6.4. The tests loop over `segmentArray` instead, a copy
    of the segments from `Tests/Compatibility`.
  - `PathMeasure` loses trimming (`trimmed(fromDistance:toDistance:)` and `trimmed(from:to:)`), which needs the
    cutting code that isn't copied.
  - Tests of what isn't copied (`InlineArray`'s conformance, dashing, trimming, rounding corners and `PathProjector`)
    are removed. `IntersectionTests` guards its BezierKit checks as above, and `StrokeTests` and `WindingTests` guard
    their CoreGraphics checks with `canImport(CoreGraphics)`, so the tests also run on Linux, Windows and Android.

To change the patch, edit the copies, then write it again:

```bash
Tools/vendor-bezier-path.sh <swift-bezier-path checkout> <revision> --diff > BezierPath/vendor.patch
```

`Compatibility/` is SwiftDraw's own and stands in for the rest under the standard library's names, so the copies use
them unchanged. Each favours clarity over speed:

- `UniqueArray`, a growable array of possibly noncopyable elements on an `UnsafeMutablePointer`. Its elements are read
  through its own subscript, never through a `Span`, which Swift 6.2 can't compile for noncopyable elements.
- `span` and `mutableSpan` on `Array`, `ContiguousArray` and `ArraySlice`, which need macOS 26. `Span` and
  `MutableSpan` themselves are available everywhere.
- `FixedArray`, an `Array` of a fixed count.

`PathOperations.swift` is SwiftDraw's own facade, with `BezierPath` behind every operation:

- `strokeOutline(of:style:accuracy:)`, `normalized(_:fillRule:)`, `union`, `intersection` and `contains`.
- `arc(from:to:radii:rotation:largeArc:sweep:)` draws SVG's `A` command: one cubic per quarter turn (within 1%),
  ending exactly on the end point, with a line for a zero radius.
- `signedArea(of:)` gives the area a path encloses, by which way it winds.
- `reorientation(of:fillRule:)` turns an even-odd path into a nonzero one by reversing subpaths, and redraws the
  outline only where subpaths cross in a way reversing can't fix.
- `reorientation(ofWeights:fillRule:)` does the same for the weights of one symbol together, so the same subpaths are
  reversed at every weight and they still interpolate.

SwiftDraw converts `LayerTree.Path` to and from its `PathSegment`s in `LayerTree.Path+PathOperations.swift`.
