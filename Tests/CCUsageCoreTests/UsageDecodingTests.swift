import XCTest
@testable import CCUsageCore

/// usage.json decoding: the optional daily30 field must not break snapshots
/// written before it existed (the detail window falls back to daily7).
final class UsageDecodingTests: XCTestCase {
    private func decode(_ json: String) throws -> UsageSummary {
        try JSONDecoder().decode(UsageSummary.self, from: Data(json.utf8))
    }

    func testDecodesSnapshotWithDaily30() throws {
        let summary = try decode("""
        {"generatedAt":"g","today":{"period":"2026-12-24","cost":1.0,"tokens":2},
         "week":{"period":"w","cost":3.0,"tokens":4},"month":{"period":"2026-12","cost":5.0,"tokens":6},
         "agents":[{"name":"a","cost":5.0,"tokens":6}],
         "daily7":[{"date":"2026-12-24","cost":1.0,"tokens":2}],
         "daily30":[{"date":"2026-12-24","cost":1.0,"tokens":2}]}
        """)
        XCTAssertEqual(summary.month.period, "2026-12")
        XCTAssertEqual(summary.daily30?.count, 1)
        XCTAssertEqual(summary.agents.first?.name, "a")
    }

    func testDecodesLegacySnapshotWithoutDaily30() throws {
        let summary = try decode("""
        {"generatedAt":"g","today":{"period":"2026-12-24","cost":1.0,"tokens":2},
         "week":{"period":"w","cost":3.0,"tokens":4},"month":{"period":"2026-12","cost":5.0,"tokens":6},
         "agents":[],
         "daily7":[{"date":"2026-12-24","cost":1.0,"tokens":2}]}
        """)
        XCTAssertNil(summary.daily30)
        XCTAssertEqual(summary.daily7.count, 1)
        XCTAssertTrue(summary.agents.isEmpty)
    }
}
