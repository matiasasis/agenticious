import AppKit

/// A check that repeats while Agenticious is the active app, at an interval chosen in Preferences.
enum BackgroundCheck: String, CaseIterable, Identifiable {
    case providers
    case usage
    case models
    case worktrees

    var id: String { rawValue }

    var title: String {
        switch self {
        case .providers: "Provider connections"
        case .usage: "Usage limits"
        case .models: "New models"
        case .worktrees: "Work to review"
        }
    }

    var detail: String {
        switch self {
        case .providers: "Sign-in and MCP server status for the coding agents you use, shown in the Providers button."
        case .usage: "Codex limits and today's Claude tokens, read from local session logs. Claude limits also update whenever a Claude agent started here replies."
        case .worktrees: "Check Git worktrees in favorite and past projects for uncommitted changes and local commits. Skips checkouts in use by agents. Only you can start an investigation."
        case .models: "Lets you know when the coding agents you use add a model, and marks it New in the Summon window. Claude Code and Codex fetch their model lists themselves each time they run; this reads what they found."
        }
    }

    var reason: String {
        switch self {
        case .providers: "Servers and sign-ins rarely change, and each check runs the provider CLIs."
        case .usage: "Codex usage moves quickly while agents run, and reading the logs is cheap."
        case .worktrees: "Checking large projects can take time."
        case .models: "New models come out every few weeks, and checking only reads files already on your Mac."
        }
    }

    /// In seconds; 0 means only when you press Refresh.
    var options: [TimeInterval] {
        switch self {
        case .providers: [3600, 3 * 3600, 6 * 3600, 12 * 3600, 24 * 3600, 0]
        case .usage: [60, 5 * 60, 15 * 60, 30 * 60, 3600]
        case .worktrees: [0, 6 * 3600, 86_400, 7 * 86_400]
        case .models: [3600, 6 * 3600, 24 * 3600]
        }
    }

    var recommended: TimeInterval {
        switch self {
        case .providers: 6 * 3600
        case .usage: 5 * 60
        case .models: 3600
        case .worktrees: 0
        }
    }

    var defaultsKey: String { rawValue + "RefreshInterval" }

    func interval(in defaults: UserDefaults = .standard) -> TimeInterval {
        defaults.object(forKey: defaultsKey) as? TimeInterval ?? recommended
    }

    func isDue(lastChecked: Date?, now: Date = Date(), defaults: UserDefaults = .standard) -> Bool {
        let interval = interval(in: defaults)
        guard interval > 0 else { return false }
        guard let lastChecked else { return true }
        return now.timeIntervalSince(lastChecked) >= interval
    }

    static func label(for interval: TimeInterval) -> String {
        switch Int(interval) {
        case 0: "Only when I press Refresh"
        case 60: "Every minute"
        case 3600: "Every hour"
        case 86_400: "Once a day"
        case 604_800: "Once a week"
        case let seconds where seconds % 3600 == 0: "Every \(seconds / 3600) hours"
        case let seconds: "Every \(seconds / 60) minutes"
        }
    }
}

/// Runs background checks only while Agenticious is the active app. Coming back runs anything older than its
/// interval right away; switching back and forth in between doesn't.
@MainActor
final class BackgroundRefresh {
    struct Job {
        let check: BackgroundCheck
        let lastChecked: () -> Date?
        let run: () -> Void
    }

    private let jobs: [Job]
    private let defaults: UserDefaults
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []

    init(jobs: [Job], defaults: UserDefaults = .standard) {
        self.jobs = jobs
        self.defaults = defaults
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.resume() }
            },
            center.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor in self?.pause() }
            },
        ]
        if NSApp?.isActive == true { resume() }
    }

    func runDueChecks(now: Date = Date()) {
        for job in jobs where job.check.isDue(lastChecked: job.lastChecked(), now: now, defaults: defaults) {
            job.run()
        }
    }

    /// Ticks well below the shortest interval, so a newly picked interval applies within half a minute.
    private func resume() {
        runDueChecks()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 30, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.runDueChecks() }
        }
    }

    private func pause() {
        timer?.invalidate()
        timer = nil
    }
}
