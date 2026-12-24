import Foundation

/// Read/modify/write the launchd refresh job plist
/// (`~/Library/LaunchAgents/com.xuyao.ccusage-widget.refresh.plist`, written
/// initially by scripts/install.sh with `StartInterval` 600).
///
/// The rewrite is idempotent and preserves every other key (Label,
/// ProgramArguments, RunAtLoad, StandardOutPath/StandardErrorPath): it only
/// replaces `StartInterval`. The write is atomic (unique temp file in the
/// same directory + rename, mirroring the mktemp+mv pattern of
/// refresh-usage.sh) so a crashed write never leaves a half-written plist.
public enum RefreshJobPlist {
    public static let label = "com.xuyao.ccusage-widget.refresh"

    public enum PlistError: Error, LocalizedError {
        case missing(URL)
        case unreadable(URL)
        case notADictionary(URL)

        public var errorDescription: String? {
            switch self {
            case .missing(let url):
                return "plist not found: \(url.path)"
            case .unreadable(let url):
                return "plist unreadable: \(url.path)"
            case .notADictionary(let url):
                return "plist is not a dictionary: \(url.path)"
            }
        }
    }

    /// The installed launchd job plist for this process's user.
    public static var defaultURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents", isDirectory: true)
            .appendingPathComponent("\(label).plist", isDirectory: false)
    }

    /// Current `StartInterval` (seconds). Throws when the plist is missing,
    /// unreadable, or lacks a numeric StartInterval.
    public static func startInterval(at url: URL = defaultURL) throws -> Int {
        let dict = try dictionary(at: url)
        guard let interval = dict["StartInterval"] as? Int else {
            throw PlistError.notADictionary(url)
        }
        return interval
    }

    /// Replace `StartInterval` with `seconds`, keeping all other keys, and
    /// atomically rewrite the plist. The plist must already exist (it is
    /// created by scripts/install.sh); a missing file throws .missing.
    @discardableResult
    public static func write(startInterval seconds: Int,
                             to url: URL = defaultURL) throws -> Int {
        var dict = try dictionary(at: url)
        dict["StartInterval"] = seconds
        let data = try PropertyListSerialization.data(fromPropertyList: dict,
                                                      format: .xml,
                                                      options: 0)
        let dir = url.deletingLastPathComponent()
        let tmp = dir.appendingPathComponent(".\(url.lastPathComponent).tmp-\(UUID().uuidString)")
        try data.write(to: tmp)
        do {
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tmp)
        } catch {
            try? FileManager.default.removeItem(at: tmp)
            throw error
        }
        return seconds
    }

    private static func dictionary(at url: URL) throws -> [String: Any] {
        guard FileManager.default.fileExists(atPath: url.path) else {
            throw PlistError.missing(url)
        }
        guard let data = try? Data(contentsOf: url) else {
            throw PlistError.unreadable(url)
        }
        let plist: Any
        do {
            plist = try PropertyListSerialization.propertyList(from: data,
                                                               options: [],
                                                               format: nil)
        } catch {
            throw PlistError.unreadable(url)
        }
        guard let dict = plist as? [String: Any] else {
            throw PlistError.notADictionary(url)
        }
        return dict
    }
}
