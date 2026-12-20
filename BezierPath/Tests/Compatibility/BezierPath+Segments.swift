//
//  BezierPath+Segments.swift
//  SwiftDraw
//
//  Test-only stand-ins for upstream's `BezierPath: Iterable`, which needs the OS releases of 2026 and is removed by
//  BezierPath/vendor.patch. The vendored tests iterate `segmentArray` rather than the path itself.
//

@testable import SwiftDrawBezierPath

extension BezierPath {

    /// The segments, copied into an `Array`.
    var segmentArray: [Segment] {
        let span = segments
        var array: [Segment] = []
        array.reserveCapacity(span.count)
        for i in span.indices {
            array.append(span[i])
        }
        return array
    }

    var underestimatedCount: Int { count }
}
