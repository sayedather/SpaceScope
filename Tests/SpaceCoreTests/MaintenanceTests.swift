import Foundation
import XCTest
@testable import SpaceCore

final class MaintenanceTests:XCTestCase {
    func fixture(_ body:(URL)throws->Void)throws {
        let root=FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true); defer {try? FileManager.default.removeItem(at:root)};try body(root)
    }
    func dir(_ root:URL,_ path:String)throws->URL {let u=root.appendingPathComponent(path);try FileManager.default.createDirectory(at:u,withIntermediateDirectories:true);return u}
    func testKnownPathsAndNoSymlinkTargets()throws {try fixture{root in
        let d=try dir(root,"Library/Developer/Xcode/DerivedData");try Data(repeating:1,count:8192).write(to:d.appendingPathComponent("cache"))
        _=try dir(root,"Library/Developer/Xcode/Archives");_=try dir(root,"Library/Developer/Xcode/UserData")
        let external=try dir(root,"valuable");_=try dir(root,".gradle");try FileManager.default.createSymbolicLink(at:root.appendingPathComponent(".gradle/caches"),withDestinationURL:external)
        let items=try Maintenance.discover(home:root,projects:[]);XCTAssertEqual(items.map(\.id),[d.path]);XCTAssertTrue(items[0].unchanged)
        try FileManager.default.removeItem(at:d); try FileManager.default.createSymbolicLink(at:d,withDestinationURL:external);XCTAssertFalse(items[0].unchanged)
    }}
    func testFlutterOnlyAndGeneratedPaths()throws {try fixture{root in
        let p=try dir(root,"StudioProjects/demo");try "name: demo\ndependencies:\n  flutter:\n    sdk: flutter\n".write(to:p.appendingPathComponent("pubspec.yaml"),atomically:true,encoding:.utf8)
        let build=try dir(p,"build");_=try dir(p,"lib");_=try dir(root,"StudioProjects/not-flutter/build")
        let items=try Maintenance.discover(home:root,projects:[root.appendingPathComponent("StudioProjects")]);XCTAssertEqual(items.map(\.id),[build.path]);XCTAssertEqual(items.first?.category,"Flutter projects")
    }}
    func testInternalLinksDoNotBlockCacheCandidate()throws {try fixture{root in
        let d=try dir(root,"cache");let data=d.appendingPathComponent("data");try Data([1,2,3]).write(to:data);try FileManager.default.createSymbolicLink(at:d.appendingPathComponent("link"),withDestinationURL:data)
        let c=try XCTUnwrap(Maintenance.candidate(d,title:"Cache",category:"test",note:""));XCTAssertEqual(c.skipped,0);XCTAssertTrue(c.unchanged)
    }}
    func testCommandDoesNotUseShell()throws {
        let r=try Command.run("/bin/echo",["hello; echo injected"]);XCTAssertEqual(r.status,0);XCTAssertEqual(r.output,"hello; echo injected\n")
    }
    func testHistoryRoundTrip()throws {
        let e=HistoryEntry(path:"/demo",allocated:123,free:456,capacity:789,skipped:2,folders:["a":123]);let r=try JSONDecoder().decode(HistoryEntry.self,from:JSONEncoder().encode(e));XCTAssertEqual(r.id,e.id);XCTAssertEqual(r.folders,e.folders);XCTAssertEqual(r.skipped,2)
    }
}
