import XCTest
@testable import CCUsageCore

/// Refresh-interval settings behavior: settings.json round-trips,
/// out-of-range/corrupt values fall back to the 600-minute default, and the
/// launchd plist rewrite changes ONLY StartInterval (idempotent, atomic).
final class RefreshIntervalTests: XCTestCase {

    // MARK: - AppSettings decoding / normalization

    func testMissingIntervalKeyDefaultsTo600() throws {
        let settings = try JSONDecoder().decode(
            AppSettings.self, from: Data(#"{"privacyMode":true}"#.utf8))
        XCTAssertEqual(settings.refreshIntervalMinutes, 600)
        XCTAssertTrue(settings.privacyMode)
        let empty = try JSONDecoder().decode(AppSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(empty.refreshIntervalMinutes, AppSettings.defaultRefreshIntervalMinutes)
    }

    func testValidIntervalRoundTrips() throws {
        for value in [60, 300, 600, 1440, 720] {
            let data = try JSONEncoder().encode(
                AppSettings(privacyMode: false, refreshIntervalMinutes: value))
            let decoded = try JSONDecoder().decode(AppSettings.self, from: data)
            XCTAssertEqual(decoded.refreshIntervalMinutes, value)
        }
    }

    func testOutOfRangeValuesFallBackToDefault() {
        for bad in [-100, 0, 1, 59, 1441, 14400, Int.max] {
            XCTAssertEqual(AppSettings.normalizedInterval(bad), 600,
                           "out-of-range \(bad) must normalize to the default")
        }
        // In-range values survive normalization untouched.
        for good in [60, 61, 720, 1439, 1440] {
            XCTAssertEqual(AppSettings.normalizedInterval(good), good)
        }
    }

    func testNonNumberIntervalDecodesToDefault() throws {
        let decoder = JSONDecoder()
        for raw in [#"{"refreshIntervalMinutes":"fast"}"#,
                    #"{"refreshIntervalMinutes":null}"#,
                    #"{"refreshIntervalMinutes":[600]}"#,
                    #"{"refreshIntervalMinutes":true}"#] {
            let settings = try decoder.decode(AppSettings.self, from: Data(raw.utf8))
            XCTAssertEqual(settings.refreshIntervalMinutes, 600, "raw=\(raw)")
        }
    }

    func testInitNormalizesBadValue() {
        XCTAssertEqual(AppSettings(privacyMode: false, refreshIntervalMinutes: 5000)
            .refreshIntervalMinutes, 600)
    }

    // MARK: - SettingsStore file fault tolerance

    func testLoadIntervalDefaultsOnMissingOrCorruptFile() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory
            .appendingPathComponent("ccusage-interval-tests-\(UUID().uuidString)",
                                    isDirectory: true)
        defer { try? fm.removeItem(at: dir) }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("settings.json")

        // Missing file → defaults.
        let missing = SettingsStore.load(in: dir)
        XCTAssertEqual(missing.refreshIntervalMinutes, 600)
        XCTAssertFalse(missing.privacyMode)
        // Corrupt JSON → defaults.
        try "not json".write(to: url, atomically: true, encoding: .utf8)
        let corrupt = SettingsStore.load(in: dir)
        XCTAssertEqual(corrupt.refreshIntervalMinutes, 600)
        // Valid file → both fields decoded.
        try #"{"privacyMode":true,"refreshIntervalMinutes":120}"#
            .write(to: url, atomically: true, encoding: .utf8)
        let valid = SettingsStore.load(in: dir)
        XCTAssertEqual(valid.refreshIntervalMinutes, 120)
        XCTAssertTrue(valid.privacyMode)
        // Old-format file (no interval key) → privacy preserved, interval default.
        try #"{"privacyMode":true}"#.write(to: url, atomically: true, encoding: .utf8)
        let legacy = SettingsStore.load(in: dir)
        XCTAssertTrue(legacy.privacyMode)
        XCTAssertEqual(legacy.refreshIntervalMinutes, 600)
        // Out-of-range value in file → default, not a clamped edge.
        try #"{"refreshIntervalMinutes":99999}"#.write(to: url, atomically: true, encoding: .utf8)
        XCTAssertEqual(SettingsStore.load(in: dir).refreshIntervalMinutes, 600)
    }

    func testSaveWritesBothFieldsAtomically() throws {
        // save() targets this process's UsageStore.directory; read it back.
        let ok = SettingsStore.save(privacyMode: true, refreshIntervalMinutes: 90)
        XCTAssertTrue(ok)
        let loaded = SettingsStore.load()
        XCTAssertTrue(loaded.privacyMode)
        XCTAssertEqual(loaded.refreshIntervalMinutes, 90)
        // Privacy-only save preserves the interval.
        XCTAssertTrue(SettingsStore.save(privacyMode: false))
        let preserved = SettingsStore.load()
        XCTAssertFalse(preserved.privacyMode)
        XCTAssertEqual(preserved.refreshIntervalMinutes, 90)
        // Restore defaults so the test does not leak state between runs.
        XCTAssertTrue(SettingsStore.save(privacyMode: false, refreshIntervalMinutes: 600))
    }

    // MARK: - RefreshJobPlist rewrite

    private func makePlist(in dir: URL) throws -> URL {
        let url = dir.appendingPathComponent("com.xuyao.ccusage-widget.refresh.plist")
        let original: [String: Any] = [
            "Label": "com.xuyao.ccusage-widget.refresh",
            "ProgramArguments": ["/bin/zsh", "/Applications/CCUsageWidget.app/Contents/Resources/refresh-usage.sh"],
            "StartInterval": 600,
            "RunAtLoad": true,
            "StandardOutPath": "\(NSHomeDirectory())/Library/Logs/ccusage-widget-refresh.log",
            "StandardErrorPath": "\(NSHomeDirectory())/Library/Logs/ccusage-widget-refresh.err.log",
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: original,
                                                  format: .xml, options: 0)
        try data.write(to: url)
        return url
    }

    func testPlistRewriteChangesOnlyStartInterval() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ccusage-plist-tests-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = try makePlist(in: dir)

        XCTAssertEqual(try RefreshJobPlist.startInterval(at: url), 600)
        try RefreshJobPlist.write(startInterval: 1800, to: url)
        XCTAssertEqual(try RefreshJobPlist.startInterval(at: url), 1800)

        // Every other key survives verbatim.
        let data = try Data(contentsOf: url)
        let dict = try XCTUnwrap(
            PropertyListSerialization.propertyList(from: data, options: [], format: nil)
                as? [String: Any])
        XCTAssertEqual(dict["Label"] as? String, "com.xuyao.ccusage-widget.refresh")
        XCTAssertEqual(dict["ProgramArguments"] as? [String],
                       ["/bin/zsh", "/Applications/CCUsageWidget.app/Contents/Resources/refresh-usage.sh"])
        XCTAssertEqual(dict["RunAtLoad"] as? Bool, true)
        XCTAssertNotNil(dict["StandardOutPath"])
        XCTAssertNotNil(dict["StandardErrorPath"])
        XCTAssertEqual(dict["StartInterval"] as? Int, 1800)

        // Idempotent: rewriting the same value twice keeps the file valid.
        try RefreshJobPlist.write(startInterval: 1800, to: url)
        XCTAssertEqual(try RefreshJobPlist.startInterval(at: url), 1800)
        // No leftover temp files in the directory.
        let leftovers = try FileManager.default.contentsOfDirectory(atPath: dir.path)
        XCTAssertEqual(leftovers, [url.lastPathComponent])
    }

    func testPlistRewriteAddsMissingStartInterval() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ccusage-plist-tests2-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("plist.plist")
        let data = try PropertyListSerialization.data(
            fromPropertyList: ["Label": "x"] as [String: Any], format: .xml, options: 0)
        try data.write(to: url)

        try RefreshJobPlist.write(startInterval: 3600, to: url)
        XCTAssertEqual(try RefreshJobPlist.startInterval(at: url), 3600)
    }

    func testPlistErrorsForMissingAndNonDictionary() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ccusage-plist-tests3-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        // Missing file → .missing.
        let missing = dir.appendingPathComponent("absent.plist")
        XCTAssertThrowsError(try RefreshJobPlist.startInterval(at: missing)) { error in
            guard case RefreshJobPlist.PlistError.missing = error else {
                return XCTFail("expected .missing, got \(error)")
            }
        }
        // Non-dictionary plist → .notADictionary.
        let array = dir.appendingPathComponent("array.plist")
        let data = try PropertyListSerialization.data(fromPropertyList: [1, 2, 3] as [Int],
                                                  format: .xml, options: 0)
        try data.write(to: array)
        XCTAssertThrowsError(try RefreshJobPlist.startInterval(at: array)) { error in
            guard case RefreshJobPlist.PlistError.notADictionary = error else {
                return XCTFail("expected .notADictionary, got \(error)")
            }
        }
        // Corrupt bytes → .unreadable.
        let corrupt = dir.appendingPathComponent("corrupt.plist")
        try Data("not a plist".utf8).write(to: corrupt)
        XCTAssertThrowsError(try RefreshJobPlist.startInterval(at: corrupt)) { error in
            guard case RefreshJobPlist.PlistError.unreadable = error else {
                return XCTFail("expected .unreadable, got \(error)")
            }
        }
    }
}
