#if os(macOS)
import SwiftUI
import AppKit
import SpaceCore
import UserNotifications

@MainActor struct PreferencesView: View {
    @AppStorage("recordScans") private var recordScans = true
    @AppStorage("largestFirst") private var largestFirst = false
    @AppStorage("allowPermanent") private var allowPermanent = false
    @AppStorage("showStorageMenu") private var showStorageMenu = true
    @AppStorage("storageAlerts") private var storageAlerts = false
    @AppStorage("alertThresholdGB") private var threshold = 25
    @AppStorage("automaticUpdateChecks") private var automaticUpdates = false
    @AppStorage("updateRepository") private var repository = "sayedather/SpaceScope"
    @ObservedObject var updates = UpdateService.shared
    @ObservedObject var monitor = StorageMonitor.shared
    var body: some View {
        TabView {
            Form {
                Section("Scanning") {
                    Toggle("Save completed scans to storage history", isOn: $recordScans)
                    Toggle("Default to largest files when opening a window", isOn: $largestFirst)
                }
                Section("Cleanup") {
                    Toggle("Allow permanent cache deletion", isOn: $allowPermanent)
                    Text("Trash is always the default for a new cleanup screen. Confirmation is required for every destructive action.").font(.caption).foregroundStyle(.secondary)
                }
                Section("Menu bar") { Toggle("Show storage monitor", isOn: $showStorageMenu) }
            }.formStyle(.grouped).tabItem { Label("General", systemImage: "gearshape") }
            Form {
                Toggle("Enable low-storage notifications", isOn: $storageAlerts)
                Stepper("Alert below \(threshold) GB", value: $threshold, in: 5...200, step: 5)
                Text("Checks the Data volume every minute while SpaceScope is running. One alert per low-space episode; no cleanup is triggered.").font(.caption).foregroundStyle(.secondary)
                Text(monitor.message).foregroundStyle(.secondary)
                Button("Check available storage now") { monitor.refresh() }
            }.formStyle(.grouped).tabItem { Label("Alerts", systemImage: "bell") }
            Form {
                TextField("GitHub owner/repository", text: $repository)
                Text("Use a public repository with stable releases tagged vMAJOR.MINOR.PATCH. The default is a proposed repository name, not a published release feed.").font(.caption).foregroundStyle(.secondary)
                Toggle("Automatically check for updates", isOn: $automaticUpdates)
                Button("Check for Updates Now") { Task { await updates.check(manual: true) } }.disabled(updates.checking)
                Text(updates.status).foregroundStyle(.secondary).textSelection(.enabled)
                if let url = updates.releaseURL { Link("Open latest release on GitHub", destination: url) }
                Text("Checks only release metadata. Installation is manual from the release's DMG; no code is downloaded or executed automatically.").font(.caption).foregroundStyle(.secondary)
            }.formStyle(.grouped).tabItem { Label("Updates", systemImage: "arrow.triangle.2.circlepath") }
        }.padding(12).frame(width: 570, height: 340)
            .onChange(of: storageAlerts) { _, enabled in if enabled { monitor.requestPermission() } else { monitor.refresh() } }
            .onChange(of: threshold) { _, _ in monitor.refresh() }
            .onChange(of: automaticUpdates) { _, enabled in if enabled { Task { _ = try? await UNUserNotificationCenter.current().requestAuthorization(options:[.alert,.sound]); await updates.check(manual:false) } } }
    }
}

@MainActor final class StorageMonitor: ObservableObject {
    static let shared = StorageMonitor()
    @Published var disk = DiskStatus.read()
    @Published var message = "Storage monitoring is ready."
    private var alerted = false
    private var timer: Timer?
    func start() {
        guard timer == nil else { return }
        refresh()
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in Task { @MainActor in StorageMonitor.shared.refresh() } }
    }
    func requestPermission() {
        Task {
            do {
                let allowed = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])
                message = allowed ? "Notifications enabled." : "Notifications not authorized. Check System Settings → Notifications."
                alerted = false
                if allowed { refresh() }
            } catch { message = error.localizedDescription }
        }
    }
    func refresh() {
        disk = .read()
        guard disk.total > 0 else { message = "Storage capacity unavailable."; return }
        let defaults = UserDefaults.standard
        let threshold = max(5, min(200, defaults.object(forKey:"alertThresholdGB") as? Int ?? 25))
        let limit = Int64(threshold) * 1_000_000_000
        guard defaults.bool(forKey: "storageAlerts") else { alerted=false; message="Alerts are disabled. Available: \(disk.freeText)"; return }
        if disk.free >= limit { alerted = false; message = "Available: \(disk.freeText). Above alert threshold."; return }
        message = "Low storage: \(disk.freeText) available (threshold \(threshold) GB)."
        guard !alerted else { return }
        alerted = true
        let content = UNMutableNotificationContent()
        content.title = "SpaceScope: Low storage"
        content.body = message
        content.sound = .default
        UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: "SpaceScope.lowStorage", content: content, trigger: nil)) { error in
            if let error { Task { @MainActor in StorageMonitor.shared.message = "Notification failed: \(error.localizedDescription)" } }
        }
    }
}

@MainActor final class UpdateService: ObservableObject {
    static let shared = UpdateService()
    @Published var checking = false
    @Published var status = "Not checked yet."
    @Published var releaseURL: URL?
    @Published var availableVersion: String?
    private var timer: Timer?
    private var lastChecked = Date.distantPast
    private var checkedRepo = ""
    private struct Release: Decodable { let tag_name: String; let draft: Bool; let prerelease: Bool }
    func start() {
        guard timer == nil else { return }
        Task { await check(manual: false) }
        timer = Timer.scheduledTimer(withTimeInterval: 3600, repeats: true) { _ in Task { @MainActor in await UpdateService.shared.check(manual: false) } }
    }
    func check(manual: Bool) async {
        guard !checking else { return }
        let defaults = UserDefaults.standard
        guard manual || defaults.bool(forKey: "automaticUpdateChecks") else { return }
        guard let repo = ReleaseSupport.repository(defaults.string(forKey: "updateRepository") ?? "sayedather/SpaceScope") else { status = "Enter a valid GitHub owner/repository in Settings."; return }
        if !manual, checkedRepo == repo, Date().timeIntervalSince(lastChecked) < 86400 { return }
        checking=true; releaseURL=nil; availableVersion=nil; status="Checking \(repo)…"
        defer { checking=false }
        do {
            var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!)
            request.timeoutInterval = 20
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("SpaceScope", forHTTPHeaderField: "User-Agent")
            let (data,response) = try await URLSession.shared.data(for:request)
            guard let http=response as? HTTPURLResponse, http.statusCode == 200 else {
                let code=(response as? HTTPURLResponse)?.statusCode ?? 0
                status=code == 404 ? "Repository or stable release not found. Publish a public GitHub release first." : "GitHub returned HTTP \(code). Try again later."
                return
            }
            let release=try JSONDecoder().decode(Release.self,from:data)
            guard !release.draft, !release.prerelease, ReleaseSupport.version(release.tag_name) != nil else { status="No supported stable version tag."; return }
            let current=Bundle.main.object(forInfoDictionaryKey:"CFBundleShortVersionString") as? String ?? "2.1.0"
            guard ReleaseSupport.version(current) != nil else { status="Installed version is not valid."; return }
            lastChecked=Date(); checkedRepo=repo
            if ReleaseSupport.newer(release.tag_name,than:current) {
                availableVersion=release.tag_name
                releaseURL=URL(string:"https://github.com/\(repo)/releases/latest")
                status="Update available: \(release.tag_name) (installed \(current))."
                if !manual {
                    let content=UNMutableNotificationContent(); content.title="SpaceScope update available"; content.body="\(release.tag_name) is available. Open SpaceScope Settings → Updates to view the release."
                    UNUserNotificationCenter.current().add(UNNotificationRequest(identifier:"SpaceScope.update",content:content,trigger:nil),withCompletionHandler:nil)
                }
            } else { status="You're up to date (\(current))." }
        } catch { status="Update check failed: \(error.localizedDescription)" }
    }
}

@MainActor struct UpdateStatusView: View {
    @ObservedObject var updates = UpdateService.shared
    var body: some View {
        VStack(alignment:.leading,spacing:12) {
            Text("Software Updates").font(.title2.bold())
            Text(updates.status).textSelection(.enabled)
            if updates.checking { ProgressView() }
            if let url=updates.releaseURL { Link("Download from GitHub Releases",destination:url) }
            HStack { Button("Check Again") { Task { await updates.check(manual:true) } }.disabled(updates.checking); SettingsLink { Text("Settings…") } }
        }.padding(24).frame(width:440)
    }
}

@MainActor final class Lifecycle: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        UNUserNotificationCenter.current().delegate=self
        StorageMonitor.shared.start(); UpdateService.shared.start()
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) { completionHandler([.banner,.sound]) }
}
#endif
