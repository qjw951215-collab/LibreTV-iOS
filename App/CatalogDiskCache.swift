import Foundation
import CryptoKit

// Cache only catalogue metadata, never server passwords, video files or cookies.
// A server and exact source/filter scope cannot read a different cache entry.
struct CatalogSnapshot: Codable {
    let saved: Date
    let movies: [Movie]
    let cursor: CatalogCursor

    var fresh: Bool { let age = Date().timeIntervalSince(saved); return age >= 0 && age < 10 * 60 }
}

actor CatalogDiskCache {
    static let shared = CatalogDiskCache()
    private let directory: URL
    private let maxEntryBytes = 2 * 1024 * 1024
    private let maxTotalBytes = 48 * 1024 * 1024
    private let maxAge: TimeInterval = 7 * 24 * 60 * 60

    init(directory: URL? = nil) {
        self.directory = directory ?? FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("LibreTV-Catalog-v1", isDirectory: true)
    }

    static func key(server: URL, source: VODSource, category: String?, genre: String?) -> String {
        let values = [server.absoluteString, source.url, source.name, category ?? "", genre ?? ""]
        let data = (try? JSONEncoder().encode(values)) ?? Data()
        return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    func read(_ key: String, now: Date = Date()) -> CatalogSnapshot? {
        let url = directory.appendingPathComponent(key + ".json")
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize,
              size <= maxEntryBytes,
              let data = try? Data(contentsOf: url),
              let snapshot = try? JSONDecoder().decode(CatalogSnapshot.self, from: data),
              now.timeIntervalSince(snapshot.saved) >= 0,
              now.timeIntervalSince(snapshot.saved) <= maxAge else {
            try? FileManager.default.removeItem(at: url)
            return nil
        }
        return snapshot
    }

    func write(_ snapshot: CatalogSnapshot, key: String) {
        guard let data = try? JSONEncoder().encode(snapshot), data.count <= maxEntryBytes else { return }
        if let existing = read(key), existing.saved > snapshot.saved { return }
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            let url = directory.appendingPathComponent(key + ".json")
            #if os(iOS)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: url, options: [.atomic])
            #endif
            prune()
        } catch { /* cache misses must never prevent normal browsing */ }
    }

    func removeAll() {
        try? FileManager.default.removeItem(at: directory)
    }

    private func prune() {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let paths = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: Array(keys)) else { return }
        let files = paths.compactMap { path -> (URL, Date, Int)? in
            guard let info = try? path.resourceValues(forKeys: keys), info.isRegularFile == true,
                  let date = info.contentModificationDate, let bytes = info.fileSize else { return nil }
            return (path, date, bytes)
        }.sorted { $0.1 > $1.1 }
        var bytes = 0
        for (index, file) in files.enumerated() {
            if index >= 192 || Date().timeIntervalSince(file.1) > maxAge || bytes + file.2 > maxTotalBytes {
                try? FileManager.default.removeItem(at: file.0)
            } else { bytes += file.2 }
        }
    }
}
