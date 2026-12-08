#if os(macOS)
import SwiftUI
import AppKit
import SpaceCore

private func fmt(_ n:Int64)->String { ByteCountFormatter.string(fromByteCount:n,countStyle:.file) }
private func home(_ path:String)->URL { FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(path) }
private func folderPicker()->URL? { let p=NSOpenPanel(); p.canChooseFiles=false; p.canChooseDirectories=true; p.allowsMultipleSelection=false; return p.runModal() == .OK ? p.url : nil }
private func reveal(_ url:URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
private func errorMessage(_ e:Error)->String { e.localizedDescription }

struct Simulator: Identifiable, Sendable { let id:String,name:String,runtime:String,state:String,available:Bool; let size:Int64? }
struct SimChoice: Identifiable, Sendable { let id:String,name:String }
struct SimulatorInventory: Sendable { var devices:[Simulator]=[]; var runtimes:[SimChoice]=[]; var types:[SimChoice]=[]; var details="" }
struct SDKPackage: Identifiable, Sendable { let id:String, version:String, description:String; let size:Int64? }
struct SDKInventory: Sendable { let root:URL; let executable:String; let packages:[SDKPackage]; let details:String }
enum NativeTools {
    static func checked(_ executable:String,_ args:[String],env:[String:String]?=nil,timeout:TimeInterval=180) throws -> String {
        let r=try Command.run(executable,args,environment:env,timeout:timeout)
        guard r.status==0 else { throw NSError(domain:"SpaceScope",code:Int(r.status),userInfo:[NSLocalizedDescriptionKey:r.output.isEmpty ? "Command failed (\(r.status))":r.output]) }; return r.output
    }
    static func size(_ u:URL)throws->Int64? { guard FileStamp.read(u)?.directory==true else {return nil}; do { return try Scanner().scan(u).root.allocated } catch is CancellationError {throw CancellationError()} catch {return nil} }
    static func simulators() throws -> SimulatorInventory {
        let raw=try checked("/usr/bin/xcrun",["simctl","list","-j"])
        guard let obj=try JSONSerialization.jsonObject(with:Data(raw.utf8)) as? [String:Any] else {throw CocoaError(.fileReadCorruptFile)}
        var out=SimulatorInventory(); let devices=obj["devices"] as? [String:[[String:Any]]] ?? [:]
        for (runtime,entries) in devices { for d in entries { guard let id=d["udid"] as? String, UUID(uuidString:id) != nil else {continue}; let u=home("Library/Developer/CoreSimulator/Devices/\(id)"); out.devices.append(.init(id:id,name:d["name"] as? String ?? id,runtime:runtime.replacingOccurrences(of:"com.apple.CoreSimulator.SimRuntime.",with:""),state:d["state"] as? String ?? "Unknown",available:d["isAvailable"] as? Bool ?? false,size:try size(u))) } }
        out.devices.sort{($0.runtime,$0.name,$0.id)<($1.runtime,$1.name,$1.id)}
        let runtimes=obj["runtimes"] as? [[String:Any]] ?? []; out.runtimes=runtimes.compactMap{ r in guard r["isAvailable"] as? Bool == true,let id=r["identifier"] as? String else{return nil}; return .init(id:id,name:r["name"] as? String ?? id) }
        out.types=(obj["devicetypes"] as? [[String:Any]] ?? []).compactMap{ d in guard let id=d["identifier"] as? String else{return nil}; return .init(id:id,name:d["name"] as? String ?? id) }
        out.details=runtimes.map{ "\($0["name"] ?? "Runtime") · \($0["version"] ?? "") · \($0["buildversion"] ?? "") · available: \($0["isAvailable"] ?? false)" }.joined(separator:"\n")
        return out
    }
    static func sim(_ args:[String])throws->String {try checked("/usr/bin/xcrun",["simctl"]+args,timeout:300)}
    static func sdkEnv()->[String:String] { var e=ProcessInfo.processInfo.environment; e["PATH"]="/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin"; let java="/Applications/Android Studio.app/Contents/jbr/Contents/Home"; if FileManager.default.fileExists(atPath:java+"/bin/java") {e["JAVA_HOME"]=java}; return e }
    static func sdk(_ root:URL)throws->SDKInventory {
        let tools=root.appendingPathComponent("cmdline-tools"); let options=[tools.appendingPathComponent("latest/bin/sdkmanager")]+Maintenance.children(tools).sorted{$0.lastPathComponent.compare($1.lastPathComponent,options:.numeric) == .orderedDescending}.map{$0.appendingPathComponent("bin/sdkmanager")}
        guard let exe=options.first(where:{FileManager.default.isExecutableFile(atPath:$0.path)}) else {throw NSError(domain:"SpaceScope",code:1,userInfo:[NSLocalizedDescriptionKey:"Install Android SDK Command-line Tools in Android Studio, or choose your SDK directory."])}
        let output=try checked(exe.path,["--sdk_root=\(root.path)","--list_installed"],env:sdkEnv(),timeout:180)
        var packages:[SDKPackage]=[]
        for line in output.components(separatedBy:.newlines) { let cols=line.components(separatedBy:"|").map{$0.trimmingCharacters(in:.whitespaces)}; guard cols.count>=3, validPackage(cols[0]), cols[0] != "Path", !cols[0].allSatisfy({$0 == "-"}) else{continue}; let relative=cols[0].replacingOccurrences(of:";",with:"/"); packages.append(.init(id:cols[0],version:cols[1],description:cols[2],size:try size(root.appendingPathComponent(relative)))) }
        return .init(root:root,executable:exe.path,packages:packages.sorted{$0.id<$1.id},details:output)
    }
    static func validPackage(_ id:String)->Bool { !id.isEmpty && id.split(separator:";",omittingEmptySubsequences:false).allSatisfy{ !$0.isEmpty && $0 != "." && $0 != ".." && $0.range(of:"^[A-Za-z0-9_.-]+$",options:.regularExpression) != nil } }
    static func sdkChange(_ inventory:SDKInventory,_ id:String,install:Bool)throws->String { guard validPackage(id),install || inventory.packages.contains(where:{$0.id==id}) else {throw CocoaError(.fileWriteInvalidFileName)}; return try checked(inventory.executable,["--sdk_root=\(inventory.root.path)",install ? "--install":"--uninstall",id],env:sdkEnv(),timeout:1800) }
    static func dockerEndpoint()throws->(String,String) {
        let fm=FileManager.default; let bins=["/usr/local/bin/docker","/opt/homebrew/bin/docker","/Applications/Docker.app/Contents/Resources/bin/docker",home(".docker/bin/docker").path]
        let sockets=[home(".docker/run/docker.sock").path,"/var/run/docker.sock",home(".colima/default/docker.sock").path]
        guard let b=bins.first(where:{fm.isExecutableFile(atPath:$0)}),let s=sockets.first(where:{fm.fileExists(atPath:$0)}) else{throw NSError(domain:"SpaceScope",code:1,userInfo:[NSLocalizedDescriptionKey:"Docker CLI or a local socket not found. Start Docker Desktop or Colima."])}; return (b,"unix://"+s)
    }
    static func docker(_ args:[String],endpoint:(String,String))throws->String {var e=ProcessInfo.processInfo.environment; for k in ["DOCKER_HOST","DOCKER_CONTEXT","DOCKER_TLS_VERIFY","DOCKER_CERT_PATH"] {e.removeValue(forKey:k)}; return try checked(endpoint.0,["--host",endpoint.1]+args,env:e,timeout:600)}
    static func snapshots()throws->String { let paths=["/System/Volumes/Data","/"]; var result=""; for p in paths { let r=try Command.run("/usr/sbin/diskutil",["apfs","listSnapshots",p]); result += "\(p) · exit \(r.status)\n\(r.output)\n" }; let r=try Command.run("/usr/bin/tmutil",["listlocalsnapshots","/"]); return result+"Time Machine · exit \(r.status)\n"+r.output }
}

@MainActor final class HistoryStore: ObservableObject {
    static let shared=HistoryStore()
    @Published var entries:[HistoryEntry]=[]; @Published var error=""
    let url=home("Library/Application Support/SpaceScope/history.json")
    init() { do {entries=try JSONDecoder().decode([HistoryEntry].self,from:Data(contentsOf:url))} catch {if FileManager.default.fileExists(atPath:url.path){self.error=error.localizedDescription}} }
    func record(_ scan:ScanResult,free:Int64,capacity:Int64) {let e=HistoryEntry(path:scan.root.id,allocated:scan.root.allocated,free:free,capacity:capacity,skipped:scan.skipped,folders:Dictionary(uniqueKeysWithValues:scan.root.children.map{($0.name,$0.allocated)})); entries.insert(e,at:0); if entries.count>200 {entries=Array(entries.prefix(200))}; do {try FileManager.default.createDirectory(at:url.deletingLastPathComponent(),withIntermediateDirectories:true); try JSONEncoder().encode(entries).write(to:url,options:.atomic); error=""} catch {self.error=error.localizedDescription} }
}

@MainActor final class ToolsModel:ObservableObject {
    @Published var busy=false; @Published var status=""; @Published var output=""
    @Published var candidates:[CleanupItem]=[]; @Published var selected=Set<String>(); @Published var projectRoots=[home("StudioProjects"),home("Developer"),home("Projects")]
    @Published var sim=SimulatorInventory(); @Published var sdk:SDKInventory?; @Published var sdkRoot=home("Library/Android/sdk")
    @Published var dockerHost=""; var dockerTarget:(String,String)?
    @Published var found=DiscoveryResult(); @Published var resultMode=false; @Published var scanRoot=home("Downloads")
    private var task:Task<Void,Never>?; private var cancelWork:(()->Void)?
    func cancel(){cancelWork?(); status="Cancellation requested…"}
    func work<T:Sendable>(_ title:String, cancelable:Bool=true, _ job:@escaping @Sendable () throws->T, apply:@escaping (T)->Void) {
        guard !busy else{return}; busy=true; status=title; output=""
        let worker=Task.detached(priority:.userInitiated){try job()}; cancelWork=cancelable ? {worker.cancel()} : nil
        task=Task { do { let data=try await worker.value; try Task.checkCancellation(); status="Done"; apply(data) } catch is CancellationError {status="Cancelled"} catch {status="Failed"; output=errorMessage(error)}; busy=false; cancelWork=nil }
    }
    var canCancel:Bool {cancelWork != nil}
    func scanCaches(){let roots=projectRoots; candidates=[]; selected=[]; work("Scanning known developer caches…",{try Maintenance.discover(home:FileManager.default.homeDirectoryForCurrentUser,projects:roots)}){self.candidates=$0} }
    func trashCaches(_ items:[CleanupItem], permanent:Bool) {
        guard !permanent || UserDefaults.standard.bool(forKey:"allowPermanent") else {status="Enable permanent deletion in Settings first.";return}
        let running=NSWorkspace.shared.runningApplications.compactMap(\.bundleIdentifier)
        if running.contains(where:{$0 == "com.apple.dt.Xcode" || $0 == "com.apple.iphonesimulator" || $0 == "com.google.android.studio"}) {status="Close Xcode, Simulator and Android Studio before cleanup.";return}
        work("Cleaning selected caches…",cancelable:false,{
            var records:[CleanupRecord]=[]
            let action=permanent ? "Permanent cache cleanup" : "Cache cleanup to Trash"
            for item in items {
                guard item.unchanged,item.skipped==0, let fresh=try? Scanner().scan(item.url), fresh.unsafeSkipped==0, fresh.root.allocated==item.size, item.unchanged else {
                    records.append(.init(action:action,target:item.id,outcome:"Skipped",detail:"Changed or incomplete item"));continue
                }
                do {
                    if permanent {try FileManager.default.removeItem(at:item.url)} else {try FileManager.default.trashItem(at:item.url,resultingItemURL:nil)}
                    records.append(.init(action:action,target:item.id,outcome:permanent ? "Removed":"Trashed",estimatedBytes:item.size))
                } catch {records.append(.init(action:action,target:item.id,outcome:"Failed",detail:error.localizedDescription))}
            }
            return records
        }){records in
            CleanupLedger.shared.append(records)
            self.output=records.map{"\($0.outcome): \($0.target) \($0.detail)"}.joined(separator:"\n")
            self.candidates=[]; self.selected=[]
            if records.contains(where:{$0.outcome=="Failed" || $0.outcome=="Skipped"}) {self.status="Completed with skipped or failed items"}
        }
    }
    func loadSim(){work("Reading simulator devices and sizes…",{try NativeTools.simulators()}){self.sim=$0} }
    func changeSim(_ args:[String]) {
        let logsCleanup = args.first == "erase" || args.first == "delete"
        work("Running simctl…",cancelable:false,{
            do {return CleanupRecord(action:"Simulator",target:args.joined(separator:" "),outcome:"Completed",detail:try NativeTools.sim(args))}
            catch {return CleanupRecord(action:"Simulator",target:args.joined(separator:" "),outcome:"Failed",detail:error.localizedDescription)}
        }){r in self.output=r.outcome+": "+r.detail;if r.outcome=="Failed" {self.status="Failed"}; if logsCleanup {CleanupLedger.shared.append([r])};self.sim=SimulatorInventory()}
    }
    func loadSDK(){let root=sdkRoot; sdk=nil; work("Reading installed Android SDK packages…",{try NativeTools.sdk(root)}){self.sdk=$0} }
    func changeSDK(_ p:String,install:Bool){guard let sdk else{return}; work("Running sdkmanager…",cancelable:false,{
        do {return CleanupRecord(action:"Android SDK "+(install ? "install":"uninstall"),target:p,outcome:"Completed",detail:try NativeTools.sdkChange(sdk,p,install:install))}
        catch {return CleanupRecord(action:"Android SDK "+(install ? "install":"uninstall"),target:p,outcome:"Failed",detail:error.localizedDescription)}
        }){r in self.output=r.outcome+": "+r.detail;if r.outcome=="Failed" {self.status="Failed"};if !install {CleanupLedger.shared.append([r])};self.sdk=nil} }
    func dockerScan(){dockerTarget=nil; dockerHost=""; work("Reading local Docker storage…",{let ep=try NativeTools.dockerEndpoint(); let data=try NativeTools.docker(["system","df","-v"],endpoint:ep);return [ep.0,ep.1,data]}){self.dockerTarget=($0[0],$0[1]);self.dockerHost=$0[1];self.output=$0[2]} }
    func dockerPrune(_ args:[String]){guard let endpoint=dockerTarget else{return};work("Cleaning local Docker…",cancelable:false,{
        do {return CleanupRecord(action:"Docker cleanup",target:args.joined(separator:" "),outcome:"Completed",detail:try NativeTools.docker(args,endpoint:endpoint))}
        catch {return CleanupRecord(action:"Docker cleanup",target:args.joined(separator:" "),outcome:"Failed",detail:error.localizedDescription)}
        }){r in CleanupLedger.shared.append([r]);self.output=r.outcome+": "+r.detail;if r.outcome=="Failed" {self.status="Failed"};self.dockerTarget=nil} }
    func discover(duplicates:Bool,days:Int,minMB:Int){let root=scanRoot;found=DiscoveryResult(); resultMode=duplicates;work(duplicates ? "Hashing same-size files…":"Finding old installers and archives…",{try Discovery.scan(root,duplicates:duplicates,days:days,minSize:Int64(minMB)*1024*1024)}){self.found=$0} }
    func trashFile(_ file:FoundFile, keeper:FoundFile?=nil) {
        work("Moving selected file to Trash…",cancelable:false,{
            let action=keeper == nil ? "Old archive cleanup":"Duplicate cleanup"
            do {
                guard file.url.path==file.url.resolvingSymlinksInPath().path, FileStamp.read(file.url)==file.stamp else {throw NSError(domain:"File changed; rescan first",code:1)}
                if let keeper {guard keeper.id != file.id,let a=try Discovery.digest(file),let b=try Discovery.digest(keeper),a==b else {throw NSError(domain:"Matching retained copy could not be verified",code:1)}}
                guard FileStamp.read(file.url)==file.stamp else {throw NSError(domain:"File changed; rescan first",code:1)}
                try FileManager.default.trashItem(at:file.url,resultingItemURL:nil)
                return CleanupRecord(action:action,target:file.id,outcome:"Trashed",estimatedBytes:file.stamp.allocated)
            } catch {return CleanupRecord(action:action,target:file.id,outcome:"Failed",detail:error.localizedDescription)}
        }){r in CleanupLedger.shared.append([r]);self.output=r.outcome+": "+r.target+" "+r.detail; if r.outcome=="Failed" {self.status="Failed"};self.found=DiscoveryResult()}
    }
}

struct PendingAction:Identifiable {let id=UUID();let title:String;let detail:String;let button:String;let run:()->Void}
@MainActor struct ToolsView:View {
    @ObservedObject var model:ToolsModel
    @ObservedObject var history=HistoryStore.shared
    @AppStorage("allowPermanent") private var allowPermanent=false
    @State var page="Cleanup"; @State var filter="All"; @State var pending:PendingAction?; @State var permanent=false
    @State var runtime=""; @State var deviceType=""; @State var simName=""; @State var packageID=""
    @State var days=90; @State var minMB=10; @State var historyPath=""; @State var fromID:UUID?; @State var toID:UUID?
    let pages=["Cleanup","Simulators","Android SDK","Docker","Duplicates","Old archives","APFS","History","Cleanup log"]
    var body:some View {
        VStack(alignment:.leading,spacing:12){
            HStack {VStack(alignment:.leading){Text("Storage Tools").font(.largeTitle.bold()); Text("Review, inspect and reclaim developer storage").foregroundStyle(.secondary)};Spacer();if model.busy {ProgressView().controlSize(.small);Text(model.status).font(.caption);if model.canCancel {Button("Cancel"){model.cancel()}}}}
            Picker("Tool",selection:$page){ForEach(pages,id:\.self){Text($0).tag($0)}}.pickerStyle(.segmented).disabled(model.busy).onChange(of:page){_,_ in model.output="";model.dockerTarget=nil;model.dockerHost=""}
            Group {switch page {case "Cleanup":cleanup;case "Simulators":simulators;case "Android SDK":android;case "Docker":docker;case "Duplicates":files(true);case "Old archives":files(false);case "APFS":apfs;case "Cleanup log":CleanupHistoryView();default:historyView}}.frame(maxWidth:.infinity,maxHeight:.infinity,alignment:.topLeading).disabled(model.busy)
            if !model.output.isEmpty {DisclosureGroup("Command output / cleanup report") {ScrollView{Text(model.output).font(.system(.caption,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}.frame(maxHeight:180)}.padding(8).background(Color.secondary.opacity(0.10),in:RoundedRectangle(cornerRadius:8))}
            Text(model.status).font(.caption).foregroundStyle(.secondary)
        }.padding(18).onChange(of:allowPermanent){_, enabled in if !enabled {permanent=false}}.sheet(item:$pending){ action in VStack(alignment:.leading,spacing:16){Label(action.title,systemImage:"exclamationmark.triangle").font(.title2.bold());ScrollView{Text(action.detail).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)};HStack{Spacer();Button("Cancel"){pending=nil}.keyboardShortcut(.cancelAction);Button(action.button,role:.destructive){pending=nil;action.run()}.buttonStyle(.borderedProminent).tint(.red)}}.padding(24).frame(width:650,height:390) }
    }
    func confirm(_ title:String,_ detail:String,_ button:String="Confirm",_ run:@escaping ()->Void){pending=PendingAction(title:title,detail:detail,button:button,run:run)}
    func header(_ title:String,_ subtitle:String)->some View {VStack(alignment:.leading,spacing:5){Text(title).font(.title2.bold());Text(subtitle).foregroundStyle(.secondary).font(.callout)}}
    var cleanup:some View {
        let categories=["All"]+Set(model.candidates.map(\.category)).sorted(); let rows=model.candidates.filter{filter=="All" || $0.category==filter}; let chosen=model.candidates.filter{model.selected.contains($0.id)}
        return VStack(alignment:.leading,spacing:12){header("Developer Cleanup Center","Nothing is selected automatically. Select routine caches or review device support and project builds individually. Quit development tools and active builds first.")
            HStack{Button("Scan Developer Caches"){filter="All";model.scanCaches()}.buttonStyle(.borderedProminent);Button("Add Project Folder…"){if let u=folderPicker(), !model.projectRoots.contains(u){model.projectRoots.append(u)}};Spacer();Picker("Category",selection:$filter){ForEach(categories,id:\.self){Text($0).tag($0)}}.frame(width:220)}
            DisclosureGroup("Flutter project roots (search up to 7 levels)"){ForEach(model.projectRoots,id:\.path){u in HStack{Text(u.path).font(.caption);Spacer();Button("Remove"){model.projectRoots.removeAll{$0==u}}}}}
            HStack{Button("Select routine caches"){model.selected.formUnion(rows.filter{$0.skipped==0 && $0.category != "iOS DeviceSupport" && $0.category != "Flutter projects" && $0.title != "Dart / Flutter Pub cache"}.map(\.id))};Button("Clear selection"){model.selected=[]};Spacer();Text("\(chosen.count) selected · \(fmt(chosen.reduce(0){$0+$1.size}))").font(.headline.monospacedDigit())}
            List(rows){ item in HStack(alignment:.top){Toggle("",isOn:Binding(get:{model.selected.contains(item.id)},set:{if $0 {model.selected.insert(item.id)}else{model.selected.remove(item.id)}})).toggleStyle(.checkbox).labelsHidden().disabled(item.skipped>0); VStack(alignment:.leading,spacing:3){Text(item.title).font(.headline);Text(item.category+" · "+item.note).font(.caption).foregroundStyle(.secondary);Text(item.id).font(.caption.monospaced()).textSelection(.enabled);if item.skipped>0{Text("\(item.skipped) skipped paths; cleanup disabled for this item.").font(.caption).foregroundStyle(.orange)}};Spacer();Text(fmt(item.size)).monospacedDigit();Button{reveal(item.url)}label:{Image(systemName:"folder")}.buttonStyle(.borderless)}}
            HStack{Toggle("Permanently delete instead of Trash",isOn:$permanent).toggleStyle(.checkbox).disabled(!allowPermanent).help("Enable permanent deletion in Settings first.");Spacer();Button(permanent ? "Review Permanent Cleanup…":"Review Move to Trash…"){let p=permanent;confirm("Review \(chosen.count) cache folders",(p ? "Permanent deletion cannot be undone.":"Files go to Trash; space is reclaimed only after you empty Trash.")+"\nClose development tools. Rebuilds/downloads may be required. Sizes are estimates.\n\n"+chosen.map{"\(fmt($0.size))  \($0.id)"}.joined(separator:"\n"),p ? "Delete selected":"Move to Trash"){model.trashCaches(chosen,permanent:p)}}.disabled(chosen.isEmpty).buttonStyle(.borderedProminent)}
        }
    }
    var simulators:some View {VStack(alignment:.leading,spacing:12){header("iOS Simulator Management","Keep the runtime and devices you use. Erase resets test data; delete removes the virtual device.");HStack{Button("Refresh devices"){model.loadSim()}.buttonStyle(.borderedProminent);Button("Delete unavailable…"){confirm("Delete unavailable simulators","Removes all simulator devices with missing runtimes and their test data.","Delete unavailable"){model.changeSim(["delete","unavailable"])}};Spacer();Button("Open Xcode"){NSWorkspace.shared.open(URL(fileURLWithPath:"/Applications/Xcode.app"))}}
        List(model.sim.devices){s in HStack{VStack(alignment:.leading){Text(s.name).font(.headline);Text("\(s.runtime) · \(s.state) · \(s.available ? "Available":"Unavailable")").font(.caption).foregroundStyle(.secondary);Text(s.id).font(.caption.monospaced())};Spacer();Text(s.size.map(fmt) ?? "—").monospacedDigit();Button("Shutdown"){model.changeSim(["shutdown",s.id])}.disabled(s.state != "Booted");Button("Erase…"){confirm("Reset \(s.name)","Deletes all apps and test data on \(s.id). The simulator remains installed.","Erase"){model.changeSim(["erase",s.id])}}.disabled(s.state != "Shutdown" || !s.available);Button("Delete…"){confirm("Delete \(s.name)","Removes virtual device \(s.id) and all its data. Does not delete the runtime.","Delete"){model.changeSim(["delete",s.id])}}.disabled(s.state != "Shutdown")}}
        GroupBox("Installed runtimes (manage downloads/removal in Xcode Settings → Components)"){Text(model.sim.details.isEmpty ? "Refresh to inspect runtimes.":model.sim.details).frame(maxWidth:.infinity,alignment:.leading).font(.caption).textSelection(.enabled)}
        HStack{TextField("New simulator name",text:$simName).frame(width:160);Picker("Device",selection:$deviceType){Text("Choose device").tag("");ForEach(model.sim.types){Text($0.name).tag($0.id)}};Picker("Runtime",selection:$runtime){Text("Choose runtime").tag("");ForEach(model.sim.runtimes){Text($0.name).tag($0.id)}};Button("Create"){model.changeSim(["create",simName,deviceType,runtime])}.disabled(simName.trimmingCharacters(in:.whitespaces).isEmpty || !model.sim.types.contains{$0.id==deviceType} || !model.sim.runtimes.contains{$0.id==runtime})}
    }}
    var android:some View {VStack(alignment:.leading,spacing:12){header("Android SDK & NDK Manager","Uses the installed sdkmanager. Removing a package may break projects that require its exact version. Stop builds and emulators first.");HStack{Button("Refresh packages"){model.loadSDK()}.buttonStyle(.borderedProminent);Button("Choose SDK…"){if let u=folderPicker(){model.sdkRoot=u;model.sdk=nil}};Text(model.sdkRoot.path).font(.caption).textSelection(.enabled);Spacer()}
        List(model.sdk?.packages ?? []){p in HStack{VStack(alignment:.leading){Text(p.id).font(.headline);Text(p.version+" · "+p.description).font(.caption).foregroundStyle(.secondary)};Spacer();Text(p.size.map(fmt) ?? "—").monospacedDigit();Button("Uninstall…"){confirm("Uninstall Android package",p.id+"\n\nThis removes the installed SDK package and may break builds or emulators. Reinstall with sdkmanager if needed.","Uninstall"){model.changeSDK(p.id,install:false)}}}}
        HStack{TextField("Package ID, e.g. ndk;28.2.13676358",text:$packageID);Button("Install…"){let p=packageID;confirm("Install Android package",p+"\nDownloads from Android SDK repositories. Accept missing licenses in Android Studio first.","Install"){model.changeSDK(p,install:true)}}.disabled(model.sdk==nil || !NativeTools.validPackage(packageID))};Text("Refresh after an install or uninstall. SDK Manager may require Java or accepted licenses.").font(.caption).foregroundStyle(.secondary)
    }}
    var docker:some View {VStack(alignment:.leading,spacing:14){header("Docker Storage","Local Docker socket only. Never automatically removes containers, volumes or networks.");HStack{Button("Inspect Docker disk usage"){model.dockerScan()}.buttonStyle(.borderedProminent);Text(model.dockerHost).font(.caption.monospaced());Spacer()};GroupBox("Cleanup actions"){VStack(alignment:.leading,spacing:12){Button("Prune dangling images…"){confirm("Prune dangling Docker images","Endpoint: \(model.dockerHost)\nRemoves dangling images not referenced by containers. Docker may need to rebuild images.","Prune images"){model.dockerPrune(["image","prune","--force"])}};Button("Prune dangling build cache…"){confirm("Prune Docker build cache","Endpoint: \(model.dockerHost)\nRemoves dangling build cache. Future builds may be slower. Does not prune volumes.","Prune cache"){model.dockerPrune(["builder","prune","--force"])}}}.frame(maxWidth:.infinity,alignment:.leading).padding(6)}.disabled(model.dockerTarget==nil);ScrollView{Text(model.output.isEmpty ? "Inspect to see images, containers, local volumes and build cache.":model.output).font(.system(.caption,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)};Text("Docker Desktop may not immediately shrink its sparse disk image. The displayed reclaimable bytes are estimates.").font(.caption).foregroundStyle(.secondary)}}
    func files(_ duplicates:Bool)->some View {VStack(alignment:.leading,spacing:12){header(duplicates ? "Duplicate File Detection":"Old installers & archives",duplicates ? "Groups same-size files by full SHA-256 content hash. Hard links are counted once. Reading files may trigger downloads from some cloud providers.":"Find old DMG, ZIP, PKG, XIP and ISO files by modification date. Review before moving to Trash.");HStack{Button("Choose Folder…"){if let u=folderPicker(){model.scanRoot=u}};Text(model.scanRoot.path).font(.caption).lineLimit(1);Spacer();Stepper("Min \(minMB) MB",value:$minMB,in:1...1000,step:1).fixedSize();if !duplicates{Stepper("Age \(days) days",value:$days,in:7...730,step:7).fixedSize()};Button("Scan"){model.discover(duplicates:duplicates,days:days,minMB:minMB)}.buttonStyle(.borderedProminent)}
        if model.resultMode==duplicates {Text("Skipped: \(model.found.skipped) · \(duplicates ? "\(model.found.duplicates.count) duplicate groups":"\(model.found.archives.count) files")").font(.caption);if duplicates {List{ForEach(model.found.duplicates){g in Section("\(g.files.count) identical files · extra allocated \(fmt(g.extra))"){ForEach(g.files){f in fileRow(f,keeper:g.files.first,duplicate:true)}}}}}else{List(model.found.archives){f in fileRow(f,keeper:nil,duplicate:false)}}}else{Spacer()}
        Text("Trash does not reclaim disk space until emptied. APFS clones may reduce actual savings. Rescan after a change.").font(.caption).foregroundStyle(.secondary)
    }}
    func fileRow(_ f:FoundFile,keeper:FoundFile?,duplicate:Bool)->some View {HStack{VStack(alignment:.leading){Text(f.url.lastPathComponent).font(.headline);Text(f.id).font(.caption).textSelection(.enabled);Text(f.stamp.modified.formatted(date:.abbreviated,time:.omitted)).font(.caption).foregroundStyle(.secondary)};Spacer();Text(fmt(f.stamp.allocated)).monospacedDigit();Button("Reveal"){reveal(f.url)};if keeper?.id==f.id{Text("Retained copy").foregroundStyle(.secondary)}else{Button("Trash…"){confirm("Move file to Trash",f.id+(duplicate ? "\n\nRetained copy: \(keeper?.id ?? "")\nContent will be verified again before moving.":"\n\nEnsure you no longer need this installer or archive."),"Move to Trash"){model.trashFile(f,keeper:keeper)}}}}}
    var apfs:some View {VStack(alignment:.leading,spacing:12){header("APFS Snapshot Information","Read-only APFS and Time Machine inspection. Snapshots can keep deleted blocks alive; no snapshot deletion is offered.");HStack{Button("Refresh snapshots"){model.work("Reading APFS snapshots…",{try NativeTools.snapshots()}){model.output=$0}}.buttonStyle(.borderedProminent);Button("Open Disk Utility"){NSWorkspace.shared.open(URL(fileURLWithPath:"/System/Applications/Utilities/Disk Utility.app"))}};ScrollView{Text(model.output.isEmpty ? "Refresh to inspect Data and System volumes.":model.output).font(.system(.caption,design:.monospaced)).textSelection(.enabled).frame(maxWidth:.infinity,alignment:.leading)}}}
    var historyView: some View {
        let paths = Set(history.entries.map(\.path)).sorted()
        let entries = history.entries.filter { $0.path == historyPath }
        let before = entries.first { $0.id == fromID }
        let after = entries.first { $0.id == toID }
        return VStack(alignment: .leading, spacing: 12) {
            header("Storage History & Comparison", "Completed folder scans are saved locally (latest 200). Compare the same scan root at two dates; no automatic full-disk rescans.")
            if !history.error.isEmpty { Text(history.error).foregroundStyle(.orange) }
            Picker("Location", selection: $historyPath) {
                Text("Choose scan root").tag("")
                ForEach(paths, id: \.self) { Text($0).tag($0) }
            }
            .onChange(of: historyPath) { _, _ in
                let matching = history.entries.filter { $0.path == historyPath }
                fromID = matching.last?.id
                toID = matching.first?.id
            }
            HStack {
                historyDatePicker("Before", selection: $fromID, entries: entries)
                historyDatePicker("After", selection: $toID, entries: entries)
            }
            if let before, let after {
                historyComparison(before, after)
            } else {
                historyList(entries)
            }
            Button("Reveal history file") { reveal(history.url) }
                .disabled(history.entries.isEmpty)
        }
    }
    private func historyDatePicker(_ title: String, selection: Binding<UUID?>, entries: [HistoryEntry]) -> some View {
        Picker(title, selection: selection) {
            Text("Select").tag(nil as UUID?)
            ForEach(entries) { entry in
                Text(entry.date.formatted()).tag(Optional(entry.id))
            }
        }
    }
    private func historyList(_ entries: [HistoryEntry]) -> some View {
        List(entries) { entry in
            HStack {
                Text(entry.date.formatted())
                Spacer()
                Text(fmt(entry.allocated))
                Text("Free " + fmt(entry.free))
            }
        }
    }
    private func historyComparison(_ before: HistoryEntry, _ after: HistoryEntry) -> some View {
        let previous = before.folders
        let current = after.folders
        let allKeys = Set(previous.keys).union(current.keys)
        let keys = allKeys.sorted { lhs, rhs in
            let left = (current[lhs] ?? 0) - (previous[lhs] ?? 0)
            let right = (current[rhs] ?? 0) - (previous[rhs] ?? 0)
            if abs(left) == abs(right) { return lhs < rhs }
            return abs(left) > abs(right)
        }
        let change = after.allocated - before.allocated
        let sign = change >= 0 ? "+" : "−"
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Before: " + fmt(before.allocated))
                Text("After: " + fmt(after.allocated))
                Text("Change: " + sign + fmt(abs(change))).font(.headline)
                Spacer()
            }
            Text("Skipped paths: \(before.skipped) → \(after.skipped). Coverage may differ.")
                .font(.caption).foregroundStyle(.secondary)
            List(keys, id: \.self) { key in
                historyChangeRow(key, previous: previous[key] ?? 0, current: current[key] ?? 0)
            }
        }
    }
    private func historyChangeRow(_ key: String, previous: Int64, current: Int64) -> some View {
        let change = current - previous
        let sign = change >= 0 ? "+" : "−"
        return HStack {
            Text(key)
            Spacer()
            Text(fmt(previous))
            Text("→")
            Text(fmt(current))
            Text(sign + fmt(abs(change)))
                .monospacedDigit()
                .foregroundStyle(change > 0 ? Color.orange : Color.secondary)
        }
    }
}
#endif
