import AppKit
import SwiftUI

@main
struct AgenticiousApp: App {
    @Environment(\.openWindow) private var openWindow
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var store = SessionStore(registersHotkeys: true)

    init() {
        SingleInstance.handOverIfAlreadyRunning()
        Self.importUnbundledSettings()
        Self.importSettingsFromAgentDeck()
    }

    private static func importUnbundledSettings() {
        let defaults = UserDefaults.standard
        guard Bundle.main.bundleIdentifier == "com.agenticious.app",
              !defaults.bool(forKey: "importedUnbundledSettings") else { return }
        for (key, value) in defaults.persistentDomain(forName: "Agenticious") ?? [:] {
            if defaults.object(forKey: key) == nil { defaults.set(value, forKey: key) }
        }
        defaults.set(true, forKey: "importedUnbundledSettings")
    }

    /// The app was called AgentDeck, and a bare executable's defaults domain is its name, so settings saved
    /// before the rename live in AgentDeck.plist. Copy them over once so favorites survive.
    private static func importSettingsFromAgentDeck() {
        let defaults = UserDefaults.standard
        guard !defaults.bool(forKey: "importedAgentDeckSettings"), let old = UserDefaults(suiteName: "AgentDeck") else { return }
        for key in ["favoriteProjects", "lastAgent", "useWorktree"] where defaults.object(forKey: key) == nil {
            if let value = old.object(forKey: key) { defaults.set(value, forKey: key) }
        }
        defaults.set(true, forKey: "importedAgentDeckSettings")
    }

    var body: some Scene {
        Window("Agenticious", id: "main") {
            MainView()
                .agenticiousEnvironment(store)
                .frame(minWidth: 960, minHeight: 600)
        }
        .defaultSize(width: 1400, height: 880)
        .windowStyle(.hiddenTitleBar)
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Summon agent") { store.composer = Composer(project: store.composerProject) }
                    .keyboardShortcut("n")
            }
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    store.selection = .updates
                    openWindow(id: "main")
                    store.updates.checkAll()
                }
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { store.selection = .settings }
                    .keyboardShortcut(",")
            }
            TextSizeCommands()
        }

        MenuBarExtra {
            MenuBarContent()
                .environmentObject(store.usage)
                .environmentObject(store.clients)
                .textScaled().themed()
        } label: {
            HStack(spacing: 4) {
                Image(nsImage: AgenticiousMenuIcon.image)
                if store.attentionCount > 0 { Text("\(store.attentionCount)") }
            }
            .modifier(NotificationNavigation(store: store, notifications: store.notifications))
            .accessibilityLabel("Agenticious, \(store.attentionCount) agents need attention")
        }
        .menuBarExtraStyle(.window)
    }
}

extension View {
    /// Everything the app's views read from the environment, for the main window and the floating Summon window alike.
    @MainActor
    func agenticiousEnvironment(_ store: SessionStore) -> some View {
        environmentObject(store)
            .environmentObject(store.clients)
            .environmentObject(store.notifications)
            .environmentObject(store.usage)
            .environmentObject(store.modelNews)
            .environmentObject(store.diagnostics)
            .environmentObject(store.presets)
            .environmentObject(store.promptHistory)
            .environmentObject(store.skillLocations)
            .environmentObject(store.summon)
            .environmentObject(store.updates)
            .environmentObject(store.updater)
            .textScaled().themed()
    }
}

/// `swift run` produces a bare executable, not an .app bundle; this makes it behave like a regular foreground app.
final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        NSApp.applicationIconImage = Bundle.module.url(forResource: "BundleIcon", withExtension: "png").flatMap(NSImage.init(contentsOf:))
        NSApp.activate(ignoringOtherApps: true)
        TextScale.acceptCommandEquals()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}

private struct NotificationNavigation: ViewModifier {
    let store: SessionStore
    @ObservedObject var notifications: AgentNotifications
    @Environment(\.openWindow) private var openWindow

    func body(content: Content) -> some View {
        content.onReceive(notifications.$requestedUpdates) { requested in
            guard requested else { return }
            Task { @MainActor in
                store.selection = .updates
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
                notifications.requestedUpdates = false
            }
        }
        .onReceive(notifications.$requestedSession) { id in
            guard let id else { return }
            Task { @MainActor in
                if store.session(id) != nil { store.selection = .session(id) }
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
                notifications.requestedSession = nil
            }
        }
    }
}

/// Two copies would share one database and one socket: the second couldn't hear its agents and would overwrite the
/// first's saves. Opening the app again brings the running copy forward instead.
enum SingleInstance {
    static func handOverIfAlreadyRunning() {
        guard let identifier = Bundle.main.bundleIdentifier,
              ProcessInfo.processInfo.environment["AGENTICIOUS_ALLOW_SECOND_COPY"] == nil,
              let running = NSRunningApplication.runningApplications(withBundleIdentifier: identifier)
                .first(where: { $0.processIdentifier != getpid() && !$0.isTerminated }) else { return }
        running.activate()
        exit(0)
    }
}
