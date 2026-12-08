#if os(macOS)
import SwiftUI
import AppKit
import CoreGraphics
import CoreText
import UniformTypeIdentifiers
import SpaceCore

@MainActor final class CleanupLedger: ObservableObject {
    static let shared = CleanupLedger()
    @Published var records: [CleanupRecord] = []
    @Published var error = ""
    private var readFailed = false
    let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/SpaceScope/cleanup-history.json")
    init() {
        if FileManager.default.fileExists(atPath: url.path) {
            do { records = try JSONDecoder().decode([CleanupRecord].self, from: Data(contentsOf:url)) }
            catch { self.error = error.localizedDescription; readFailed = true }
        }
    }
    func append(_ new: [CleanupRecord]) {
        records.insert(contentsOf: new.reversed(), at:0)
        // Retain all logged actions. No history from earlier versions is fabricated.
        guard !readFailed else { error="Existing history could not be read. Back it up and resolve the issue before saving new records. New entries are in memory only."; return }
        do {
            try FileManager.default.createDirectory(at:url.deletingLastPathComponent(), withIntermediateDirectories:true)
            try JSONEncoder().encode(records).write(to:url,options:.atomic)
            error=""
        } catch { self.error=error.localizedDescription }
    }
}

@MainActor enum Reports {
    static func scan(_ result: ScanResult, capacity: Int64, free: Int64, pdf: Bool) throws {
        let root = result.root
        var rows = [["Type", "Path", "Allocated bytes", "Logical bytes"]]
        rows.append(["Scan root",root.id,String(root.allocated),String(root.logical)])
        for n in root.children { rows.append([n.isDirectory ? "Folder" : "File", n.id, String(n.allocated),String(n.logical)]) }
        for n in result.largest { rows.append(["Largest file",n.id,String(n.allocated),String(n.logical)]) }
        let summary = ["Root: \(root.id)", "Scanned allocation: \(size(root.allocated)) | Logical: \(size(root.logical))", "Volume capacity: \(size(capacity)) | Available at scan start: \(size(free))", "Items: \(result.items) | Skipped: \(result.skipped)", "Includes immediate children and up to 100 largest files; categories overlap.", "Allocated sizes are estimates. APFS clones and snapshots may affect actual space."]
        try export(title:"Storage report", name:"SpaceScope-storage", summary:summary, rows:rows, pdf:pdf)
    }
    static func cleanup(_ entries: [CleanupRecord], pdf: Bool) throws {
        var rows = [["Date", "Action", "Target", "Outcome", "Estimated bytes", "Detail"]]
        for e in entries { rows.append([ISO8601DateFormatter().string(from:e.date),e.action,e.target,e.outcome,e.estimatedBytes.map { String($0) } ?? "",e.detail]) }
        let summary = ["Successful permanent cleanup estimate: \(size(CleanupRecord.estimated(entries,outcome:"Removed")))", "Moved to Trash estimate: \(size(CleanupRecord.estimated(entries,outcome:"Trashed")))", "Trash does not free space until emptied. Command actions may have unknown sizes.", "Totals are cumulative estimates, not measured changes in available disk space."]
        try export(title:"Cleanup history",name:"SpaceScope-cleanup",summary:summary,rows:rows,pdf:pdf)
    }
    static func size(_ n: Int64) -> String { ByteCountFormatter.string(fromByteCount:n,countStyle:.file) }
    private static func export(title:String,name:String,summary:[String],rows:[[String]],pdf:Bool) throws {
        let panel=NSSavePanel()
        panel.allowedContentTypes=[pdf ? .pdf : .commaSeparatedText]
        panel.nameFieldStringValue=name+(pdf ? ".pdf" : ".csv")
        guard panel.runModal() == .OK, let url=panel.url else { return }
        if pdf { try makePDF(title:title,summary:summary,rows:rows,url:url) }
        else { try ReleaseSupport.csv(rows).write(to:url,atomically:true,encoding:.utf8) }
    }
    private static func makePDF(title:String,summary:[String],rows:[[String]],url:URL) throws {
        // Render to memory first, then write atomically to avoid leaving a partial export.
        let data=NSMutableData()
        guard let consumer=CGDataConsumer(data:data as CFMutableData) else { throw CocoaError(.fileWriteUnknown) }
        var media=CGRect(x:0,y:0,width:612,height:792)
        guard let context=CGContext(consumer:consumer,mediaBox:&media,nil) else { throw CocoaError(.fileWriteUnknown) }
        let normal=CTFontCreateWithName("Helvetica" as CFString,10,nil)
        let heading=CTFontCreateWithName("Helvetica-Bold" as CFString,20,nil)
        let bold=CTFontCreateWithName("Helvetica-Bold" as CFString,11,nil)
        var y:CGFloat=0; var page=0
        func draw(_ text:String,font:CTFont,x:CGFloat=42) {
            let attrs:[NSAttributedString.Key:Any] = [NSAttributedString.Key(kCTFontAttributeName as String):font,NSAttributedString.Key(kCTForegroundColorAttributeName as String):CGColor(gray:0.12,alpha:1)]
            let line=CTLineCreateWithAttributedString(NSAttributedString(string:text,attributes:attrs))
            context.textMatrix = .identity; context.textPosition=CGPoint(x:x,y:y); CTLineDraw(line,context)
        }
        func startPage() { page+=1; context.beginPDFPage(nil); y=748; draw("SpaceScope | \(title)",font:heading); y-=23; draw("A SmartHub Project • Syed Ather • \(Date().formatted(date:.abbreviated,time:.shortened))",font:normal); y-=24 }
        func endPage() { y=28; draw("SpaceScope   •   Page \(page)",font:normal); context.endPDFPage() }
        func line(_ text:String,font:CTFont) {
            // Use CoreText's line breaking so long paths remain visible over multiple lines.
            let attrs:[NSAttributedString.Key:Any] = [NSAttributedString.Key(kCTFontAttributeName as String):font,NSAttributedString.Key(kCTForegroundColorAttributeName as String):CGColor(gray:0.12,alpha:1)]
            let attributed=NSAttributedString(string:text.replacingOccurrences(of:"\n",with:" "),attributes:attrs)
            let typesetter=CTTypesetterCreateWithAttributedString(attributed)
            var position=0
            repeat {
                if y<55 { endPage(); startPage() }
                let count=CTTypesetterSuggestClusterBreak(typesetter,position,528)
                if count<=0 { break }
                let part=CTTypesetterCreateLine(typesetter,CFRange(location:position,length:count))
                context.textMatrix = .identity; context.textPosition=CGPoint(x:42,y:y); CTLineDraw(part,context)
                y-=15; position+=count
            } while position<attributed.length
        }
        startPage()
        for text in summary { line(text,font:normal) }
        y-=12
        if let header=rows.first { line(header.joined(separator:"  |  "),font:bold) }
        for row in rows.dropFirst() { line(row.joined(separator:"  |  "),font:normal); y-=4 }
        endPage(); context.closePDF()
        try (data as Data).write(to:url,options:.atomic)
    }
}

@MainActor struct CleanupHistoryView: View {
    @ObservedObject var ledger=CleanupLedger.shared
    @State private var exportError=""
    var body:some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Cleanup History").font(.title2.bold())
            Text("Recorded from this version onward. Sizes are estimates, not confirmed free space.").foregroundStyle(.secondary)
            HStack {
                metric("Permanently removed (estimated)",outcome:"Removed")
                metric("Moved to Trash (estimated)",outcome:"Trashed")
            }
            HStack {
                Button("Export CSV…") { export(false) }
                Button("Export PDF…") { export(true) }
                Button("Reveal history file") { NSWorkspace.shared.activateFileViewerSelecting([ledger.url]) }.disabled(ledger.records.isEmpty)
                Spacer()
            }
            if !ledger.error.isEmpty { Text(ledger.error).foregroundStyle(.orange) }
            if !exportError.isEmpty { Text(exportError).foregroundStyle(.orange) }
            List(ledger.records) { item in
                VStack(alignment:.leading,spacing:4) {
                    HStack { Text(item.action).font(.headline); Spacer(); Text(item.outcome); if let n=item.estimatedBytes { Text(Reports.size(n)).monospacedDigit() } }
                    Text(item.target).textSelection(.enabled).font(.caption)
                    Text(item.date.formatted()+" · "+item.detail).font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }
    private func metric(_ title:String,outcome:String)->some View {
        VStack(alignment:.leading) { Text(title).font(.caption).foregroundStyle(.secondary); Text(Reports.size(CleanupRecord.estimated(ledger.records,outcome:outcome))).font(.title2.bold()) }.frame(maxWidth:.infinity,alignment:.leading).padding(10).background(Color.secondary.opacity(0.1),in:RoundedRectangle(cornerRadius:8))
    }
    private func export(_ pdf:Bool) { do { try Reports.cleanup(ledger.records,pdf:pdf); exportError="" } catch { exportError=error.localizedDescription } }
}
#endif
