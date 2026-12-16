import Foundation

struct CleanupReview: Identifiable {
    enum Action {
        case finish, archive, end, endSession, retry
    }

    struct Choice: Hashable {
        let sessionID: UUID
        let taskID: CleanupTask.ID

        init(_ session: AgentSession, _ task: CleanupTask) {
            sessionID = session.id
            taskID = task.id
        }
    }

    let id = UUID()
    let sessions: [AgentSession]
    let action: Action
    let choices: Set<Choice>

    @MainActor
    init(_ sessions: [AgentSession], action: Action) {
        self.sessions = sessions
        self.action = action
        choices = Set(sessions.flatMap { session in
            session.unapprovedCleanup.map { Choice(session, $0) }
        })
    }

    @MainActor
    func canProceed(_ session: AgentSession) -> Bool {
        guard session.canReviewCleanup else { return false }
        switch action {
        case .finish: return session.canMarkFinished
        case .archive: return !session.isMarkedFinished
        case .end: return session.canEnd
        case .endSession: return session.canEndSession
        case .retry: return session.isMarkedFinished
        }
    }
}

struct CleanupProgress {
    let total: Int
    private(set) var remaining: Int

    init(total: Int) {
        self.total = total
        remaining = total
    }

    var fractionRemaining: Double { Double(remaining) / Double(total) }

    mutating func advance(to count: Int) {
        remaining = min(remaining, count)
    }
}

extension AgentSession {
    var canReviewCleanup: Bool { !isArchiving && backgroundTask == nil }

    var canDeleteWorktree: Bool { !isRunning && canReviewCleanup && cleanupTasks.isEmpty }

    var cleanupWorktreeMissing: Bool {
        guard isMarkedFinished else { return false }
        if worktreeRemoved { return true }
        guard let worktree else { return false }
        return !FileManager.default.fileExists(atPath: worktree.path)
    }

    @discardableResult
    func approveForReview(_ choices: Set<CleanupReview.Choice>) -> [CleanupTask] {
        cleanupForReview.compactMap { task in
            guard choices.contains(.init(self, task)) else { return nil }
            return approveCleanup(task)
        }
    }

    var cleanupForReview: [CleanupTask] {
        isMarkedFinished ? cleanupTasks : unapprovedCleanup
    }
}

extension SessionStore {
    var isCleaningUp: Bool {
        (cleanupProgress?.remaining ?? 0) > 0 || sessions.contains { $0.isArchiving }
    }

    var cleanupSessions: [AgentSession] {
        sessions.filter { !$0.cleanupForReview.isEmpty }
    }

    var cleanupCount: Int {
        cleanupSessions.reduce(0) { $0 + $1.cleanupForReview.count }
    }

    func showCleanup() {
        guard selection != .cleanup else { return }
        selectionBeforeCleanup = selection
        selection = .cleanup
    }

    func leaveCleanup() {
        if case let .session(id) = selectionBeforeCleanup, session(id) == nil {
            selection = .overview
        } else {
            selection = selectionBeforeCleanup ?? .overview
        }
    }

    var cleanupChoices: Set<CleanupReview.Choice> {
        Set(cleanupSessions.filter(\.canReviewCleanup).flatMap { session in
            session.cleanupForReview.map { CleanupReview.Choice(session, $0) }
        })
    }

    func approveAllCleanup(_ choices: Set<CleanupReview.Choice>) {
        guard cleanupProgress == nil else { return }
        var retries: [CleanupRetry] = []
        var total = 0
        for session in cleanupSessions where session.canReviewCleanup {
            let selected = session.approveForReview(choices)
            guard !selected.isEmpty else { continue }
            total += selected.count
            if session.isMarkedFinished {
                prepareArchive(session)
                retries.append((session, selected))
            }
        }
        guard total > 0 else { return }
        cleanupProgress = CleanupProgress(total: total)
        leaveCleanup()
        Task { await runCleanupBatch(retries) }
    }

    private typealias CleanupRetry = (session: AgentSession, tasks: [CleanupTask])

    private func runCleanupBatch(_ retries: [CleanupRetry]) async {
        var remaining = retries.reduce(0) { $0 + $1.tasks.count }
        if remaining != cleanupProgress?.total {
            try? await Task.sleep(for: .milliseconds(250))
            cleanupProgress?.advance(to: remaining)
        }
        var warnings: [String] = []
        var retained: [WorkFinding] = []
        for (session, tasks) in retries {
            let result = await performArchive(session, approved: tasks, includeWorkspace: false, batchRemaining: remaining)
            remaining -= tasks.count
            cleanupProgress?.advance(to: remaining)
            if result.failures.isEmpty { warnings += result.warnings }
            if let finding = result.retainedWork { retained.append(finding) }
        }
        try? await Task.sleep(for: .milliseconds(650))
        cleanupProgress = nil
        if !warnings.isEmpty { alert = AppMessage("Some cleanup needs attention", details: warnings, findings: retained) }
    }

    func discardCleanup(_ task: CleanupTask, in session: AgentSession) {
        guard session.canReviewCleanup else { return }
        session.cleanupTasks.removeAll { $0.id == task.id }
        if session.isMarkedFinished && session.cleanupTasks.isEmpty && session.worktree != nil && !session.worktreeRemoved {
            runArchive(session, includeWorkspace: false)
        }
    }

    func approveOrRetry(_ task: CleanupTask, in session: AgentSession) {
        guard session.canReviewCleanup else { return }
        if let approved = session.approveCleanup(task), session.isMarkedFinished {
            runArchive(session, retryOnly: approved, includeWorkspace: false)
        }
    }

    func requestCleanup(_ sessions: [AgentSession], action: CleanupReview.Action) {
        let review = CleanupReview(sessions, action: action)
        if review.choices.isEmpty {
            resolveCleanup(review, approving: [])
        } else {
            cleanupReview = review
        }
    }

    func resolveCleanup(_ review: CleanupReview, approving selected: Set<CleanupReview.Choice>) {
        cleanupReview = nil
        let approved = review.choices.intersection(selected)
        for session in review.sessions where review.canProceed(session) {
            session.approveForReview(approved)
            switch review.action {
            case .end: session.status = .ended("Ended by you.")
            case .endSession: session.status = .ended("Session ended by you.")
            default: break
            }
            runArchive(session)
        }
    }
}
