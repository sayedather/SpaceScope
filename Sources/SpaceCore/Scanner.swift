import Foundation
#if canImport(Darwin)
import Darwin
#else
import Glibc
#endif

public struct Node: Identifiable, Sendable {
    public let url: URL
    public let isDirectory: Bool
    public let allocated: Int64
    public let logical: Int64
    public let children: [Node]
    public var id: String { url.path }
    public var name: String { url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent }
    public init(url: URL, isDirectory: Bool, allocated: Int64, logical: Int64, children: [Node] = []) {
        self.url = url; self.isDirectory = isDirectory; self.allocated = allocated; self.logical = logical; self.children = children
    }
    public func largestFiles(limit: Int = 100) -> [Node] {
        guard limit > 0 else { return [] }
        var heap: [Node] = []
        func insert(_ n: Node) {
            if heap.count < limit {
                heap.append(n); var i = heap.count - 1
                while i > 0 { let p = (i-1)/2; if heap[p].allocated <= heap[i].allocated { break }; heap.swapAt(p,i); i = p }
            } else if n.allocated > heap[0].allocated {
                heap[0] = n; var i = 0
                while true { let l = i*2+1; if l >= heap.count { break }; let r = l+1; let j = r < heap.count && heap[r].allocated < heap[l].allocated ? r : l; if heap[i].allocated <= heap[j].allocated { break }; heap.swapAt(i,j); i = j }
            }
        }
        func visit(_ n: Node) { if n.isDirectory { for c in n.children { visit(c) } } else { insert(n) } }
        visit(self); return heap.sorted { $0.allocated > $1.allocated }
    }
}
public struct ScanProgress: Sendable { public let items: Int; public let path: String }
public struct ScanResult: Sendable { public let root: Node; public let items: Int; public let skipped: Int; public let unsafeSkipped: Int; public let skippedExamples: [String]; public let largest: [Node] }
public enum ScanError: LocalizedError { case invalidRoot; public var errorDescription: String? { "The selected folder cannot be read or is not a regular directory." } }
public final class Scanner {
    private struct Identity: Hashable { let device: UInt64; let inode: UInt64 }
    private var seen = Set<Identity>()
    private var items = 0, skipped = 0, unsafeSkipped = 0
    private var examples: [String] = []
    private var lastUpdate = Date.distantPast
    private let fm = FileManager.default
    public init() {}
    public func scan(_ root: URL, progress: (ScanProgress) -> Void = { _ in }) throws -> ScanResult {
        seen.removeAll(); items = 0; skipped = 0; unsafeSkipped = 0; examples = []; lastUpdate = .distantPast
        let url = root.standardizedFileURL.resolvingSymlinksInPath()
        var st = stat(); guard lstat(url.path, &st) == 0, (st.st_mode & mode_t(S_IFMT)) == mode_t(S_IFDIR) else { throw ScanError.invalidRoot }
        let device = UInt64(truncatingIfNeeded: st.st_dev)
        guard let node = try walk(url, device: device, progress: progress, root: true) else { throw ScanError.invalidRoot }
        try Task.checkCancellation()
        return ScanResult(root: node, items: items, skipped: skipped, unsafeSkipped: unsafeSkipped, skippedExamples: examples, largest: node.largestFiles())
    }
    private func skip(_ url: URL, unsafe: Bool = false) { skipped += 1; if unsafe { unsafeSkipped += 1 }; if examples.count < 100 { examples.append(url.path) } }
    private func walk(_ url: URL, device: UInt64, progress: (ScanProgress) -> Void, root: Bool = false) throws -> Node? {
        try Task.checkCancellation()
        var st = stat(); guard lstat(url.path, &st) == 0 else { skip(url, unsafe:true); return nil }
        let kind = st.st_mode & mode_t(S_IFMT)
        guard UInt64(truncatingIfNeeded: st.st_dev) == device else { skip(url, unsafe:true); return nil }; guard kind != mode_t(S_IFLNK) else { skip(url); return nil }
        guard kind == mode_t(S_IFDIR) || kind == mode_t(S_IFREG) else { skip(url); return nil }
        // Directory identities also prevent revisiting aliases/firmlinks on the same device.
        if kind == mode_t(S_IFDIR) || st.st_nlink > 1 {
            let identity = Identity(device: device, inode: UInt64(truncatingIfNeeded: st.st_ino))
            guard seen.insert(identity).inserted else { skip(url); return nil }
        }
        items += 1
        if Date().timeIntervalSince(lastUpdate) > 0.15 { lastUpdate = Date(); progress(ScanProgress(items: items, path: url.path)) }
        let allocated = max(0, Int64(st.st_blocks) * 512)
        let logical = max(0, Int64(st.st_size))
        if kind == mode_t(S_IFREG) { return Node(url: url, isDirectory: false, allocated: allocated, logical: logical) }
        let urls: [URL]
        do { urls = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: []) }
        catch { if root { throw error }; skip(url, unsafe:true); return Node(url: url, isDirectory: true, allocated: allocated, logical: 0) }
        var children: [Node] = []; children.reserveCapacity(urls.count)
        for child in urls { if let n = try walk(child, device: device, progress: progress) { children.append(n) } }
        children.sort { $0.allocated > $1.allocated }
        return Node(url: url, isDirectory: true, allocated: children.reduce(allocated) { $0 + $1.allocated }, logical: children.reduce(0) { $0 + $1.logical }, children: children)
    }
}
