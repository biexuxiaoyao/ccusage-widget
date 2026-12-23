import XCTest
@testable import CCUsageCore

/// Privacy-mode behavior: the money mask must be fixed (no digit count
/// leakage) and settings.json must tolerate missing/corrupt files.
final class PrivacyModeTests: XCTestCase {
    // MARK: - maskedMoney

    func testMaskedMoneyIsFixedAcrossValues() {
        let a = UsageFormat.maskedMoney(0)
        let b = UsageFormat.maskedMoney(1400.5)
        let c = UsageFormat.maskedMoney(0.001)
        XCTAssertEqual(a, b)
        XCTAssertEqual(a, c)
        // Length-invariant: every amount renders the same placeholder.
        XCTAssertEqual(a.count, b.count)
    }

    func testMaskedMoneyLeaksNoDigitsOrCurrency() {
        for value in [0.0, 0.01, 9.99, 42.18, 312.5, 1400.5, 1_000_000.0] {
            let masked = UsageFormat.maskedMoney(value)
            XCTAssertFalse(masked.contains(where: \.isNumber),
                           "mask for \(value) must not contain digits: \(masked)")
            XCTAssertFalse(masked.contains("$"),
                           "mask for \(value) must not reveal the currency: \(masked)")
        }
    }

    func testMaskedMoneyDiffersFromMoney() {
        XCTAssertNotEqual(UsageFormat.maskedMoney(1400.5), UsageFormat.money(1400.5))
    }

    // MARK: - AppSettings decoding

    func testSettingsDecodeDefaultsAndValues() throws {
        let decoder = JSONDecoder()
        // Full file decodes as written.
        let on = try decoder.decode(AppSettings.self,
                                    from: Data(#"{"privacyMode":true}"#.utf8))
        XCTAssertTrue(on.privacyMode)
        let off = try decoder.decode(AppSettings.self,
                                     from: Data(#"{"privacyMode":false}"#.utf8))
        XCTAssertFalse(off.privacyMode)
        // Missing key / unknown-only file → default false (old-file compat).
        let empty = try decoder.decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertFalse(empty.privacyMode)
        // Garbage JSON → nil from try?, caller falls back to defaults.
        XCTAssertNil(try? decoder.decode(AppSettings.self, from: Data("not json".utf8)))
    }

    func testSettingsRoundTrip() throws {
        let data = try JSONEncoder().encode(AppSettings(privacyMode: true))
        XCTAssertEqual(try JSONDecoder().decode(AppSettings.self, from: data).privacyMode, true)
    }

    // MARK: - SettingsStore fault tolerance

    func testLoadDefaultsOnMissingOrCorruptFile() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
            .appendingPathComponent("ccusage-settings-tests-\(UUID().uuidString)",
                                    isDirectory: true)
        defer { try? fm.removeItem(at: dir) }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("settings.json")

        // Missing file → default.
        XCTAssertEqual(SettingsStore.load(in: dir).privacyMode, false)
        // Corrupt JSON → default, no throw.
        try "not json".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(SettingsStore.load(in: dir).privacyMode, false)
        // Valid file → decoded value.
        try #"{"privacyMode":true}"#.write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(SettingsStore.load(in: dir).privacyMode, true)
    }
}
