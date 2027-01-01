import Foundation

/// Reposting the same plan does not reset the limit on automatic continuations.
struct MissionProgress {
    private var mostCompleted = 0
    private var attempts = 0
    var denied = false
    var inheritedCompletePlan = false

    mutating func allowContinuation(completed: Int, alreadyContinued: Bool) -> Bool {
        guard !denied, !alreadyContinued || attempts > 0 else { return false }
        if completed > mostCompleted {
            mostCompleted = completed
            attempts = 0
        }
        guard attempts < 2 else { return false }
        attempts += 1
        return true
    }

    var stoppedReason: String {
        if denied { return "A request was denied. Tell the agent how to proceed." }
        if attempts >= 2 { return "The agent stopped twice without completing another step. Review its last reply and give it direction." }
        return "The agent stopped before confirming completion. Review its last reply or ask it to continue."
    }
}

extension AgentSession {
    func beginHumanTurn() {
        mission = MissionProgress(inheritedCompletePlan: allChunksDone)
        status = .working
    }

    private var completedCurrentPlan: Bool { allChunksDone && !mission.inheritedCompletePlan }

    private var blockedStep: Chunk? { chunks.first { $0.status == .blocked } }

    var statusAfterReply: SessionStatus {
        if isOngoing { return .yourTurn }
        if let blockedStep {
            let note = blockedStep.note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return .needsYou(note.isEmpty ? "Blocked step: " + blockedStep.title : note)
        }
        if completedCurrentPlan && !mission.denied { return .done(nil) }
        return .needsYou(mission.stoppedReason)
    }

    func continuationReason(alreadyContinued: Bool) -> String? {
        guard !isOngoing, !isArchiving, !isMarkedFinished, !isComposingFollowUp,
              status == .working || status == .starting, !completedCurrentPlan, blockedStep == nil,
              !isAwaitingPermission, pendingPermissions.isEmpty, pendingQuestion == nil,
              terminalMenus.isEmpty, startupPrompt == nil, queue.isEmpty,
              mission.allowContinuation(completed: completedChunks, alreadyContinued: alreadyContinued) else { return nil }
        return ChunkingPrompt.continuation
    }
}
