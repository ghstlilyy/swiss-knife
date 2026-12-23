//
//  DirectoryCache.swift
//  Digger
//
//  Small TTL cache for pathleak listings. Reopening a folder (or the browser
//  after a relaunch) no longer triggers a multi-million inode scan when the
//  directory hasn't changed.
//

import Foundation

struct DirectoryCacheEntry: Codable {
    var files: [FileItem]
    var savedAt: Date
    var dirMTime: Double?
}

enum DirectoryCache {
    static func mtime(for path: String) -> Double? {
        guard let attrs = try? fm.attributesOfItem(atPath: path),
              let date = attrs[.modificationDate] as? Date else {
            return nil
        }
        return date.timeIntervalSince1970
    }

    static func load(path: String, ttl: TimeInterval) -> [FileItem]? {
        guard ttl > 0 else { return nil }
        guard let entry: DirectoryCacheEntry = UserDefaults.standard.codable(DirectoryCacheEntry.self, forKey: key(path)) else {
            return nil
        }
        guard Date().timeIntervalSince(entry.savedAt) <= ttl else { return nil }

        // Directory mtime changes whenever children are added/removed. If it
        // moved, the cached listing is stale even when the TTL is still valid.
        if let current = mtime(for: path), let stored = entry.dirMTime, abs(current - stored) > 0.5 {
            return nil
        }
        return entry.files
    }

    static func save(files: [FileItem], path: String) {
        guard !files.isEmpty else { return }
        let entry = DirectoryCacheEntry(files: files, savedAt: Date(), dirMTime: mtime(for: path))
        UserDefaults.standard.setCodable(entry, forKey: key(path))
    }

    static func clear(path: String) {
        UserDefaults.standard.removeObject(forKey: key(path))
    }

    private static func key(_ path: String) -> String {
        "dirCache.\(path)"
    }
}
