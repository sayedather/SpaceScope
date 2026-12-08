import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
public struct Tile: Identifiable { public let node: Node; public let rect: CGRect; public let depth: Int; public var id: String { node.id } }
public enum Treemap {
    // Squarified rectangles. Tiny items are represented by their parent background.
    public static func layout(_ root: Node, in bounds: CGRect, maxDepth: Int = 2, limit: Int = 500) -> [Tile] {
        var result: [Tile] = []
        func walk(_ parent: Node, _ rect: CGRect, _ depth: Int) {
            guard depth <= maxDepth, rect.width > 5, rect.height > 5, result.count < limit else { return }
            let nodes = parent.children.filter { $0.allocated > 0 }
            let total = Double(parent.allocated)
            guard total > 0, !nodes.isEmpty else { return }
            let factor = Double(rect.width * rect.height) / total
            var remaining = rect, row: [(Node, Double)] = [], sum = 0.0
            func worst(_ areas: [Double], _ side: Double) -> Double {
                guard let lo = areas.min(), let hi = areas.max(), lo > 0, side > 0 else { return .infinity }
                let s = areas.reduce(0,+), q = side*side
                return max(q*hi/(s*s), s*s/(q*lo))
            }
            func flush() {
                guard sum > 0, !row.isEmpty, remaining.width > 0, remaining.height > 0 else { row = []; sum = 0; return }
                let vertical = remaining.width >= remaining.height
                let side = Double(vertical ? remaining.height : remaining.width)
                let thickness = min(sum / side, Double(vertical ? remaining.width : remaining.height))
                var offset = 0.0
                for (node, area) in row {
                    let length = min(area / thickness, max(0, side-offset))
                    let r = vertical ? CGRect(x: remaining.minX, y: remaining.minY+offset, width: thickness, height: length) : CGRect(x: remaining.minX+offset, y: remaining.minY, width: length, height: thickness)
                    offset += length
                    guard r.width >= 3, r.height >= 3, result.count < limit else { continue }
                    result.append(Tile(node: node, rect: r, depth: depth))
                    if node.isDirectory { walk(node, r.insetBy(dx: 3, dy: 3), depth+1) }
                }
                if vertical { remaining.origin.x += thickness; remaining.size.width -= thickness } else { remaining.origin.y += thickness; remaining.size.height -= thickness }
                row = []; sum = 0
            }
            for node in nodes {
                if result.count >= limit { break }
                let area = Double(node.allocated)*factor, side = Double(min(remaining.width, remaining.height))
                if area < 4 { break }
                if !row.isEmpty && worst(row.map{$0.1}+[area],side) > worst(row.map{$0.1},side) { flush() }
                row.append((node,area)); sum += area
            }
            flush()
        }
        walk(root,bounds,1); return result
    }
}
