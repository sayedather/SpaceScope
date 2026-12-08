#if os(macOS)
import SwiftUI
import AppKit
import Combine

struct DiskStatus {
    var total:Int64=0; var free:Int64=0
    static func read()->Self {
        let url=URL(fileURLWithPath:"/System/Volumes/Data")
        guard let v=try? url.resourceValues(forKeys:[.volumeTotalCapacityKey,.volumeAvailableCapacityKey]) else{return .init()}
        return .init(total:Int64(v.volumeTotalCapacity ?? 0),free:Int64(v.volumeAvailableCapacity ?? 0))
    }
    var freeText:String {total>0 ? ByteCountFormatter.string(fromByteCount:free,countStyle:.file):"Unknown"}
}
@MainActor struct StorageMenuLabel:View {
    @ObservedObject var monitor=StorageMonitor.shared
    var body:some View {Label(monitor.disk.freeText,systemImage:"internaldrive")}
}
@MainActor struct StorageMenu:View {
    @Environment(\.openWindow) private var openWindow
    @ObservedObject var monitor=StorageMonitor.shared
    @ObservedObject var updates=UpdateService.shared
    var body:some View {
        Text("SpaceScope · Macintosh HD")
        Text("Available: \(monitor.disk.freeText)")
        Text("Capacity: \(ByteCountFormatter.string(fromByteCount:monitor.disk.total,countStyle:.file))")
        Text(monitor.message)
        if let url=updates.releaseURL, let version=updates.availableVersion { Link("Update "+version,destination:url) }
        Divider()
        Button("Refresh"){monitor.refresh()}
        Button("Open SpaceScope"){openWindow(id:"main");NSApp.activate(ignoringOtherApps:true)}
        Button("Check for Updates…"){openWindow(id:"updates");NSApp.activate(ignoringOtherApps:true);Task {await updates.check(manual:true)}}
        SettingsLink { Text("Settings…") }
        Button("About SpaceScope"){openWindow(id:"about");NSApp.activate(ignoringOtherApps:true)}
        Divider()
        Button("Quit SpaceScope"){NSApp.terminate(nil)}
    }
}
#endif
