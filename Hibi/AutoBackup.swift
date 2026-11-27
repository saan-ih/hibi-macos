import AppKit
import Foundation

@MainActor
enum AutoBackupManager {
    private static let bookmarkKey = "hibi.autoBackupBookmark"
    private static let lastSnapshotKey = "hibi.autoBackupLastDay"

    static var folderName: String? {
        guard let url = resolveFolderURL() else { return nil }
        return url.lastPathComponent
    }

    static func chooseFolder() -> Bool {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Choose Auto-Backup Folder"
        guard panel.runModal() == .OK, let url = panel.url else { return false }
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let bookmark = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) else {
            return false
        }
        UserDefaults.standard.set(bookmark, forKey: bookmarkKey)
        return true
    }

    static func clearFolder() {
        UserDefaults.standard.removeObject(forKey: bookmarkKey)
    }

    static func runIfNeeded(repo: Repository, preferences: Preferences) {
        let today = repo.today
        if let last = UserDefaults.standard.string(forKey: lastSnapshotKey), last == today {
            return
        }
        _ = writeSnapshot(repo: repo, preferences: preferences)
    }

    @discardableResult
    static func writeSnapshot(repo: Repository, preferences: Preferences) -> Bool {
        guard let folder = resolveFolderURL() else { return false }
        let scoped = folder.startAccessingSecurityScopedResource()
        defer { if scoped { folder.stopAccessingSecurityScopedResource() } }
        let fileURL = folder.appending(path: "Hibi-AutoBackup-\(repo.today).json")
        do {
            let data = try BackupCodec.encode(repo.backup(preferences))
            try data.write(to: fileURL, options: .atomic)
            UserDefaults.standard.set(repo.today, forKey: lastSnapshotKey)
            return true
        } catch {
            return false
        }
    }

    private static func resolveFolderURL() -> URL? {
        guard let data = UserDefaults.standard.data(forKey: bookmarkKey) else { return nil }
        var stale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: .withSecurityScope,
            relativeTo: nil,
            bookmarkDataIsStale: &stale
        ) else { return nil }
        if stale, let refreshed = try? url.bookmarkData(options: .withSecurityScope, includingResourceValuesForKeys: nil, relativeTo: nil) {
            UserDefaults.standard.set(refreshed, forKey: bookmarkKey)
        }
        return url
    }
}
