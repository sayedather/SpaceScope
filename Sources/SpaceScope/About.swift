#if os(macOS)
import SwiftUI
import AppKit

/// A single About window, available from the main application menu and the menu bar extra.
@MainActor struct AboutCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About SpaceScope") {
                openWindow(id: "about")
                NSApp.activate(ignoringOtherApps: true)
            }
            Button("Check for Updates…") { openWindow(id:"updates"); Task { await UpdateService.shared.check(manual:true) } }
        }
    }
}

struct AboutView: View {
    private var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "2.1.0"
    }

    private var build: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "24"
    }

    var body: some View {
        VStack(spacing: 14) {
            Image(nsImage: NSApplication.shared.applicationIconImage)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .frame(width: 112, height: 112)
                .accessibilityHidden(true)

            VStack(spacing: 4) {
                Text("SpaceScope")
                    .font(.system(size: 29, weight: .bold))
                Text("Version \(version) (\(build))")
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.secondary)
                Text("Storage intelligence for your Mac")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }

            Divider()
                .padding(.vertical, 4)

            VStack(spacing: 5) {
                Text("Designed & developed by")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("Syed Ather")
                    .font(.title3.weight(.semibold))
            }

            VStack(spacing: 9) {
                Link(destination: URL(string: "https://www.atherakber.com")!) {
                    Label("www.atherakber.com", systemImage: "globe")
                }
                Link(destination: URL(string: "https://github.com/sayedather")!) {
                    Label("GitHub · sayedather", systemImage: "chevron.left.forwardslash.chevron.right")
                }
            }
            .font(.callout)

            Divider()
                .padding(.vertical, 4)

            VStack(spacing: 5) {
                Text("A SmartHub Project")
                    .font(.headline)
                Text("© 2026–2027 Syed Ather")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 42)
        .padding(.vertical, 28)
        .frame(width: 390)
        .multilineTextAlignment(.center)
    }
}
#endif
