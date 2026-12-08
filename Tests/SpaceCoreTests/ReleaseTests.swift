import XCTest
import Foundation
@testable import SpaceCore
final class ReleaseTests: XCTestCase {
    func testNumericVersions() {
        XCTAssertTrue(ReleaseSupport.newer("v2.10.0",than:"2.9.9"))
        XCTAssertFalse(ReleaseSupport.newer("v2.1.0",than:"2.1.0"))
        XCTAssertFalse(ReleaseSupport.newer("v3.0.0-beta",than:"2.1.0"))
        XCTAssertNil(ReleaseSupport.version("2..1"))
    }
    func testRepositoryValidation() {
        XCTAssertEqual(ReleaseSupport.repository("sayedather/SpaceScope"),"sayedather/SpaceScope")
        XCTAssertNil(ReleaseSupport.repository("https://github.com/a/b"))
        XCTAssertNil(ReleaseSupport.repository("a/.."))
        XCTAssertNil(ReleaseSupport.repository("a/b?x=1"))
    }
    func testCSV() {
        XCTAssertEqual(ReleaseSupport.csv([["a,b","he said \"hi\"","=1+2"]]),"\"a,b\",\"he said \"\"hi\"\"\",\"'=1+2\"\r\n")
    }
    func testCleanupAccounting() throws {
        let records=[CleanupRecord(action:"cache",target:"/a",outcome:"Removed",estimatedBytes:123),CleanupRecord(action:"cache",target:"/b",outcome:"Trashed",estimatedBytes:456),CleanupRecord(action:"cache",target:"/c",outcome:"Failed",estimatedBytes:900)]
        let decoded=try JSONDecoder().decode([CleanupRecord].self,from:JSONEncoder().encode(records))
        XCTAssertEqual(CleanupRecord.estimated(decoded,outcome:"Removed"),123)
        XCTAssertEqual(CleanupRecord.estimated(decoded,outcome:"Trashed"),456)
    }
}
