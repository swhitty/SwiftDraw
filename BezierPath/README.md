# SwiftDrawBezierPath

Pure-Swift arcs, stroke outlines, boolean operations, hit testing and winding for SwiftDraw, vendored from
[swift-bezier-path](https://github.com/swhitty/BezierPath) at `7d64820` on `main` ("Give every Swift file the zlib
header").

Only the files these operations need are copied: `BezierPath`, its arcs, curves, bounds, intersections, winding,
contour nesting, reorientation, stroking and booleans, with the line graph, sweep and radix sort they use, and
`SegmentContainer`, which lets them read any container of segments. Warps, fitting, dashing, measuring, clipping and
the rest are left out, and so is `LibmShim.swift`, which only bare-metal Embedded Swift needs (and which would need
the `Extern` feature).

`Tools/vendor-bezier-path.sh` makes the copies:

```bash
Tools/vendor-bezier-path.sh <swift-bezier-path checkout> [revision]
```

They keep upstream's headers and differ from upstream only in that:

- `public` is `package`, so nothing here is part of SwiftDraw's API.
- `@inlinable` is dropped from the `SegmentContainer` conformances of standard-library types, which can't inline a
  `package` type's members.
- `swift format` has been run on them.
- `vendor.patch` is applied: about 30 lines, so they build with Swift 6.2 and later on every platform SwiftDraw
  supports, where upstream needs Swift 6.4 and the OS releases of 2026.
  - `InlineArray<n, Element>` becomes `FixedArray<Element>`, given its count when it is made: an `InlineArray`'s count
    is a generic value, which needs macOS 26 on every compiler. `SmallParameters`, which holds one, is no longer
    `BitwiseCopyable`, and `InlineArray` no longer conforms to `SegmentContainer`.
  - `for segment in span` loops over a `Span`'s indices instead, as iterating a `Span` needs Swift 6.4 and macOS 27.
  - `BezierPath` no longer conforms to `Iterable` (Swift 6.4 and macOS 27), and keeps its `==` without conforming to
    `Equatable`, which only copyable types can before Swift 6.4.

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
