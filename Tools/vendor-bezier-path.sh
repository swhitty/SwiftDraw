#!/bin/bash
#
# Copies the subset of swift-bezier-path that SwiftDraw uses into BezierPath/Sources, as SwiftDrawBezierPath.
#
#   Tools/vendor-bezier-path.sh <swift-bezier-path checkout> [revision]
#
# Upstream needs Swift 6.4 and the 2026 OS releases. The copy builds with Swift 6.2 and later on every platform
# SwiftDraw supports, through the shims in BezierPath/Sources/Compatibility and the edits in
# BezierPath/vendor.patch. Each file is:
#
#   1. taken from the revision (default: main);
#   2. made `package` rather than `public`, so none of it is SwiftDraw's API;
#   3. formatted with SwiftDraw's .swift-format;
#   4. patched with BezierPath/vendor.patch.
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
DEST="$ROOT/BezierPath/Sources"
PATCH="$ROOT/BezierPath/vendor.patch"

FILES=(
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

COMMIT=$(git -C "$LIBRARY" rev-parse --short "$REVISION^{commit}")
WORK=$(mktemp -d "${TMPDIR:-/tmp}/vendor-bezier-path.XXXXXX")
trap 'rm -r "$WORK"' EXIT
mkdir "$WORK/a"

for file in "${FILES[@]}"; do
    git -C "$LIBRARY" show "$COMMIT:Sources/$file" > "$WORK/a/$file"
done

# `public` declarations become `package`.
perl -pi -e '
    s/\bpublic (?=(extension|struct|enum|func|var|let|init|static|mutating|typealias|subscript|protocol|final|nonisolated|borrowing|consuming|indirect)\b)/package /g;
    s/^(\s*)public (?=\w)/$1package /;
' "$WORK"/a/*.swift

# Standard-library types' conformances can't inline a `package` type's members.
perl -0pi -e 's/^[ \t]*\@inlinable\n(?=[ \t]*package var segments:)//mg' "$WORK/a/SegmentContainer.swift"

swift format format --in-place --configuration "$ROOT/.swift-format" "$WORK"/a/*.swift

if [ "$MODE" = "--diff" ]; then
    # The patch that turns a fresh copy into the files in BezierPath/Sources.
    for file in "${FILES[@]}"; do
        diff -u --label "a/$file" --label "b/$file" "$WORK/a/$file" "$DEST/$file" || true
    done
    exit 0
fi

if [ -s "$PATCH" ]; then
    (cd "$WORK/a" && patch --quiet -p1 --no-backup-if-mismatch < "$PATCH")
fi

for file in "${FILES[@]}"; do
    cp "$WORK/a/$file" "$DEST/$file"
done
echo "Vendored swift-bezier-path at $COMMIT"
