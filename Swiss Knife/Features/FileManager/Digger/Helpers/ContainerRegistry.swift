//
//  ContainerRegistry.swift
//  Digger
//
//  Persistent cache for container lookups. pathleak scans are expensive, so
//  remember every container we've already resolved and reuse it across launches.
//

import Foundation

struct CachedContainer: Codable, Equatable {
    var path: String
    var bundleID: String
    var kind: String
    var validated: Date
}

final class ContainerRegistry {
    static let shared = ContainerRegistry()

    private let recordsKey = "containerRegistry.records.v1"
    private let maxInodeKey = "containerRegistry.maxInode"
    private let lock = NSLock()

    private var records: [String: CachedContainer] = [:]   // path -> record
    private var bundleIndex: [String: String] = [:]        // bundleID -> path
    private var didLoad = false

    /// Highest inode value that we know is enough to enumerate Data/Application.
    /// Saved after a successful scan so the next launch can skip the ramp.
    var maxInode: Int {
        get { UserDefaults.standard.integer(forKey: maxInodeKey) }
        set { UserDefaults.standard.set(newValue, forKey: maxInodeKey) }
    }

    var count: Int {
        lock.lock(); loadIfNeeded(); let n = records.count; lock.unlock()
        return n
    }

    func path(for bundleID: String, validate: Bool = true) -> String? {
        lock.lock()
        loadIfNeeded()
        let cached = bundleIndex[bundleID]
        lock.unlock()

        guard let cached else { return nil }

        if validate, !fm.fileExists(atPath: cached) {
            remove(path: cached)
            return nil
        }
        return cached
    }

    func bundleID(forPath path: String) -> String? {
        lock.lock(); loadIfNeeded(); let bid = records[path]?.bundleID; lock.unlock()
        return bid
    }

    func kind(forPath path: String) -> String? {
        lock.lock(); loadIfNeeded(); let kind = records[path]?.kind; lock.unlock()
        return kind
    }

    /// A stable snapshot for diagnostics and the container inspector.
    func allRecords() -> [CachedContainer] {
        lock.lock(); loadIfNeeded()
        let values = records.values.sorted { $0.bundleID < $1.bundleID }
        lock.unlock()
        return values
    }

    func record(path: String, bundleID: String, kind: String) {
        recordBatch([(path: path, bundleID: bundleID, kind: kind)])
    }

    /// Records many containers with a single UserDefaults write.
    func recordBatch(_ items: [(path: String, bundleID: String, kind: String)]) {
        guard !items.isEmpty else { return }
        lock.lock()
        loadIfNeeded()

        var changed = false
        for item in items {
            if let old = records[item.path], old.bundleID != item.bundleID, bundleIndex[old.bundleID] == item.path {
                bundleIndex.removeValue(forKey: old.bundleID)
            }
            let fresh = CachedContainer(path: item.path, bundleID: item.bundleID, kind: item.kind, validated: Date())
            if records[item.path] != fresh { changed = true }
            records[item.path] = fresh
            bundleIndex[item.bundleID] = item.path
        }

        if changed { persist() }
        lock.unlock()
    }

    func remove(path: String) {
        lock.lock()
        loadIfNeeded()
        if let old = records.removeValue(forKey: path), bundleIndex[old.bundleID] == path {
            bundleIndex.removeValue(forKey: old.bundleID)
        }
        persist()
        lock.unlock()
    }

    /// Drops entries whose container no longer exists on disk.
    func prune() {
        lock.lock()
        loadIfNeeded()
        let stale = records.keys.filter { !fm.fileExists(atPath: $0) }
        for path in stale {
            if let old = records.removeValue(forKey: path), bundleIndex[old.bundleID] == path {
                bundleIndex.removeValue(forKey: old.bundleID)
            }
        }
        if !stale.isEmpty { persist() }
        lock.unlock()
    }

    // MARK: - persistence

    private func loadIfNeeded() {
        guard !didLoad else { return }
        didLoad = true

        guard let data = UserDefaults.standard.data(forKey: recordsKey),
              let decoded = try? JSONDecoder().decode([CachedContainer].self, from: data) else {
            return
        }

        for item in decoded {
            records[item.path] = item
            bundleIndex[item.bundleID] = item.path
        }
    }

    private func persist() {
        let values = Array(records.values)
        guard let data = try? JSONEncoder().encode(values) else { return }
        UserDefaults.standard.set(data, forKey: recordsKey)
    }
}

let containerRegistry = ContainerRegistry.shared
