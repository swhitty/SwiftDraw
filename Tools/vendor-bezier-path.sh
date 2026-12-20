#!/bin/bash
#
# Copies the subset of swift-bezier-path that SwiftDraw uses into BezierPath/Sources, as SwiftDrawBezierPath, and
# upstream's tests of it into BezierPath/Tests, as SwiftDrawBezierPathTests.
#
#   Tools/vendor-bezier-path.sh <swift-bezier-path checkout> [revision]
#
# Upstream needs Swift 6.4 and the 2026 OS releases. The copy builds with Swift 6.2 and later on every platform
# SwiftDraw supports, through the shims in BezierPath/Sources/Compatibility and the edits in
# BezierPath/vendor.patch. Each file is:
#
#   1. taken from the revision (default: main);
#   2. made `package` rather than `public`, so none of it is SwiftDraw's API (sources only);
#   3. given SwiftDraw's module name, with BezierKit cross-checks compiled only where BezierKit exists (tests only);
#   4. formatted with SwiftDraw's .swift-format;
#   5. patched with BezierPath/vendor.patch.
#
# PathOperations*.swift and Compatibility/ are SwiftDraw's own and are left alone. To change the patch, edit the
# vendored files, then write the new patch against a fresh copy:
#
#   Tools/vendor-bezier-path.sh <swift-bezier-path checkout> <revision> --diff > BezierPath/vendor.patch

set -euo pipefail

if [ $# -lt 1 ]; then
    echo "usage: $0 <swift-bezier-path checkout> [revision] [--diff]" >&2
    exit 2
fi

LIBRARY=$1
REVISION=${2:-main}
MODE=${3:-}
ROOT=$(cd "$(dirname "$0")/.." && pwd)
DEST="$ROOT/BezierPath"
PATCH="$ROOT/BezierPath/vendor.patch"

SOURCES=(
    AffineTransform.swift
    BezierCurve+Intersection.swift
    BezierCurve.swift
    BezierPath+Arc.swift
    BezierPath+Boolean.swift
    BezierPath+Bounds.swift
    BezierPath+ContourTree.swift
    BezierPath+Curves.swift
    BezierPath+Intersection.swift
    BezierPath+LineGraph.swift
    BezierPath+LineIntersection.swift
    BezierPath+Reorient.swift
    BezierPath+Stroke.swift
    BezierPath+Subpaths.swift
    BezierPath+Sweep.swift
    BezierPath+Winding.swift
    BezierPath.swift
    Point.swift
    Polynomial.swift
    RadixSort.swift
    Rect.swift
    SegmentContainer.swift
)

# The tests of those sources, and the support they share. Tests of what isn't copied (cutting, decorating, fitting,
# line and rect clipping, measuring, warping, Minkowski sums, the pathfinder) are left out.
TESTS=(
    ArcTests.swift
    BezierPathTests.swift
    BooleanTests.swift
    BoundsTests.swift
    ContourTreeTests.swift
    CurveOperationsTests.swift
    CurveTests.swift
    IntersectionTests.swift
    LineGraphTests.swift
    LineIntersectionTests.swift
    RadixSortTests.swift
    RectTests.swift
    ReorientSkiaTests.swift
    ReorientTests.swift
    ReorientWeightsTests.swift
    SVGPathParserTests.swift
    SegmentContainerTests.swift
    StrokeTests.swift
    SubpathTests.swift
    SweepTests.swift
    WindingTests.swift
    Support/PathFixture.swift
    Support/SVGDocument.swift
    Support/SVGOutput.swift
    Support/SVGPathParser.swift
    Support/TestGeometry.swift
)

# Upstream's CoreGraphics bridge, which the tests use to cross-check against CoreGraphics. It is copied into the tests'
# support, so the library itself never touches CoreGraphics.
TEST_SUPPORT_FROM_SOURCES=(
    BezierPath+CoreGraphics.swift
)

FILES=()
for file in "${SOURCES[@]}"; do FILES+=("Sources/$file"); done
for file in "${TESTS[@]}"; do FILES+=("Tests/$file"); done
for file in "${TEST_SUPPORT_FROM_SOURCES[@]}"; do FILES+=("Tests/Support/$file"); done

COMMIT=$(git -C "$LIBRARY" rev-parse --short "$REVISION^{commit}")
WORK=$(mktemp -d "${TMPDIR:-/tmp}/vendor-bezier-path.XXXXXX")
trap 'rm -r "$WORK"' EXIT
mkdir -p "$WORK/a/Sources" "$WORK/a/Tests/Support"

for file in "${FILES[@]}"; do
    upstream=$file
    for support in "${TEST_SUPPORT_FROM_SOURCES[@]}"; do
        [ "$file" = "Tests/Support/$support" ] && upstream="Sources/$support"
    done
    git -C "$LIBRARY" show "$COMMIT:$upstream" > "$WORK/a/$file"
done

# `public` declarations become `package`.
perl -pi -e '
    s/\bpublic (?=(extension|struct|enum|func|var|let|init|static|mutating|typealias|subscript|protocol|final|nonisolated|borrowing|consuming|indirect)\b)/package /g;
    s/^(\s*)public (?=\w)/$1package /;
' "$WORK"/a/Sources/*.swift

# Standard-library types' conformances can't inline a `package` type's members.
perl -0pi -e 's/^[ \t]*\@inlinable\n(?=[ \t]*package var segments:)//mg' "$WORK/a/Sources/SegmentContainer.swift"

# The tests import SwiftDraw's module, and cross-check against BezierKit only where it can be imported: SwiftDraw
# has no package dependencies. Module selectors (`BezierPath::`) need Swift 6.4; SwiftDraw's module has no type of
# the same name, so a plain qualified name does.
perl -pi -e '
    s/^(\@testable )?import BezierPath$/$1import SwiftDrawBezierPath/;
    s/\bBezierPath::/SwiftDrawBezierPath./g;
' "$WORK"/a/Tests/*.swift "$WORK"/a/Tests/Support/*.swift
for file in $(grep -l "BezierKit" "$WORK"/a/Tests/*.swift "$WORK"/a/Tests/Support/*.swift); do
    perl -pi -e 's/^(\s*)#if canImport\(CoreGraphics\)$/$1#if canImport(CoreGraphics) && canImport(BezierKit)/' "$file"
done

swift format format --in-place --configuration "$ROOT/.swift-format" "$WORK"/a/Sources/*.swift \
    "$WORK"/a/Tests/*.swift "$WORK"/a/Tests/Support/*.swift

if [ "$MODE" = "--diff" ]; then
    # The patch that turns a fresh copy into the files in BezierPath.
    for file in "${FILES[@]}"; do
        diff -u --label "a/$file" --label "b/$file" "$WORK/a/$file" "$DEST/$file" || true
    done
    exit 0
fi

if [ -s "$PATCH" ]; then
    (cd "$WORK/a" && patch --quiet -p1 --no-backup-if-mismatch < "$PATCH")
fi

mkdir -p "$DEST/Tests/Support"
for file in "${FILES[@]}"; do
    cp "$WORK/a/$file" "$DEST/$file"
done
echo "Vendored swift-bezier-path at $COMMIT"
