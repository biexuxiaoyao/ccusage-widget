import XCTest
@testable import CCUsageCore

/// Threshold and clamping behavior of the formatting helpers used by every
/// surface (widget card, status window, detail window).
final class UsageFormatTests: XCTestCase {
    func testTokensThresholds() {
        XCTAssertEqual(UsageFormat.tokens(0), "0")
        XCTAssertEqual(UsageFormat.tokens(999), "999")
        XCTAssertEqual(UsageFormat.tokens(1_000), "1.0K")
        XCTAssertEqual(UsageFormat.tokens(1_500_000), "1.5M")
        XCTAssertEqual(UsageFormat.tokens(1_234_567_890), "1.23B")
    }

    func testShareClampedToUnitInterval() {
        XCTAssertEqual(UsageFormat.share(5, 10), 0.5, accuracy: 0.0001)
        XCTAssertEqual(UsageFormat.share(5, 0), 0)
        XCTAssertEqual(UsageFormat.share(5, -1), 0)
        XCTAssertEqual(UsageFormat.share(20, 10), 1)
    }

    func testTokensWithUnitAppendsLocalizedSuffix() {
        let value: Int64 = 1_234
        let combined = UsageFormat.tokensWithUnit(value)
        XCTAssertTrue(combined.hasPrefix(UsageFormat.tokens(value) + " "),
                      "tokensWithUnit must be tokens + space + suffix, got \(combined)")
    }

    func testShortDateFallsBackToRawOnGarbage() {
        XCTAssertEqual(UsageFormat.shortDate("garbage"), "garbage")
        XCTAssertEqual(UsageFormat.shortDate("2026-13-23"), "2026-13-23")
        let formatted = UsageFormat.shortDate("2026-12-23")
        XCTAssertFalse(formatted.isEmpty)
        XCTAssertNotEqual(formatted, "2026-12-23")
    }
}
