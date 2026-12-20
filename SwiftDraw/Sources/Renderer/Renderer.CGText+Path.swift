//
//  Renderer.CGText+Path.swift
//  SwiftDraw
//
//  Created by swhitty1 on 28/6/21.
//  Copyright © 2021 WhileLoop Pty Ltd. All rights reserved.
//

import SwiftDrawBezierPath
import Foundation

extension CGTextRenderer {

    /// One path for the shapes: several are added to one path, as `CGProvider.createPath(from:)` does.
    func createOrGetPath(_ path: [LayerTree.Shape]) -> String {
        if path.count == 1 {
            return createOrGetPath(renderPath(from: path[0]))
        }
        let subPaths = path.map { createOrGetPath(renderPath(from: $0)) }
        // a placeholder no sub path can be named
        let code = ["let combinedPath = CGMutablePath()"] + subPaths.map { "combinedPath.addPath(\($0))" }
        return createOrGetPath(code.joined(separator: "\n"), placeholder: "combinedPath")
    }

    func getSimpleRect(from path: [LayerTree.Shape]) -> String? {
        guard
            path.count == 1,
            case let .rect(rect, radii) = path[0],
            radii == .zero
        else {
            return nil
        }

        return renderRect(from: rect)
    }

    func getSimpleEllipse(from path: [LayerTree.Shape]) -> String? {
        guard
            path.count == 1,
            case let .ellipse(rect) = path[0]
        else {
            return nil
        }

        return renderRect(from: rect)
    }

    func getSimpleLine(from path: [LayerTree.Shape]) -> [LayerTree.Point]? {
        guard
            path.count == 1,
            case let .line(points) = path[0]
        else {
            return nil
        }

        return points
    }

    func renderPath(from shape: LayerTree.Shape) -> String {
        switch shape {
        case .line(let points):
            return renderLinePath(between: points)

        case .rect(let frame, let radii):
            return renderRectPath(frame: frame, radii: radii)

        case .ellipse(let frame):
            return renderEllipsePath(frame: frame)

        case .path(let path):
            return renderPath(from: path)

        case .polygon(let points):
            return renderPolygonPath(between: points)
        }
    }

    func renderFloat(from float: LayerTree.Float) -> LayerTree.Float {
        return float
    }

    private func renderPoint(from point: LayerTree.Point) -> String {
        let x = formatter.format(point.x)
        let y = formatter.format(point.y)
        return "CGPoint(x: \(x), y: \(y))"
    }

    private func renderSize(from size: LayerTree.Size) -> String {
        let width = formatter.format(size.width)
        let height = formatter.format(size.height)
        return "CGSize(width: \(width), height: \(height))"
    }

    private func renderRect(from rect: LayerTree.Rect) -> String {
        let x = formatter.format(rect.x)
        let y = formatter.format(rect.y)
        let width = formatter.format(rect.width)
        let height = formatter.format(rect.height)
        return "CGRect(x: \(x), y: \(y), width: \(width), height: \(height))"
    }

    func renderLinePath(between points: [LayerTree.Point]) -> String {
        """
        let path1 = CGMutablePath()
        path1.addLines(between: [
        \(points, indent: 2)
        ])
        """
    }

    func renderRectPath(frame: LayerTree.Rect, radii: LayerTree.Size) -> String {
        """
        let path1 = CGPath(
          roundedRect: \(renderRect(from: frame)),
          cornerWidth: \(renderFloat(from: radii.width)),
          cornerHeight: \(renderFloat(from: radii.height)),
          transform: nil
        )
        """
    }

    func renderPolygonPath(between points: [LayerTree.Point]) -> String {
        var lines: [String] = ["let path1 = CGMutablePath()"]
        lines.append("path1.addLines(between: [")
        for p in points {
            lines.append("  \(renderPoint(from: p)),")
        }
        lines.append("])")
        lines.append("path1.closeSubpath()")
        return lines.joined(separator: "\n")
    }

    func renderEllipsePath(frame: LayerTree.Rect) -> String {
        """
        let path1 = CGPath(
          ellipseIn: \(renderRect(from: frame)),
          transform: nil
        )
        """
    }

    func renderPath(from path: LayerTree.Path) -> String {
        Self.renderPath(from: path, formatter: formatter)
    }

    static func renderPath(from path: LayerTree.Path, formatter: CoordinateFormatter) -> String {
        func renderPoint(from point: LayerTree.Point) -> String {
            let x = formatter.format(point.x)
            let y = formatter.format(point.y)
            return "CGPoint(x: \(x), y: \(y))"
        }

        var lines: [String] = ["let path1 = CGMutablePath()"]
        for s in path.segments {
            switch s {
            case .move(let p):
                lines.append("path1.move(to: \(renderPoint(from: p)))")
            case .line(let p):
                lines.append("path1.addLine(to: \(renderPoint(from: p)))")
            case .quadCurve(let p, let cp):
                lines.append(
                    """
                    path1.addQuadCurve(to: \(renderPoint(from: p)),
                                       control: \(renderPoint(from: cp)))
                    """
                )
            case .curve(let p, let cp1, let cp2):
                lines.append(
                    """
                    path1.addCurve(to: \(renderPoint(from: p)),
                                   control1: \(renderPoint(from: cp1)),
                                   control2: \(renderPoint(from: cp2)))
                    """
                )
            case .close:
                lines.append("path1.closeSubpath()")
            }
        }
        return lines.joined(separator: "\n")
    }
}
