import Foundation

/// Last good copy of every read (trips, each trip, budget, files) so the app opens abroad without data.
/// Files live in Application Support (not Caches, which iOS may empty) and are excluded from backups.
public final class OfflineCache: @unchecked Sendable {
    let dir: URL
    let fm = FileManager.default

    public init(directory: URL) {
        dir = directory
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        var url = dir
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try? url.setResourceValues(values)
    }

    public static func standard() -> OfflineCache {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return OfflineCache(directory: base.appendingPathComponent("offline", isDirectory: true))
    }

    func url(_ key: String) -> URL { dir.appendingPathComponent(key.replacingOccurrences(of: "/", with: "_")) }

    public func save(_ data: Data, key: String) {
        #if os(iOS)
        try? data.write(to: url(key), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try? data.write(to: url(key), options: [.atomic])
        #endif
    }
    public func remove(key: String) { try? fm.removeItem(at: url(key)) }
    public func load(key: String) -> Data? { try? Data(contentsOf: url(key)) }
    public func savedAt(key: String) -> Date? { (try? fm.attributesOfItem(atPath: url(key).path))?[.modificationDate] as? Date }
    public func clear() { try? fm.removeItem(at: dir); try? fm.createDirectory(at: dir, withIntermediateDirectories: true) }
    public var bytes: Int {
        ((try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: [.fileSizeKey])) ?? [])
            .reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
    }
}
