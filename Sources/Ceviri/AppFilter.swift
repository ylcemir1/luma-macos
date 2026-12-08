import AppKit
import Foundation

struct AppExclusionEntry: Codable, Identifiable, Hashable, Sendable {
    let bundleID: String
    let displayName: String

    var id: String { bundleID }
}

enum AppExclusionStore {
    static let defaultsKey = "excludedApps"

    static let defaultExcludedApps: [AppExclusionEntry] = [
        AppExclusionEntry(bundleID: "com.apple.Terminal", displayName: "Terminal"),
        AppExclusionEntry(bundleID: "com.googlecode.iterm2", displayName: "iTerm2"),
        AppExclusionEntry(bundleID: "dev.warp.Warp-Stable", displayName: "Warp"),
        AppExclusionEntry(bundleID: "com.mitchellh.ghostty", displayName: "Ghostty"),
        AppExclusionEntry(bundleID: "com.microsoft.VSCode", displayName: "Visual Studio Code"),
        AppExclusionEntry(bundleID: "com.todesktop.230313mzl4w4u92", displayName: "Cursor"),
        AppExclusionEntry(bundleID: "com.apple.dt.Xcode", displayName: "Xcode"),
        AppExclusionEntry(bundleID: "com.jetbrains.intellij", displayName: "IntelliJ IDEA"),
        AppExclusionEntry(bundleID: "com.jetbrains.pycharm", displayName: "PyCharm"),
        AppExclusionEntry(bundleID: "com.jetbrains.WebStorm", displayName: "WebStorm"),
        AppExclusionEntry(bundleID: "com.sublimetext.4", displayName: "Sublime Text"),
        AppExclusionEntry(bundleID: "dev.zed.Zed", displayName: "Zed"),
        AppExclusionEntry(bundleID: "com.apple.finder", displayName: "Finder")
    ]

    static func load(from defaults: UserDefaults = .standard) -> [AppExclusionEntry] {
        guard let data = defaults.data(forKey: defaultsKey),
              let decoded = try? JSONDecoder().decode([AppExclusionEntry].self, from: data) else {
            return defaultExcludedApps
        }
        return decoded
    }

    static func save(_ entries: [AppExclusionEntry], to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(entries) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    static func isExcluded(bundleID: String?, entries: [AppExclusionEntry]) -> Bool {
        guard let bundleID, !bundleID.isEmpty else { return false }
        return entries.contains { $0.bundleID.caseInsensitiveCompare(bundleID) == .orderedSame }
    }

    @MainActor
    static func runningExternalApps(excluding existing: [AppExclusionEntry]) -> [AppExclusionEntry] {
        let selfBundleID = Bundle.main.bundleIdentifier ?? "dev.local.ceviri"
        var seenBundleIDs = Set<String>()
        var results: [AppExclusionEntry] = []

        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular,
                  let bundleID = app.bundleIdentifier,
                  !bundleID.isEmpty,
                  bundleID.caseInsensitiveCompare(selfBundleID) != .orderedSame,
                  !isExcluded(bundleID: bundleID, entries: existing) else {
                continue
            }

            let normalizedID = bundleID.lowercased()
            guard seenBundleIDs.insert(normalizedID).inserted else {
                continue
            }

            let displayName = app.localizedName ?? bundleID
            results.append(AppExclusionEntry(bundleID: bundleID, displayName: displayName))
        }

        return results.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }
}
