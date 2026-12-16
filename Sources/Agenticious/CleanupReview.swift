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
        guard !session.isArchiving, session.backgroundTask == nil else { return false }
        switch action {
        case .finish: return session.canMarkFinished
        case .archive: return !session.isMarkedFinished
        case .end: return session.canEnd
        case .endSession: return session.canEndSession
        case .retry: return session.isMarkedFinished
        }
    }
}

extension AgentSession {
    var cleanupForReview: [CleanupTask] {
        isMarkedFinished ? cleanupTasks : unapprovedCleanup
    }
}

extension SessionStore {
    var cleanupSessions: [AgentSession] {
        sessions.filter { !$0.cleanupForReview.isEmpty }
    }

    var cleanupCount: Int {
        cleanupSessions.reduce(0) { $0 + $1.cleanupForReview.count }
    }

    func discardCleanup(_ task: CleanupTask, in session: AgentSession) {
        guard !session.isArchiving else { return }
        session.cleanupTasks.removeAll { $0.id == task.id }
        if session.isMarkedFinished && session.cleanupTasks.isEmpty && session.worktree != nil && !session.worktreeRemoved {
            runArchive(session, includeWorkspace: false)
        }
    }

    func approveOrRetry(_ task: CleanupTask, in session: AgentSession) {
        guard !session.isArchiving else { return }
        session.approveCleanup(task)
        if session.isMarkedFinished, let approved = session.cleanupTasks.first(where: { $0.id == task.id }) {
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
            for task in session.unapprovedCleanup where approved.contains(.init(session, task)) {
                session.approveCleanup(task)
            }
            switch review.action {
            case .end: session.status = .ended("Ended by you.")
            case .endSession: session.status = .ended("Session ended by you.")
            default: break
            }
            runArchive(session)
        }
    }
}
