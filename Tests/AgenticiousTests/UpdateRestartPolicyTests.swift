import XCTest
@testable import Agenticious

final class UpdateRestartPolicyTests: XCTestCase {
    func testIdleCountdownAndRestartBoundary() {
        let policy = UpdateRestartPolicy()
        let start = Date(timeIntervalSince1970: 0)
        let warn = start.addingTimeInterval(policy.quietPeriod)
        let restart = warn.addingTimeInterval(policy.warning)

        XCTAssertEqual(policy.step(at: warn.addingTimeInterval(-1), idleSince: start, warningUntil: nil), .wait)
        XCTAssertEqual(policy.step(at: warn, idleSince: start, warningUntil: nil), .warn(until: restart))
        XCTAssertEqual(policy.step(at: restart.addingTimeInterval(-1), idleSince: start, warningUntil: restart), .warn(until: restart))
        XCTAssertEqual(policy.step(at: restart, idleSince: start, warningUntil: restart), .restart)
        XCTAssertEqual(policy.step(at: restart, idleSince: nil, warningUntil: restart), .wait)
    }

    func testInstallWhenAgentsFinishWaitsEvenWithTheSettingOff() {
        XCTAssertTrue(UpdateRestartPolicy.waitsForAgents("1.8.0", setting: true, requested: nil, postponed: nil))
        XCTAssertFalse(UpdateRestartPolicy.waitsForAgents("1.8.0", setting: false, requested: nil, postponed: nil))
        XCTAssertTrue(UpdateRestartPolicy.waitsForAgents("1.8.0", setting: false, requested: "1.8.0", postponed: nil))
        XCTAssertFalse(UpdateRestartPolicy.waitsForAgents("1.8.1", setting: false, requested: "1.8.0", postponed: nil))
        XCTAssertFalse(UpdateRestartPolicy.waitsForAgents("1.8.0", setting: true, requested: "1.8.0", postponed: "1.8.0"))
    }
}
