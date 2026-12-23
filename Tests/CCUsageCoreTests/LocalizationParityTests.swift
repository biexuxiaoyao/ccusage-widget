import XCTest

/// Both localization bundles must expose the same key set: a missing key in
/// either language renders the raw key on that surface (AGENTS.md convention:
/// every UI string goes through localized()).
final class LocalizationParityTests: XCTestCase {
    private func localizationDirectory(_ lang: String) throws -> URL {
        let repoRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // CCUsageCoreTests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent() // repo root
        return repoRoot
            .appendingPathComponent("Localization", isDirectory: true)
            .appendingPathComponent("\(lang).lproj", isDirectory: true)
    }

    private func keys(in directory: URL) throws -> Set<String> {
        let text = try String(contentsOf: directory.appendingPathComponent("Localizable.strings"),
                              encoding: .utf8)
        return Set(text.split(separator: "\n").compactMap { line in
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard trimmed.hasPrefix("\""),
                  let closing = trimmed.range(of: "\"", range: trimmed.index(after: trimmed.startIndex)..<trimmed.endIndex)
            else { return nil }
            return String(trimmed[trimmed.index(after: trimmed.startIndex)..<closing.lowerBound])
        })
    }

    func testChineseAndEnglishExposeIdenticalKeySets() throws {
        let zh = try keys(in: localizationDirectory("zh-Hans"))
        let en = try keys(in: localizationDirectory("en"))
        XCTAssertFalse(zh.isEmpty)
        XCTAssertEqual(zh, en, "localization key sets diverged: zh-only=\(zh.subtracting(en)), en-only=\(en.subtracting(zh))")
    }
}
