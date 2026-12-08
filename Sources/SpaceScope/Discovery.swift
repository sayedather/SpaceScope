#if os(macOS)
import Foundation
import CryptoKit
import SpaceCore

struct FoundFile: Identifiable, Sendable {
    let url:URL; let stamp:FileStamp
    var id:String { url.path }
}
struct DuplicateGroup: Identifiable, Sendable {
    let id:String; let files:[FoundFile]
    var extra:Int64 { files.dropFirst().reduce(0){$0+$1.stamp.allocated} }
}
struct DiscoveryResult: Sendable { var archives:[FoundFile]=[]; var duplicates:[DuplicateGroup]=[]; var skipped=0 }
enum Discovery {
    static func digest(_ file:FoundFile) throws -> String? {
        guard file.url.path == file.url.resolvingSymlinksInPath().path, FileStamp.read(file.url)==file.stamp else { return nil }
        let h=try FileHandle(forReadingFrom:file.url); defer { try? h.close() }; var sha=SHA256()
        while true { try Task.checkCancellation(); let d=try h.read(upToCount:1024*1024) ?? Data(); if d.isEmpty { break }; sha.update(data:d) }
        guard FileStamp.read(file.url)==file.stamp else { return nil }; return sha.finalize().map{String(format:"%02x",$0)}.joined()
    }
    static func scan(_ root:URL, duplicates:Bool, days:Int, minSize:Int64) throws -> DiscoveryResult {
        let root=root.standardizedFileURL.resolvingSymlinksInPath(); let scan=try Scanner().scan(root); var result=DiscoveryResult(); result.skipped=scan.skipped
        var sizes:[Int64:[FoundFile]]=[:]; let cutoff=Date().addingTimeInterval(-Double(days)*86400)
        func visit(_ n:Node) throws {
            try Task.checkCancellation(); if n.isDirectory { for c in n.children { try visit(c) }; return }
            guard n.logical >= minSize, let stamp=FileStamp.read(n.url), !stamp.directory else { return }
            // Do not open cloud placeholders, or files explicitly marked as remote/undownloaded.
            let values=try? n.url.resourceValues(forKeys:[.isUbiquitousItemKey,.ubiquitousItemDownloadingStatusKey])
            if values?.isUbiquitousItem == true && values?.ubiquitousItemDownloadingStatus != .current { result.skipped += 1; return }
            let f=FoundFile(url:n.url,stamp:stamp)
            if duplicates { sizes[stamp.size,default:[]].append(f) }
            else if ["zip","dmg","pkg","xip","iso"].contains(n.url.pathExtension.lowercased()), stamp.modified < cutoff { result.archives.append(f) }
        }
        try visit(scan.root)
        if duplicates {
            for (_,files) in sizes where files.count > 1 {
                var hashes:[String:[FoundFile]]=[:]
                for f in files { try Task.checkCancellation(); do { if let hash=try digest(f) { hashes[hash,default:[]].append(f) } else { result.skipped += 1 } } catch is CancellationError { throw CancellationError() } catch { result.skipped += 1 } }
                for (hash,group) in hashes where group.count>1 { result.duplicates.append(.init(id:hash,files:group.sorted{$0.id<$1.id})) }
            }
            result.duplicates.sort{$0.extra>$1.extra}
        } else { result.archives.sort{$0.stamp.allocated>$1.stamp.allocated} }
        return result
    }
}
#endif
