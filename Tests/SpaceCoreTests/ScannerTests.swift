import XCTest
import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif
@testable import SpaceCore
final class ScannerTests: XCTestCase {
    func testScanAndDeduplication() throws {
        let fm = FileManager.default, root = fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try fm.createDirectory(at:root,withIntermediateDirectories:true); defer { try? fm.removeItem(at:root) }
        let a = root.appendingPathComponent("a"), b = root.appendingPathComponent("b"), sub = root.appendingPathComponent("sub")
        try Data(repeating:7,count:32768).write(to:a); try fm.linkItem(at:a,to:b)
        try fm.createDirectory(at:sub,withIntermediateDirectories:true); try Data(repeating:9,count:65536).write(to:sub.appendingPathComponent("large"))
        try fm.createSymbolicLink(at:sub.appendingPathComponent("loop"),withDestinationURL:root)
        let result = try Scanner().scan(root)
        XCTAssertEqual(result.root.logical,98304); XCTAssertEqual(result.skipped,2); XCTAssertEqual(result.largest.count,2); XCTAssertEqual(result.largest.first?.name,"large")
        XCTAssertEqual(result.root.children.count,2)
    }
    func testTreemapBounds() {
        let root = URL(fileURLWithPath:"/demo"), sizes:[Int64] = [50,30,15,5]
        let children = sizes.enumerated().map { i,n in Node(url:root.appendingPathComponent("\(i)"),isDirectory:false,allocated:n,logical:n) }
        let node = Node(url:root,isDirectory:true,allocated:100,logical:100,children:children)
        let bounds = CGRect(x:0,y:0,width:1000,height:500), tiles = Treemap.layout(node,in:bounds)
        XCTAssertEqual(tiles.count,4)
        for t in tiles { XCTAssertTrue(bounds.insetBy(dx:-0.001,dy:-0.001).contains(t.rect)); XCTAssertEqual(t.rect.width*t.rect.height,Double(t.node.allocated)*5000,accuracy:0.01) }
        for i in tiles.indices { for j in tiles.indices where j > i { let overlap = tiles[i].rect.intersection(tiles[j].rect); XCTAssertTrue(overlap.isNull || overlap.width*overlap.height < 0.001) } }
    }
}
