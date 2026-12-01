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
}
