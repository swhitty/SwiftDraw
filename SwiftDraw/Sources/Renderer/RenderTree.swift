//
//  RenderTree.swift
//  SwiftDraw
//
//  Distributed under the permissive zlib license
//  Get the latest version from here:
//
//  https://github.com/swhitty/SwiftDraw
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

import SwiftDrawDOM

/// A drawing as a tree of groups, which a renderer walks to draw it.
///
/// A group is a layer of the `LayerTree` with what it applies to its contents resolved for a renderer: a
/// transform, an opacity, a clip, a mask and a filter. A leaf holds the commands that draw one shape, image
/// or run of text, and sets all of the paint it draws with, so no leaf depends on one drawn before it and
/// any group can be drawn on its own.
///
/// The nodes are stored in the order they are drawn, each group followed by its descendants, so the tree is
/// walked with a loop and freed without recursion however deep it is. The index of a node identifies it.
/// The tree is not changed once it is built.
struct RenderTree<Types: RendererTypes>: @unchecked Sendable {

    private(set) var nodes = [Node]()

    /// Whether a `GraphicsContext` is to draw any filter of the tree.
    private(set) var hasCanvasFilters = false

    /// Whether one of them blurs a layer it stretches, which is right only along the axes of the canvas.
    private(set) var hasStretchedCanvasFilters = false

    enum Node {
        /// A group: its descendants are the nodes that follow it, up to `end`.
        case group(Group, end: Int)
        /// Commands that draw, within a graphics state they leave as they found it.
        case draw([RendererCommand<Types>])
    }

    struct Group {
        /// The transforms from the space of the contents to that of the parent, each `.concatenate`,
        /// `.translate`, `.scale` or `.rotate`, in the order they are applied.
        var transform = [RendererCommand<Types>]()
        /// The opacity the contents are composited with as a group; nil when 1.
        var opacity: Types.Float?
        var clip: Clip?
        /// What draws the mask of the contents, when they are masked.
        var mask: [RendererCommand<Types>]?
        /// The filter the contents are drawn through, before they are clipped, masked and composited.
        var filter: LayerTree.FilterLayer?
        /// What the `feImage` primitives of the filter draw.
        var filterImages = [FilterImage]()
        /// The filter as filters of a SwiftUI `GraphicsContext`, when one is to draw it.
        var canvasFilters: [CanvasFilter]?
        /// Whether a `GraphicsContext` is to draw the filter of this group or of one within it.
        var hasCanvasFilters = false
    }

    struct Clip {
        var path: Types.Path
        var rule: Types.FillRule
    }

    struct FilterImage {
        /// the index of the primitive within the filter
        var primitive: Int
        var contents: [RendererCommand<Types>]
    }
}

extension RenderTree {

    /// The number of filters a `GraphicsContext` is to draw.
    var canvasFilterCount: Int {
        nodes.reduce(0) {
            guard case .group(let group, _) = $1, group.canvasFilters != nil else { return $0 }
            return $0 + 1
        }
    }

    /// The nodes of a group and its descendants, or of a leaf.
    func subtree(at index: Int) -> Range<Int> {
        switch nodes[index] {
        case .group(_, let end): return index..<end
        case .draw: return index..<(index + 1)
        }
    }
}

extension RenderTree.Group {

    /// Whether the group changes the graphics state for its contents.
    var hasState: Bool {
        opacity != nil || !transform.isEmpty || clip != nil || mask != nil
    }

    /// Whether the group does anything to its contents.
    var isEmpty: Bool {
        !hasState && filter == nil
    }

    /// Whether no filter within the group can be drawn by a `GraphicsContext`: it is not given a mask,
    /// and a filter SwiftDraw draws is drawn by CoreGraphics with all the group contains.
    var blocksCanvasFilters: Bool {
        mask != nil || (filter != nil && canvasFilters == nil)
    }

    /// The commands that begin the group, up to its filter.
    func begin(_ body: (RendererCommand<Types>) -> Void) {
        if hasState {
            body(.pushState)
        }
        for command in transform {
            body(command)
        }
        if let opacity {
            body(.setAlpha(opacity))
            body(.pushTransparencyLayer)
        }
        if let clip {
            body(.setClip(path: clip.path, rule: clip.rule))
        }
        if let mask {
            body(.clipToMask(mask))
            // the contents are drawn into a layer within the mask's clip, so are masked as a group
            body(.pushTransparencyLayer)
        }
    }

    /// The commands that begin the filter of the group, which follow those of `begin`.
    func beginFilter(_ body: (RendererCommand<Types>) -> Void) {
        guard let filter else { return }
        body(.pushFilterLayer(filter))
        for image in filterImages {
            body(.filterImage(primitive: image.primitive, contents: image.contents))
        }
    }

    /// The commands that end the filter of the group, which those of `end` follow.
    func endFilter(_ body: (RendererCommand<Types>) -> Void) {
        if filter != nil {
            body(.popFilterLayer)
        }
    }

    /// The commands that end the group, after its filter.
    func end(_ body: (RendererCommand<Types>) -> Void) {
        if mask != nil {
            body(.popTransparencyLayer)
        }
        if opacity != nil {
            body(.popTransparencyLayer)
        }
        if hasState {
            body(.popState)
        }
    }
}

extension RenderTree {

    /// Calls `body` for each node of `range` in order: a leaf once, and a group before and after its
    /// descendants. `range` holds whole subtrees.
    ///
    /// - Parameter body: returns false for the beginning of a group to skip its descendants; its end is
    ///   still visited.
    func walk(_ range: Range<Int>, _ body: (Visit) -> Bool) {
        var open = [Int]()
        var index = range.lowerBound
        while true {
            while let last = open.last, case .group(let group, let end) = nodes[last], end <= index {
                open.removeLast()
                _ = body(.end(group, index: last))
            }
            guard index < range.upperBound else { break }
            switch nodes[index] {
            case .draw(let commands):
                _ = body(.draw(commands, index: index))
                index += 1
            case .group(let group, let end):
                open.append(index)
                index = body(.begin(group, index: index)) ? index + 1 : end
            }
        }
    }

    enum Visit {
        case begin(Group, index: Int)
        case draw([RendererCommand<Types>], index: Int)
        case end(Group, index: Int)
    }

    /// The commands a renderer performs to draw the nodes of `range`, which holds whole subtrees.
    func commands(in range: Range<Int>) -> [RendererCommand<Types>] {
        var commands = [RendererCommand<Types>]()
        walk(range) {
            switch $0 {
            case .begin(let group, _):
                group.begin { commands.append($0) }
                group.beginFilter { commands.append($0) }
            case .draw(let draw, _):
                commands.append(contentsOf: draw)
            case .end(let group, _):
                group.endFilter { commands.append($0) }
                group.end { commands.append($0) }
            }
            return true
        }
        return commands
    }

    /// The commands a renderer performs to draw the tree.
    var commands: [RendererCommand<Types>] {
        commands(in: nodes.indices)
    }
}

extension RenderTree {

    /// Builds a tree, a node at a time in the order they are drawn.
    struct Builder {
        private(set) var tree = RenderTree()
        // the indices of the groups begun and not ended
        private var open = [Int]()

        /// The number of groups begun and not ended.
        var depth: Int { open.count }

        mutating func draw(_ commands: [RendererCommand<Types>]) {
            guard !commands.isEmpty else { return }
            tree.nodes.append(.draw(commands))
        }

        mutating func beginGroup(_ group: Group) {
            if group.canvasFilters?.contains(where: { $0.stretch != nil }) == true {
                tree.hasStretchedCanvasFilters = true
            }
            open.append(tree.nodes.count)
            tree.nodes.append(.group(group, end: tree.nodes.count + 1))
        }

        mutating func endGroup() {
            guard let index = open.popLast(), case .group(let group, _) = tree.nodes[index] else { return }
            tree.nodes[index] = .group(group, end: tree.nodes.count)
            // a filter for a GraphicsContext is drawn within every group around it
            guard group.hasCanvasFilters else { return }
            tree.hasCanvasFilters = true
            if let parent = open.last, case .group(var outer, let end) = tree.nodes[parent] {
                outer.hasCanvasFilters = true
                tree.nodes[parent] = .group(outer, end: end)
            }
        }
    }
}

extension Renderer {

    /// Draws the tree.
    func perform(_ tree: RenderTree<Types>) {
        perform(tree, in: tree.nodes.indices)
    }

    /// Draws the nodes of `range`, which holds whole subtrees.
    func perform(_ tree: RenderTree<Types>, in range: Range<Int>) {
        tree.walk(range) {
            switch $0 {
            case .begin(let group, _):
                group.begin(perform)
                group.beginFilter(perform)
            case .draw(let commands, _):
                perform(commands)
            case .end(let group, _):
                group.endFilter(perform)
                group.end(perform)
            }
            return true
        }
    }
}

#if canImport(CoreGraphics)
import CoreGraphics

extension RenderTree<CGTypes>: Equatable {}
extension RenderTree<CGTypes>: Hashable {}
extension RenderTree<CGTypes>.Node: Equatable {}
extension RenderTree<CGTypes>.Node: Hashable {}
extension RenderTree<CGTypes>.Group: Equatable {}
extension RenderTree<CGTypes>.Group: Hashable {}
extension RenderTree<CGTypes>.Clip: Equatable {}
extension RenderTree<CGTypes>.Clip: Hashable {}
extension RenderTree<CGTypes>.FilterImage: Equatable {}
extension RenderTree<CGTypes>.FilterImage: Hashable {}
#endif
