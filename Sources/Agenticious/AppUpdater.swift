import AppKit
import OSLog
import Sparkle

private let log = Logger(subsystem: "com.agenticious.app", category: "updates")

/// When a downloaded update may restart the app on its own: once nothing would be cut off, and has stayed so a while.
struct UpdateRestartPolicy: Equatable {
    /// How long the app has to stay idle, so an agent between two turns, or a reply about to be sent, isn't cut off.
    var quietPeriod: TimeInterval = 120
    /// How long the "Restarting to update" notice shows before the restart, with Not now beside it.
    var warning: TimeInterval = 60

    /// Whether `version` restarts on its own once idle: the setting is on, or Install when agents finish chose this
    /// version, and Not now hasn't put it off until the next quit.
    static func waitsForAgents(_ version: String, setting: Bool, requested: String?, postponed: String?) -> Bool {
        version != postponed && (setting || version == requested)
    }

    enum Step: Equatable {
        case wait
        case warn(until: Date)
        case restart
    }

    /// What to do now. `idleSince` is when the app last became idle (nil while busy); `warningUntil` is the end of a
    /// notice already showing.
    func step(at now: Date, idleSince: Date?, warningUntil: Date?) -> Step {
        guard let idleSince else { return .wait }
        if let warningUntil { return now >= warningUntil ? .restart : .warn(until: warningUntil) }
        return now.timeIntervalSince(idleSince) >= quietPeriod ? .warn(until: now.addingTimeInterval(warning)) : .wait
    }
}

/// Sparkle checks the release feed, downloads a new version in the background and installs it when the app quits.
/// Agenticious holds the restart that installs it: Restart now, or, by default, once no agent is working.
/// An update found by a check you started downloads the same way when you choose Install when agents finish.
@MainActor
final class AppUpdater: NSObject, ObservableObject {
    enum State: Equatable {
        case idle
        /// Downloading in the background after Install when agents finish; then `ready`.
        case downloading(version: String)
        /// Downloaded and verified; installs at the next restart or quit.
        case ready(version: String)
        /// Restarting at `at` to install, unless something starts working first or Not now is pressed.
        case restartingSoon(version: String, at: Date)
    }

    static let installWhenIdleKey = "installUpdatesWhenAgentsFinish"
    /// For tests of a real update: a feed elsewhere, and no relaunch afterwards.
    nonisolated static let testFeedVariable = "AGENTICIOUS_UPDATE_FEED"

    @Published private(set) var state = State.idle
    @Published private(set) var availableVersion: String?
    @Published private(set) var checkStatus = "Not checked yet"
    @Published private(set) var canCheck = false
    @Published var installWhenIdle: Bool {
        didSet {
            UserDefaults.standard.set(installWhenIdle, forKey: Self.installWhenIdleKey)
            postponedVersion = nil
            evaluate()
        }
    }

    /// Whether this copy can update itself: an app bundle with a release feed, not a development build.
    let isAvailable: Bool
    /// Asked before every restart: true while restarting would cut off an agent or something being typed.
    var isBusy: () -> Bool = { true }
    /// Hears that an update is ready, to tell the human, and whether it installs once no agent is working.
    var onReady: (_ version: String, _ waitsForAgents: Bool) -> Void = { _, _ in }

    var policy = UpdateRestartPolicy()
    private var controller: SPUStandardUpdaterController?
    private var installNow: (() -> Void)?
    private var idleSince: Date?
    private var postponedVersion: String?
    /// Chosen with Install when agents finish: waits for the agents even with the setting off.
    private var requestedVersion: String?
    /// Background downloads were off and are on only for the download asked for.
    private var restoresAutomaticDownloads = false
    private var napActivity: NSObjectProtocol?
    private var timer: Timer?
    private var inputMonitor: Any?
    private var lastInput = Date.distantPast
    private var canCheckObservation: NSKeyValueObservation?

    override init() {
        let bundle = Bundle.main
        isAvailable = bundle.bundleURL.pathExtension == "app" && bundle.object(forInfoDictionaryKey: "SUFeedURL") != nil
            && LaunchOptions.current.snapshotDirectory == nil
        installWhenIdle = UserDefaults.standard.object(forKey: Self.installWhenIdleKey) as? Bool ?? true
        super.init()
    }

    func start() {
        guard isAvailable, controller == nil else { return }
        let controller = SPUStandardUpdaterController(startingUpdater: false, updaterDelegate: self, userDriverDelegate: nil)
        self.controller = controller
        canCheckObservation = controller.updater.observe(\.canCheckForUpdates, options: [.initial, .new]) { [weak self] updater, _ in
            let canCheck = updater.canCheckForUpdates
            Task { @MainActor in self?.canCheck = canCheck }
        }
        controller.startUpdater()
        // Typing or clicking here counts as activity: a reply being written is not a moment to restart.
        inputMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .scrollWheel]) { [weak self] event in
            self?.lastInput = Date()
            return event
        }
    }

    var updater: SPUUpdater? { controller?.updater }

    var automaticallyChecks: Bool {
        get { updater?.automaticallyChecksForUpdates ?? (UserDefaults.standard.object(forKey: "SUEnableAutomaticChecks") as? Bool ?? true) }
        set {
            objectWillChange.send()
            if let updater { updater.automaticallyChecksForUpdates = newValue }
            else { UserDefaults.standard.set(newValue, forKey: "SUEnableAutomaticChecks") }
        }
    }

    /// How often Sparkle checks: Info.plist's `SUScheduledCheckInterval` (6 hours) unless changed.
    var checkInterval: TimeInterval {
        updater?.updateCheckInterval
            ?? (Bundle.main.object(forInfoDictionaryKey: "SUScheduledCheckInterval") as? NSNumber)?.doubleValue
            ?? 21_600
    }

    var automaticallyDownloads: Bool {
        get { updater?.automaticallyDownloadsUpdates ?? false }
        set { objectWillChange.send(); updater?.automaticallyDownloadsUpdates = newValue }
    }

    var version: String {
        guard Bundle.main.bundleIdentifier == "com.agenticious.app" else { return "development build" }
        return Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "development build"
    }

    /// Shows Sparkle's own window: checking, the release notes, and its progress.
    func checkForUpdates() { controller?.checkForUpdates(nil) }

    func probe() {
        guard canCheck, updater?.sessionInProgress == false else { return }
        checkStatus = "Checking…"
        updater?.checkForUpdateInformation()
    }

    /// Downloads the update if needed, then restarts to install it and opens again once no agent is working.
    func installWhenAgentsFinish() {
        postponedVersion = nil
        switch state {
        case let .ready(version), let .restartingSoon(version, _):
            requestedVersion = version
            evaluate()
        case .idle:
            guard let updater, let version = availableVersion, !updater.sessionInProgress else { return }
            requestedVersion = version
            // Sparkle downloads silently only from a background check with background downloads on.
            if !updater.automaticallyDownloadsUpdates {
                updater.automaticallyDownloadsUpdates = true
                restoresAutomaticDownloads = true
            }
            state = .downloading(version: version)
            checkStatus = "Downloading…"
            log.info("Downloading \(version, privacy: .public) to install when no agent is working")
            updater.checkForUpdatesInBackground()
        case .downloading:
            break
        }
    }

    /// Whether the update restarts on its own once no agent is working, rather than at the next quit.
    var installsWhenAgentsFinish: Bool {
        switch state {
        case .idle: false
        case let .downloading(version), let .ready(version), let .restartingSoon(version, _): installsWhenIdle(version)
        }
    }

    private func installsWhenIdle(_ version: String) -> Bool {
        UpdateRestartPolicy.waitsForAgents(version, setting: installWhenIdle, requested: requestedVersion, postponed: postponedVersion)
    }

    func restartNow() {
        guard let installNow else { return }
        self.installNow = nil
        installNow()
    }

    /// Keeps this update for the next quit, or Restart now: it doesn't restart on its own again.
    func notNow() {
        guard case let .restartingSoon(version, _) = state else { return }
        postponedVersion = version
        state = .ready(version: version)
        evaluate()
    }

    private func evaluate() {
        switch state {
        case let .ready(version) where installNow != nil && installsWhenIdle(version):
            break
        case let .restartingSoon(version, _) where installsWhenIdle(version):
            break
        case let .restartingSoon(version, _):
            state = .ready(version: version)
            return stopTimer()
        default:
            return stopTimer()
        }
        if timer == nil {
            // Keeps the five-second check on time while the window is hidden; App Nap would stretch it to minutes.
            napActivity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep,
                                                                reason: "Waiting for agents to finish before installing an update")
            timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
                Task { @MainActor in self?.tick() }
            }
        }
        tick()
    }

    private func tick() {
        let now = Date()
        let busy = isBusy() || (NSApp?.isActive == true && now.timeIntervalSince(lastInput) < policy.quietPeriod)
        if busy {
            idleSince = nil
            if case let .restartingSoon(version, _) = state { state = .ready(version: version) }
            return
        }
        if idleSince == nil { idleSince = now }
        let warningUntil: Date? = if case let .restartingSoon(_, at) = state { at } else { nil }
        switch policy.step(at: now, idleSince: idleSince, warningUntil: warningUntil) {
        case .wait: break
        case let .warn(until):
            guard case let .ready(version) = state else { break }
            state = .restartingSoon(version: version, at: until)
        case .restart:
            log.info("Restarting to update: no agent working")
            stopTimer()
            restartNow()
        }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
        idleSince = nil
        if let napActivity { ProcessInfo.processInfo.endActivity(napActivity) }
        napActivity = nil
    }

    private func restoreAutomaticDownloads() {
        guard restoresAutomaticDownloads else { return }
        restoresAutomaticDownloads = false
        updater?.automaticallyDownloadsUpdates = false
    }

    /// Sparkle's check or download ended. A download asked for that ends here has nothing to install: it failed, or
    /// the update is one Sparkle shows in its own window.
    fileprivate func updateCycleFinished(error: NSError?) {
        restoreAutomaticDownloads()
        if let error, error.code != SUError.noUpdateError.rawValue {
            checkStatus = "Couldn’t complete the update check."
        }
        guard case .downloading = state else { return }
        state = .idle
        requestedVersion = nil
        if let error, error.code != SUError.noUpdateError.rawValue {
            checkStatus = "Couldn’t download the update. Try Install now…"
        } else if availableVersion != nil {
            checkStatus = "Update available"
        }
    }

    func recordAvailable(_ version: String) {
        availableVersion = version
        checkStatus = "Update available"
    }

    fileprivate func downloaded(version: String, install: @escaping () -> Void) {
        availableVersion = version
        checkStatus = "Ready to install"
        installNow = install
        restoreAutomaticDownloads()
        // A newer version than the one shown may have come out meanwhile: it's still the one asked for.
        if case .downloading = state { requestedVersion = version }
        switch state {
        case .ready(version), .restartingSoon(version, _): break
        default:
            state = .ready(version: version)
            onReady(version, installsWhenIdle(version))
        }
        evaluate()
    }
}

extension AppUpdater: SPUUpdaterDelegate {
    nonisolated func feedURLString(for updater: SPUUpdater) -> String? {
        ProcessInfo.processInfo.environment[Self.testFeedVariable]
    }

    nonisolated func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        let version = item.displayVersionString
        Task { @MainActor in recordAvailable(version) }
        log.info("Found \(item.displayVersionString, privacy: .public)")
    }

    nonisolated func updaterDidNotFindUpdate(_ updater: SPUUpdater) {
        Task { @MainActor in
            if case .downloading = state {
                state = .idle
                requestedVersion = nil
            }
            if state == .idle { availableVersion = nil }
            checkStatus = state == .idle ? "Up to date" : "Ready to install"
        }
    }

    nonisolated func updater(_ updater: SPUUpdater, userDidMake choice: SPUUserUpdateChoice, forUpdate item: SUAppcastItem, state: SPUUserUpdateState) {
        guard choice == .skip else { return }
        let version = item.displayVersionString
        Task { @MainActor in
            guard availableVersion == version else { return }
            availableVersion = nil
            checkStatus = "Skipped version " + version
        }
    }

    nonisolated func updater(_ updater: SPUUpdater, didDownloadUpdate item: SUAppcastItem) {
        log.info("Downloaded \(item.displayVersionString, privacy: .public)")
    }

    nonisolated func updater(_ updater: SPUUpdater, didExtractUpdate item: SUAppcastItem) {
        log.info("Extracted \(item.displayVersionString, privacy: .public)")
    }

    nonisolated func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        log.error("Update stopped: \(error.localizedDescription, privacy: .public)")
    }

    nonisolated func updater(_ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?) {
        let error = error as NSError?
        Task { @MainActor in updateCycleFinished(error: error) }
        if let error { log.error("Update check ended: \(error.localizedDescription, privacy: .public)") }
    }

    nonisolated func updaterShouldRelaunchApplication(_ updater: SPUUpdater) -> Bool {
        ProcessInfo.processInfo.environment[Self.testFeedVariable] == nil
    }

    /// The update is downloaded, verified and waiting for the app to quit. Agenticious decides when that is.
    nonisolated func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
                             immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        let version = item.displayVersionString
        log.info("Ready to install \(version, privacy: .public)")
        MainActor.assumeIsolated { downloaded(version: version, install: immediateInstallHandler) }
        return true
    }
}
