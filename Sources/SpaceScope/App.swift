#if os(macOS)
import SwiftUI
import AppKit
import SpaceCore

private func bytes(_ value: Int64) -> String { ByteCountFormatter.string(fromByteCount: value, countStyle: .file) }
private struct ScanTarget: Identifiable {
    let name: String; let path: String; let icon: String
    var id: String { path }
    var url: URL { URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true) }
    static let main = [Self(name:"Macintosh HD – Data",path:"/System/Volumes/Data",icon:"internaldrive"),Self(name:"Home",path:"~",icon:"house"),Self(name:"Applications",path:"/Applications",icon:"app.badge"),Self(name:"Downloads",path:"~/Downloads",icon:"arrow.down.circle"),Self(name:"Library",path:"~/Library",icon:"books.vertical")]
    static let developer = [Self(name:"Xcode",path:"~/Library/Developer/Xcode",icon:"hammer"),Self(name:"iOS Simulators",path:"~/Library/Developer/CoreSimulator",icon:"iphone"),Self(name:"System Simulators",path:"/Library/Developer/CoreSimulator",icon:"cpu"),Self(name:"Android SDK",path:"~/Library/Android/sdk",icon:"shippingbox"),Self(name:"Gradle",path:"~/.gradle",icon:"gearshape.2"),Self(name:"Flutter Pub",path:"~/.pub-cache",icon:"shippingbox"),Self(name:"npm",path:"~/.npm",icon:"shippingbox"),Self(name:"App Caches",path:"~/Library/Caches",icon:"folder"),Self(name:"General Cache",path:"~/.cache",icon:"folder")]
}
@MainActor final class ScanModel: ObservableObject {
    @Published var result: ScanResult?
    @Published var trail: [Node] = []
    @Published var selection: Node?
    @Published var scanning = false
    @Published var status = "Choose a location to scan."
    @Published var items = 0
    @Published var error: String?
    @Published var capacity: Int64 = 0
    @Published var free: Int64 = 0
    private var task: Task<Void,Never>?
    private var token = UUID()
    var current: Node? { trail.last }
    func start(_ url: URL) {
        cancel(); let id = UUID(); token = id
        result = nil; trail = []; selection = nil; scanning = true; items = 0; error = nil; status = url.path
        capacity = 0; free = 0
        if let values = try? url.resourceValues(forKeys:[.volumeTotalCapacityKey,.volumeAvailableCapacityKey]) { capacity = Int64(values.volumeTotalCapacity ?? 0); free = Int64(values.volumeAvailableCapacity ?? 0) }
        task = Task.detached(priority: .userInitiated) { [weak self] in
            do {
                let data = try Scanner().scan(url) { p in
                    Task { @MainActor [weak self] in guard let self, self.token == id, self.scanning else { return }; self.items = p.items; self.status = p.path }
                }
                try Task.checkCancellation()
                await MainActor.run { [weak self] in guard let self, self.token == id else { return }; self.result = data; self.trail = [data.root]; self.items = data.items; self.status = "Scan complete"; self.scanning = false; if UserDefaults.standard.object(forKey:"recordScans") as? Bool ?? true { HistoryStore.shared.record(data,free:self.free,capacity:self.capacity) } }
            } catch {
                await MainActor.run { [weak self] in guard let self, self.token == id else { return }; self.error = error.localizedDescription; self.status = "Scan stopped"; self.scanning = false }
            }
        }
    }
    func cancel() { token = UUID(); task?.cancel(); task = nil; if scanning { status = "Scan cancelled" }; scanning = false }
    func open(_ node: Node) {
        guard node.isDirectory, let root = result?.root else { return }
        var path = [root]
        while let last = path.last, last.id != node.id {
            guard let next = last.children.first(where: { node.id == $0.id || node.id.hasPrefix($0.id + "/") }) else { return }
            path.append(next)
        }
        trail = path; selection = nil
    }
    func back() { if trail.count > 1 { trail.removeLast(); selection = nil } }
    func choose() { let p = NSOpenPanel(); p.canChooseDirectories = true; p.canChooseFiles = false; p.allowsMultipleSelection = false; p.prompt = "Scan"; if p.runModal() == .OK, let url = p.url { start(url) } }
    func reveal(_ node: Node) { NSWorkspace.shared.activateFileViewerSelecting([node.url]) }
    func copy(_ node: Node) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(node.id, forType:.string) }
}

@main @MainActor struct SpaceScopeApp: App {
    @NSApplicationDelegateAdaptor(Lifecycle.self) private var lifecycle
    @StateObject private var tools = ToolsModel()
    @AppStorage("showStorageMenu") private var showStorageMenu = true
    var body: some Scene {
        WindowGroup(id:"main") { ContentView(tools:tools).frame(minWidth: 1000,minHeight: 680) }.defaultSize(width: 1250,height: 800)
            .commands { AboutCommands() }
        Window("About SpaceScope", id: "about") { AboutView() }
            .windowResizability(.contentSize)
            .defaultPosition(.center)
        Window("Software Updates", id:"updates") { UpdateStatusView() }.windowResizability(.contentSize)
        Settings { PreferencesView() }
        MenuBarExtra(isInserted: $showStorageMenu) { StorageMenu() } label: { StorageMenuLabel() }
    }
}
@MainActor struct ContentView: View {
    @Environment(\.openWindow) private var openWindow
    @StateObject private var model = ScanModel()
    @ObservedObject var tools:ToolsModel
    @State private var showTools=false
    @State private var tab = UserDefaults.standard.bool(forKey:"largestFirst") ? 1 : 0
    @State private var exportError: String?
    @ObservedObject private var updates = UpdateService.shared
    @State private var query = ""
    @State private var showSkipped = false
    var rows: [Node] {
        let all = tab == 0 ? (model.current?.children ?? []) : (model.result?.largest ?? [])
        return query.isEmpty ? all : all.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }
    var body: some View {
        NavigationSplitView {
            List {
                Section("Storage tools") { Button { model.cancel(); showTools=true } label: { Label("Developer Cleanup Center",systemImage:"sparkles") }.buttonStyle(.plain) }
                Section("Locations") { ForEach(ScanTarget.main) { target in targetButton(target) } }
                Section("Developer storage") { ForEach(ScanTarget.developer) { target in targetButton(target) } }
                Section("SpaceScope") { SettingsLink { Label("Settings",systemImage:"gearshape") }; Button { openWindow(id: "about") } label: { Label("About SpaceScope", systemImage: "info.circle") }.buttonStyle(.plain) }
                Section("Permissions") { Button { if let url = URL(string:"x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") { NSWorkspace.shared.open(url) } } label: { Label("Full Disk Access",systemImage:"lock.shield") }.buttonStyle(.plain) }
            }.listStyle(.sidebar).navigationSplitViewColumnWidth(min: 200,ideal: 220,max: 280)
        } detail: {
            if showTools { ToolsView(model:tools) } else {
            VStack(alignment:.leading,spacing:14) {
                HStack {
                    VStack(alignment:.leading,spacing:3) { Text("SpaceScope").font(.largeTitle.bold()); Text(model.current?.id ?? "Storage intelligence for your Mac").font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }
                    Spacer()
                    if let version = updates.availableVersion, let url = updates.releaseURL { Link("Update " + version, destination:url) }
                    if let result = model.result { Menu("Export") { Button("CSV…") { export(result, pdf:false) }; Button("PDF…") { export(result,pdf:true) } } }
                    if model.scanning { Button("Cancel",role:.cancel) { model.cancel() } }
                    Button { model.choose() } label: { Label("Scan Folder",systemImage:"folder.badge.plus") }.buttonStyle(.borderedProminent)
                    Button { if let url = model.result?.root.url { model.start(url) } } label: { Image(systemName:"arrow.clockwise") }.disabled(model.scanning || model.result == nil).help("Rescan")
                }
                HStack(spacing:12) {
                    metric("Scanned allocated",model.result.map{bytes($0.root.allocated)} ?? "—", "chart.pie")
                    metric("Volume available",model.capacity > 0 ? bytes(model.free) : "—","internaldrive")
                    metric("Items",model.items.formatted(),"doc.on.doc")
                    metric("Skipped / inaccessible",model.result.map{$0.skipped.formatted()} ?? "—","exclamationmark.shield")
                }
                if model.scanning {
                    VStack(alignment:.leading,spacing:10) { ProgressView(); Text("Scanning file metadata…").font(.headline); Text(model.status).font(.caption.monospaced()).lineLimit(2); Text("Files and folders found: \(model.items.formatted())").foregroundStyle(.secondary) }.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.center)
                } else if let current = model.current {
                    HStack {
                        Button { model.back() } label: { Image(systemName:"chevron.left") }.disabled(model.trail.count < 2)
                        ScrollView(.horizontal,showsIndicators:false) { HStack(spacing:5) { ForEach(model.trail) { node in Button(node.name) { model.open(node) }.buttonStyle(.plain); if node.id != current.id { Image(systemName:"chevron.right").font(.caption2).foregroundStyle(.secondary) } } } }
                        Spacer(); Text(bytes(current.allocated)).font(.headline.monospacedDigit())
                    }
                    VSplitView {
                        VStack(spacing:8) {
                            HStack { Picker("View",selection:$tab) { Text("Folders & files").tag(0); Text("Largest 100 files").tag(1) }.pickerStyle(.segmented).frame(width:280); Spacer(); TextField("Filter visible names",text:$query).textFieldStyle(.roundedBorder).frame(width:200) }
                            Table(rows,selection: Binding(get:{model.selection?.id},set:{ id in model.selection = rows.first{$0.id == id} })) {
                                TableColumn("Name") { node in HStack { Image(systemName:node.isDirectory ? "folder.fill" : "doc").foregroundStyle(node.isDirectory ? Color.accentColor : Color.secondary); Text(node.name).lineLimit(1); Spacer(); if node.isDirectory { Button { model.open(node) } label: { Image(systemName:"chevron.right") }.buttonStyle(.borderless).help("Open folder") } }.contextMenu { actions(node) } }.width(min:180,ideal:320)
                                TableColumn("On disk") { node in Text(bytes(node.allocated)).monospacedDigit() }.width(min:85,ideal:110)
                                TableColumn("Logical") { node in Text(bytes(node.logical)).monospacedDigit().foregroundStyle(.secondary) }.width(min:85,ideal:100)
                                TableColumn("Share") { node in let fraction = Double(node.allocated)/Double(max(1,tab == 0 ? current.allocated : (model.result?.root.allocated ?? 1))); HStack { ProgressView(value:min(1,fraction)).progressViewStyle(.linear); Text(fraction.formatted(.percent.precision(.fractionLength(1)))).font(.caption.monospacedDigit()) } }.width(min:110,ideal:145)
                            }
                        }.frame(minHeight:180)
                        VStack(alignment:.leading,spacing:8) { HStack { Text("Interactive treemap").font(.headline); Spacer(); Text("Click to select • use Open Folder to zoom").font(.caption).foregroundStyle(.secondary) }; TreeView(root:current,selection:model.selection?.id,onSelect:{model.selection = $0}).id(current.id) }.padding(.top,8).frame(minHeight:170)
                    }
                    if let node = model.selection { HStack { VStack(alignment:.leading,spacing:3) { Text(node.name + " · " + bytes(node.allocated)).font(.headline); Text(node.id).font(.caption).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle) }; Spacer(); if node.isDirectory { Button("Open Folder") { model.open(node) } }; Button("Reveal in Finder") { model.reveal(node) }; Button("Copy Path") { model.copy(node) } }.padding(9).background(Color.secondary.opacity(0.10),in:RoundedRectangle(cornerRadius:8)) }
                    HStack { Text("Allocated bytes are estimates; APFS clones, snapshots and protected folders may differ from free space.").font(.caption).foregroundStyle(.secondary); Spacer(); if let result = model.result, result.skipped > 0 { Button("Skipped paths…") { showSkipped = true }.font(.caption) } }
                } else {
                    VStack(spacing:14) { Image(systemName:"internaldrive").font(.system(size:54)).foregroundStyle(.secondary); Text(model.error ?? model.status).font(.title2); Text("Scan a location from the sidebar or choose any folder. No files are changed.").foregroundStyle(.secondary); Button("Scan Home") { model.start(ScanTarget.main[1].url) }.buttonStyle(.borderedProminent) }.frame(maxWidth:.infinity,maxHeight:.infinity)
                }
            }.padding(18)
            }
        }.alert("Export failed",isPresented:Binding(get:{exportError != nil},set:{if !$0 {exportError=nil}})) { Button("OK") {exportError=nil} } message: {Text(exportError ?? "")}
        .sheet(isPresented:$showSkipped) { VStack(alignment:.leading,spacing:12) { Text("Skipped paths").font(.title2.bold()); Text("Includes protected files, symlinks, duplicate hard links and other mounted volumes. First 100 examples.").foregroundStyle(.secondary); ScrollView { Text(model.result?.skippedExamples.joined(separator:"\n") ?? "").font(.system(.caption,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading) }; Button("Done") { showSkipped = false }.keyboardShortcut(.defaultAction) }.padding(20).frame(width:650,height:400) }
    }
    private func export(_ result:ScanResult,pdf:Bool) { do { try Reports.scan(result,capacity:model.capacity,free:model.free,pdf:pdf) } catch { exportError=error.localizedDescription } }
    private func targetButton(_ target: ScanTarget) -> some View { Button { showTools=false; model.start(target.url) } label: { Label(target.name,systemImage:target.icon).frame(maxWidth:.infinity,alignment:.leading) }.buttonStyle(.plain) }
    func metric(_ title: String,_ value: String,_ icon: String) -> some View { VStack(alignment:.leading,spacing:7) { Label(title,systemImage:icon).font(.caption).foregroundStyle(.secondary); Text(value).font(.title2.bold().monospacedDigit()).lineLimit(1).minimumScaleFactor(0.6) }.frame(maxWidth:.infinity,alignment:.leading).padding(12).background(Color.secondary.opacity(0.10),in:RoundedRectangle(cornerRadius:10)) }
    @ViewBuilder func actions(_ node: Node) -> some View { if node.isDirectory { Button("Open Folder") { model.open(node) } }; Button("Reveal in Finder") { model.reveal(node) }; Button("Copy Path") { model.copy(node) } }
}
struct TreeView: View {
    let root: Node; let selection: String?; let onSelect: (Node)->Void
    let palette: [Color] = [.blue,.teal,.indigo,.orange,.purple,.green,.pink,.cyan]
    func color(_ node: Node, depth: Int) -> Color { let key = node.isDirectory ? node.name : node.url.pathExtension; let hash = key.utf8.reduce(0){ ($0*31+Int($1)) % 8191 }; return palette[hash % palette.count].opacity(depth == 1 ? 0.80 : 0.92) }
    var body: some View {
        GeometryReader { geo in
            let tiles = Treemap.layout(root,in:CGRect(origin:.zero,size:geo.size))
            Canvas { context, _ in
                for tile in tiles {
                    let r = tile.rect.insetBy(dx:1,dy:1); guard r.width > 0,r.height > 0 else { continue }
                    let p = Path(roundedRect:r,cornerRadius:3)
                    context.fill(p,with:.color(color(tile.node,depth:tile.depth)))
                    context.stroke(p,with:.color(.black.opacity(0.22)),lineWidth:0.75)
                    if r.width > 85 && r.height > 30 && (tile.depth > 1 || !tile.node.isDirectory || tile.node.children.isEmpty) {
                        var layer = context; layer.clip(to:p)
                        layer.draw(Text(tile.node.name).font(.system(size:11,weight:.semibold)).foregroundColor(.white),at:CGPoint(x:r.minX+5,y:r.minY+5),anchor:.topLeading)
                        if r.height > 48 { layer.draw(Text(bytes(tile.node.allocated)).font(.system(size:10)).foregroundColor(.white.opacity(0.9)),at:CGPoint(x:r.minX+5,y:r.minY+20),anchor:.topLeading) }
                    }
                }
                if let selected = tiles.first(where:{$0.node.id == selection}) { context.stroke(Path(roundedRect:selected.rect.insetBy(dx:2,dy:2),cornerRadius:3),with:.color(.white),lineWidth:3) }
            }.background(Color.secondary.opacity(0.12),in:RoundedRectangle(cornerRadius:6)).contentShape(Rectangle()).gesture(SpatialTapGesture().onEnded { tap in if let tile = tiles.reversed().first(where:{$0.rect.contains(tap.location)}) { onSelect(tile.node) } })
            if tiles.isEmpty { Text("No allocated items to display").foregroundStyle(.secondary).frame(maxWidth:.infinity,maxHeight:.infinity) }
        }
    }
}
#else
@main struct UnsupportedPlatform { static func main() { print("SpaceScope UI requires macOS 14 or newer.") } }
#endif
