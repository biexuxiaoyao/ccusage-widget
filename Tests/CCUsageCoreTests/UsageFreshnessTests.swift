import XCTest
@testable import CCUsageCore

/// Freshness grading (fresh / stale / expired) driven by usage.json's
/// generatedAt plus the refresh-state sidecar's lastError. Every call
/// injects `now`, so no test depends on the wall clock.
final class UsageFreshnessTests: XCTestCase {
    /// Fixed reference instant (2023-11-14T22:13:20Z) — all ages are
    /// relative to it.
    private let base = Date(timeIntervalSince1970: 1_700_000_000)

    private func iso(_ date: Date, fractional: Bool = true) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = fractional
            ? [.withInternetDateTime, .withFractionalSeconds]
            : [.withInternetDateTime]
        return f.string(from: date)
    }

    private func iso(secondsAgo: TimeInterval) -> String {
        iso(base.addingTimeInterval(-secondsAgo))
    }

    // MARK: - Threshold constants (pinned definitions)

    func testThresholdConstants() {
        XCTAssertEqual(UsageFormat.freshnessStaleAfter, 15 * 60, accuracy: 0.001)
        XCTAssertEqual(UsageFormat.freshnessExpiredAfter, 60 * 60, accuracy: 0.001)
        XCTAssertLessThan(UsageFormat.freshnessStaleAfter, UsageFormat.freshnessExpiredAfter)
    }

    // MARK: - Age-based grading with boundaries

    func testFreshWithinFifteenMinutes() {
        for seconds: TimeInterval in [0, 60, 15 * 60] {
            let grade = UsageFormat.freshness(generatedAt: iso(secondsAgo: seconds),
                                              lastError: nil, now: base)
            XCTAssertEqual(grade, .fresh, "age \(seconds)s must be fresh")
        }
    }

    func testStaleBetweenFifteenAndSixtyMinutes() {
        for seconds: TimeInterval in [15 * 60 + 1, 30 * 60, 60 * 60] {
            let grade = UsageFormat.freshness(generatedAt: iso(secondsAgo: seconds),
                                              lastError: nil, now: base)
            XCTAssertEqual(grade, .stale, "age \(seconds)s must be stale")
        }
    }

    func testExpiredBeyondSixtyMinutes() {
        for seconds: TimeInterval in [60 * 60 + 1, 24 * 60 * 60] {
            let grade = UsageFormat.freshness(generatedAt: iso(secondsAgo: seconds),
                                              lastError: nil, now: base)
            XCTAssertEqual(grade, .expired, "age \(seconds)s must be expired")
        }
    }

    // MARK: - lastError forces expired regardless of age

    func testLastErrorForcesExpired() {
        for seconds: TimeInterval in [0, 60, 15 * 60] {
            let grade = UsageFormat.freshness(generatedAt: iso(secondsAgo: seconds),
                                              lastError: "ccusage daily --last 1: boom",
                                              now: base)
            XCTAssertEqual(grade, .expired, "lastError must override fresh age \(seconds)s")
        }
    }

    func testEmptyOrNilLastErrorGradesByAgeOnly() {
        XCTAssertEqual(UsageFormat.freshness(generatedAt: iso(secondsAgo: 60),
                                             lastError: nil, now: base), .fresh)
        XCTAssertEqual(UsageFormat.freshness(generatedAt: iso(secondsAgo: 60),
                                             lastError: "", now: base), .fresh)
    }

    // MARK: - Missing / unparseable timestamps

    func testMissingOrGarbageGeneratedAtIsExpired() {
        XCTAssertEqual(UsageFormat.freshness(generatedAt: nil, lastError: nil, now: base), .expired)
        XCTAssertEqual(UsageFormat.freshness(generatedAt: "garbage", lastError: nil, now: base), .expired)
        XCTAssertEqual(UsageFormat.freshness(generatedAt: "2026-13-99T99:99:99Z",
                                             lastError: nil, now: base), .expired)
    }

    func testParsesBothScriptTimestampFormats() {
        // merge-usage.js writes milliseconds ("…T…Z"); refresh-usage.sh's
        // `date -u +%FT%TZ` writes none. Both must parse.
        let withFractional = UsageFormat.parseISO8601(iso(base, fractional: true))
        let withoutFractional = UsageFormat.parseISO8601(iso(base, fractional: false))
        XCTAssertNotNil(withFractional)
        XCTAssertNotNil(withoutFractional)
        XCTAssertEqual(withFractional?.timeIntervalSince1970 ?? 0,
                       base.timeIntervalSince1970, accuracy: 1)
        XCTAssertEqual(withoutFractional?.timeIntervalSince1970 ?? 0,
                       base.timeIntervalSince1970, accuracy: 1)
    }

    // MARK: - relativeAge

    func testRelativeAgeEmptyOnGarbage() {
        XCTAssertEqual(UsageFormat.relativeAge(of: nil, now: base), "")
        XCTAssertEqual(UsageFormat.relativeAge(of: "garbage", now: base), "")
    }

    func testRelativeAgeNonEmptyForValidTimestamp() {
        let text = UsageFormat.relativeAge(of: iso(secondsAgo: 30 * 60), now: base)
        XCTAssertFalse(text.isEmpty)
    }

    // MARK: - RefreshState decoding tolerance

    func testRefreshStateDecodesPartialPayload() throws {
        // Missing keys must decode as nil rather than failing the whole file.
        let partial = Data("""
        {"lastAttemptAt": "2026-12-24T04:00:00Z"}
        """.utf8)
        let state = try JSONDecoder().decode(RefreshState.self, from: partial)
        XCTAssertEqual(state.lastAttemptAt, "2026-12-24T04:00:00Z")
        XCTAssertNil(state.lastSuccessAt)
        XCTAssertNil(state.lastError)
    }

    func testRefreshStateDecodesNulls() throws {
        let data = Data("""
        {"lastAttemptAt": "2026-12-24T04:00:00Z", "lastSuccessAt": null, "lastError": null}
        """.utf8)
        let state = try JSONDecoder().decode(RefreshState.self, from: data)
        XCTAssertNil(state.lastSuccessAt)
        XCTAssertNil(state.lastError)
    }
}