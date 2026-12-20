//
//  BezierPath+CoreGraphics.swift
//  swift-bezier-path
//
//  Created by Simon Whitty on 17/2/24.
//  Copyright 2024 Simon Whitty
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/swift-bezier-path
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

#if canImport(CoreGraphics)
package import CoreGraphics

package extension BezierPath {

    /// The path's segments, read from a CGPath. Quadratic curves stay
    /// quadratic: `elevatingQuadCurves()` turns them into cubics.
    init(_ cgPath: CGPath) {
        // Gathered in an array: appending to the noncopyable path from
        // inside the block trips a Swift 6.4 compiler bug.
        var segments: [Segment] = []
        unsafe cgPath.applyWithBlock { element in
            let points = unsafe element.pointee.points
            switch unsafe element.pointee.type {
            case .moveToPoint:
                segments.append(.move(to: Point(unsafe points[0])))
            case .addLineToPoint:
                segments.append(.line(to: Point(unsafe points[0])))
            case .addQuadCurveToPoint:
                segments.append(.quadCurve(to: Point(unsafe points[1]), control: Point(unsafe points[0])))
            case .addCurveToPoint:
                segments.append(
                    .curve(
                        to: Point(unsafe points[2]),
                        control1: Point(unsafe points[0]),
                        control2: Point(unsafe points[1])
                    )
                )
            case .closeSubpath:
                segments.append(.close)
            @unknown default:
                break
            }
        }
        self.init(segments: segments)
    }
}

package extension SegmentContainer where Self: ~Copyable {

    /// The segments as a CGPath.
    var cgPath: CGPath {
        let path = CGMutablePath()
        let span = segments
        for i in span.indices {
            let segment = span[i]
            switch segment {
            case let .move(to: p):
                path.move(to: p.cgPoint)
            case let .line(to: p):
                path.addLine(to: p.cgPoint)
            case let .quadCurve(to: p, control: c):
                path.addQuadCurve(to: p.cgPoint, control: c.cgPoint)
            case let .curve(to: p, control1: cp1, control2: cp2):
                path.addCurve(to: p.cgPoint, control1: cp1.cgPoint, control2: cp2.cgPoint)
            case .close:
                path.closeSubpath()
            }
        }
        return path.copy()!
    }
}

package extension CGPathFillRule {

    /// CoreGraphics' rule for nonZero and evenOdd; it has none for
    /// positive or negative.
    init?(_ rule: BezierPath.FillRule) {
        switch rule {
        case .nonZero: self = .winding
        case .evenOdd: self = .evenOdd
        case .positive, .negative: return nil
        }
    }
}

package extension BezierPath.FillRule {

    /// The rule for CoreGraphics' winding (nonZero) or evenOdd fill.
    init(_ rule: CGPathFillRule) {
        switch rule {
        case .winding: self = .nonZero
        case .evenOdd: self = .evenOdd
        @unknown default: self = .nonZero
        }
    }
}

package extension BezierPath.LineCap {

    init(_ cap: CGLineCap) {
        switch cap {
        case .butt: self = .butt
        case .round: self = .round
        case .square: self = .square
        @unknown default: self = .butt
        }
    }
}

package extension CGLineCap {

    init(_ cap: BezierPath.LineCap) {
        switch cap {
        case .butt: self = .butt
        case .round: self = .round
        case .square: self = .square
        }
    }
}

package extension BezierPath.LineJoin {

    init(_ join: CGLineJoin) {
        switch join {
        case .miter: self = .miter
        case .round: self = .round
        case .bevel: self = .bevel
        @unknown default: self = .miter
        }
    }
}

package extension CGLineJoin {

    init(_ join: BezierPath.LineJoin) {
        switch join {
        case .miter: self = .miter
        case .round: self = .round
        case .bevel: self = .bevel
        }
    }
}

package extension Point {

    init(_ point: CGPoint) {
        self.init(x: Double(point.x), y: Double(point.y))
    }

    var cgPoint: CGPoint {
        CGPoint(x: CGFloat(x), y: CGFloat(y))
    }
}

package extension Rect {

    /// The rect between a CGRect's edges, so one with a negative width or
    /// height comes out standardized. `CGRect.null` has infinite edges:
    /// check `isNull` first.
    init(_ rect: CGRect) {
        self.init(
            min: Point(x: Double(rect.minX), y: Double(rect.minY)),
            max: Point(x: Double(rect.maxX), y: Double(rect.maxY))
        )
    }

    var cgRect: CGRect {
        CGRect(x: CGFloat(min.x), y: CGFloat(min.y), width: CGFloat(max.x - min.x), height: CGFloat(max.y - min.y))
    }
}

package extension AffineTransform {

    init(_ transform: CGAffineTransform) {
        self.init(
            a: Double(transform.a),
            b: Double(transform.b),
            c: Double(transform.c),
            d: Double(transform.d),
            tx: Double(transform.tx),
            ty: Double(transform.ty)
        )
    }

    var cgAffineTransform: CGAffineTransform {
        CGAffineTransform(
            a: CGFloat(a),
            b: CGFloat(b),
            c: CGFloat(c),
            d: CGFloat(d),
            tx: CGFloat(tx),
            ty: CGFloat(ty)
        )
    }
}

#endif
