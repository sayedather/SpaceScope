import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public struct FileStamp: Equatable, Sendable {
    public let device: UInt64, inode: UInt64, size: Int64, allocated: Int64, modified: Date, directory: Bool
    public static func read(_ url: URL) -> FileStamp? {
        var s = stat(); guard lstat(url.path, &s) == 0 else { return nil }
        let kind = s.st_mode & mode_t(S_IFMT)
        guard kind == mode_t(S_IFREG) || kind == mode_t(S_IFDIR) else { return nil }
        #if canImport(Darwin)
        let t = s.st_mtimespec
        #else
        let t = s.st_mtim
        #endif
        return .init(device: UInt64(truncatingIfNeeded:s.st_dev), inode: UInt64(truncatingIfNeeded:s.st_ino), size:Int64(s.st_size), allocated:Int64(s.st_blocks)*512, modified:Date(timeIntervalSince1970:Double(t.tv_sec)+Double(t.tv_nsec)/1e9), directory:kind == mode_t(S_IFDIR))
    }
}
public struct CleanupItem: Identifiable, Sendable {
    public let url: URL, title: String, category: String, note: String, size: Int64, stamp: FileStamp, skipped: Int
    public var id: String { url.path }
    public var unchanged: Bool { url.standardizedFileURL.path == url.resolvingSymlinksInPath().path && FileStamp.read(url) == stamp && FileStamp.read(url.deletingLastPathComponent())?.device == stamp.device }
}
public enum Maintenance {
    public static func candidate(_ url: URL, title: String, category: String, note: String) throws -> CleanupItem? {
        let u = url.standardizedFileURL
        guard u.path == u.resolvingSymlinksInPath().path, let s = FileStamp.read(u), s.directory, FileStamp.read(u.deletingLastPathComponent())?.device == s.device else { return nil }
        let scan = try Scanner().scan(u)
        guard FileStamp.read(u) == s else { return nil }
        return .init(url:u,title:title,category:category,note:note,size:scan.root.allocated,stamp:s,skipped:scan.unsafeSkipped)
    }
    public static func children(_ url: URL) -> [URL] { (try? FileManager.default.contentsOfDirectory(at:url,includingPropertiesForKeys:nil)) ?? [] }
    public static func discover(home: URL, projects: [URL]) throws -> [CleanupItem] {
        let h = home.standardizedFileURL.resolvingSymlinksInPath(); var items:[CleanupItem] = []; var seen=Set<String>()
        func add(_ u: URL,_ title: String,_ category: String,_ note: String) throws {
            try Task.checkCancellation(); guard seen.insert(u.standardizedFileURL.path).inserted else { return }
            do { if let x = try candidate(u,title:title,category:category,note:note) { items.append(x) } }
            catch is CancellationError { throw CancellationError() } catch { /* inaccessible roots are not offered */ }
        }
        let fixed = [("Library/Developer/Xcode/DerivedData","DerivedData","Xcode","Build products and indexes; rebuilt next time."),("Library/Caches/com.apple.dt.Xcode","Xcode cache","Xcode","Temporary application cache."),("Library/Developer/Xcode/DeviceLogs","Device logs","Xcode","Old debugging logs; keep if investigating a crash."),(".gradle/caches","Gradle caches","Gradle","Dependencies and build cache; downloads required again."),(".gradle/wrapper/dists","Gradle distributions","Gradle","Gradle versions downloaded again when needed."),("Library/Caches/CocoaPods","CocoaPods cache","Other developer caches","Pods downloaded again."),(".npm/_cacache","npm content cache","Other developer caches","Packages downloaded again."),(".pub-cache","Dart / Flutter Pub cache","Other developer caches","Includes globally activated packages; may require reactivation.")]
        for (path,title,category,note) in fixed { try add(h.appendingPathComponent(path),title,category,note) }
        let support=h.appendingPathComponent("Library/Developer/Xcode/iOS DeviceSupport")
        if support.path == support.resolvingSymlinksInPath().path {
            for u in children(support) where !u.lastPathComponent.hasPrefix(".") { try add(u,u.lastPathComponent,"iOS DeviceSupport","Physical-device symbols; retain versions used for debugging. Not simulator runtimes.") }
        }
        // Only known generated paths beneath actual Flutter package roots; do not crawl build trees or repositories' metadata.
        var visited=Set<String>()
        func walk(_ u: URL,_ depth: Int) throws {
            try Task.checkCancellation(); guard depth <= 7, u.path == u.resolvingSymlinksInPath().path, FileStamp.read(u)?.directory == true, visited.insert(u.path).inserted else { return }
            let manifest=u.appendingPathComponent("pubspec.yaml")
            if let stamp=FileStamp.read(manifest), !stamp.directory, stamp.size < 1_000_000, let body=try? String(contentsOf:manifest,encoding:.utf8), body.range(of:"(?m)^\\s*sdk:\\s*flutter\\s*(?:#.*)?$",options:.regularExpression) != nil {
                for p in ["build",".dart_tool","android/.gradle","android/app/build","ios/build","macos/build"] {
                    let target=u.appendingPathComponent(p)
                    // A tracked generated directory is not safe to treat as disposable.
                    if let repo=try? Command.run("/usr/bin/git",["-C",u.path,"rev-parse","--is-inside-work-tree"],timeout:15), repo.status == 0 {
                        guard let r=try? Command.run("/usr/bin/git",["-C",u.path,"ls-files","--",p],timeout:15), r.status == 0, r.output.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { continue }
                    }
                    try add(target,"\(u.lastPathComponent) / \(p)","Flutter projects","Generated project output; review uncommitted custom contents. Rebuild or flutter pub get afterwards.")
                }
            }
            let omit:Set<String>=["build","node_modules","Pods","vendor","Library","DerivedData",".git",".dart_tool",".gradle",".next",".venv","Frameworks"]
            for child in children(u) where !child.lastPathComponent.hasPrefix(".") && !omit.contains(child.lastPathComponent) && !["app","bundle","framework","xcarchive","photoslibrary"].contains(child.pathExtension.lowercased()) { try walk(child,depth+1) }
        }
        for p in projects { try walk(p.standardizedFileURL.resolvingSymlinksInPath(),0) }
        // Do not offer overlapping parent and child selections.
        let sorted=items.sorted{$0.id.count < $1.id.count}; var unique:[CleanupItem]=[]
        for item in sorted where !unique.contains(where:{item.id.hasPrefix($0.id+"/")}) { unique.append(item) }
        return unique.sorted{$0.size > $1.size}
    }
}
public struct CommandResult: Sendable { public let status: Int32; public let output: String }
public enum Command {
    public static func run(_ executable: String,_ arguments: [String], environment: [String:String]? = nil, timeout: TimeInterval = 120) throws -> CommandResult {
        let fm=FileManager.default, url=fm.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        guard fm.createFile(atPath:url.path,contents:nil,attributes:[.posixPermissions:0o600]) else { throw CocoaError(.fileWriteUnknown) }
        defer { try? fm.removeItem(at:url) }; let handle=try FileHandle(forWritingTo:url); defer { try? handle.close() }
        let p=Process(); p.executableURL=URL(fileURLWithPath:executable); p.arguments=arguments; p.environment=environment; p.standardOutput=handle; p.standardError=handle; p.standardInput=FileHandle.nullDevice
        try p.run(); let start=Date()
        while p.isRunning {
            if Task.isCancelled || Date().timeIntervalSince(start)>timeout {
                p.terminate(); Thread.sleep(forTimeInterval:0.25); if p.isRunning { kill(p.processIdentifier,SIGKILL) }; p.waitUntilExit()
                if Task.isCancelled { throw CancellationError() }; throw NSError(domain:"SpaceScope command timed out",code:1)
            }
            Thread.sleep(forTimeInterval:0.05)
        }
        p.waitUntilExit(); try handle.synchronize(); let data=try Data(contentsOf:url); return .init(status:p.terminationStatus,output:String(decoding:data,as:UTF8.self))
    }
}
public struct HistoryEntry: Identifiable, Codable, Sendable {
    public var id=UUID(); public let date:Date, path:String, allocated:Int64, free:Int64, capacity:Int64, skipped:Int, folders:[String:Int64]
    public init(path:String,allocated:Int64,free:Int64,capacity:Int64,skipped:Int,folders:[String:Int64],date:Date=Date()) { self.path=path; self.allocated=allocated; self.free=free; self.capacity=capacity; self.skipped=skipped; self.folders=folders; self.date=date }
}
