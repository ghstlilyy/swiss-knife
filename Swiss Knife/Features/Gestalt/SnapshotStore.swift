//
//  SnapshotStore.swift
//  Digger
//
//  Named MobileGestalt snapshots with a key-level diff and one-tap rollback.
//  A capture is taken automatically before every Apply, so a bad tweak can
//  always be undone without remembering what was changed.
//

import Foundation
import Combine

struct MGSnapshot: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var createdAt: Date
    var fileName: String
    var note: String

    /// "auto" snapshots are created by Apply and pruned to the newest 20.
    var automatic: Bool

    init(id: UUID = UUID(), name: String, createdAt: Date = Date(), fileName: String, note: String = "", automatic: Bool = false) {
        self.id = id
        self.name = name
        self.createdAt = createdAt
        self.fileName = fileName
        self.note = note
        self.automatic = automatic
    }
}

struct MGChange: Identifiable {
    let id = UUID()
    let key: String
    /// Human-readable flattened path, e.g. `CacheExtra.<hash>`.
    let path: String
    let oldValue: String?
    let newValue: String?

    var isAddition: Bool { oldValue == nil && newValue != nil }
    var isRemoval: Bool { oldValue != nil && newValue == nil }
    var isModification: Bool { oldValue != nil && newValue != nil }

    var symbol: String {
        if isAddition { return "plus.circle.fill" }
        if isRemoval { return "minus.circle.fill" }
        return "arrow.triangle.2.circlepath"
    }
}

final class SnapshotStore: ObservableObject {
    static let shared = SnapshotStore()

    @Published private(set) var snapshots: [MGSnapshot] = []

    private let indexKey = "mgSnapshots.v1"
    private let directory: URL
    private let lock = NSLock()

    private init() {
        directory = swissDocumentsDirectory.appendingPathComponent("MGSnapshots", isDirectory: true)
        try? fm.createDirectoryIfNeeded(at: directory)
        load()
    }

    // MARK: - capture / restore

    @discardableResult
    func capture(name: String, data: Data, note: String = "", automatic: Bool = false) -> MGSnapshot? {
        guard !data.isEmpty else { return nil }
        let id = UUID()
        let fileName = "\(id.uuidString).plist"
        let url = directory.appendingPathComponent(fileName)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            print("(mg) snapshot write failed: \(error.localizedDescription)")
            return nil
        }

        let snapshot = MGSnapshot(id: id, name: name.isEmpty ? "Snapshot" : name, fileName: fileName, note: note, automatic: automatic)
        snapshots.insert(snapshot, at: 0)
        if automatic {
            let autos = snapshots.filter(\.automatic)
            if autos.count > 20 {
                for old in autos.dropFirst(20) {
                    delete(old, persist: false)
                }
            }
        }
        persist()
        return snapshot
    }

    @discardableResult
    func captureCurrent(named name: String, note: String = "", automatic: Bool = false) -> MGSnapshot? {
        guard let data = fm.contents(atPath: MGURL.fsGestaltURL.path) else { return nil }
        return capture(name: name, data: data, note: note, automatic: automatic)
    }

    func data(for snapshot: MGSnapshot) -> Data? {
        fm.contents(atPath: directory.appendingPathComponent(snapshot.fileName).path)
    }

    /// Writes the snapshot back through the same path as a normal Apply and
    /// updates the in-memory store.
    @discardableResult
    func restore(_ snapshot: MGSnapshot) -> (Bool, String) {
        guard let data = data(for: snapshot) else {
            return (false, "Snapshot file is missing.")
        }
        let res = mgWrite(data)
        if res {
            if let dict = NSMutableDictionary(contentsOf: MGURL.fsGestaltURL) {
                GestaltStore.shared.mgCurrentDict = dict
            }
            print("(mg) restored snapshot \(snapshot.name)")
            return (true, "Restored \(snapshot.name).")
        }
        return (false, "MobileGestalt write failed. Check access and try again.")
    }

    func delete(_ snapshot: MGSnapshot, persist persistNow: Bool = true) {
        try? fm.removeItem(at: directory.appendingPathComponent(snapshot.fileName))
        snapshots.removeAll { $0.id == snapshot.id }
        if persistNow { persist() }
    }

    func rename(_ snapshot: MGSnapshot, to name: String) {
        guard let index = snapshots.firstIndex(where: { $0.id == snapshot.id }) else { return }
        snapshots[index].name = name
        persist()
    }

    // MARK: - diff

    /// Compares two MobileGestalt plists and returns flattened key changes.
    static func changes(from oldData: Data?, to newData: Data?) -> [MGChange] {
        let old = flatten(oldData)
        let new = flatten(newData)
        let keys = Set(old.keys).union(new.keys)
        return keys.sorted().compactMap { key in
            let oldValue = old[key]
            let newValue = new[key]
            guard oldValue != newValue else { return nil }
            let short = key.replacingOccurrences(of: "CacheExtra.", with: "")
            return MGChange(key: short, path: key, oldValue: oldValue, newValue: newValue)
        }
    }

    static func currentChanges(against baseline: Data?) -> [MGChange] {
        changes(from: baseline, to: fm.contents(atPath: MGURL.fsGestaltURL.path))
    }

    /// Flattens nested dictionaries/arrays into dotted paths with short,
    /// printable values. Data is rendered as a byte count so a big CacheData
    /// blob does not flood the diff.
    static func flatten(_ data: Data?) -> [String: String] {
        guard let data,
              let root = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any] else {
            return [:]
        }
        var out: [String: String] = [:]
        func walk(_ value: Any, path: String) {
            switch value {
            case let dict as [String: Any]:
                for (key, child) in dict { walk(child, path: path.isEmpty ? key : path + "." + key) }
            case let array as [Any]:
                out[path] = "[\(array.count) items]"
            case let data as Data:
                out[path] = "<\(data.count) bytes>"
            case let number as NSNumber:
                out[path] = number.stringValue
            case let string as String:
                out[path] = string
            default:
                out[path] = String(describing: value)
            }
        }
        walk(root, path: "")
        return out
    }

    // MARK: - persistence

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: indexKey),
              let decoded = try? JSONDecoder().decode([MGSnapshot].self, from: data) else {
            return
        }
        snapshots = decoded.filter { fm.fileExists(atPath: directory.appendingPathComponent($0.fileName).path) }
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(snapshots) else { return }
        UserDefaults.standard.set(data, forKey: indexKey)
    }
}

enum MGDanger {
    /// Keys that can break boot, Face ID, Siri or activation. Applying them is
    /// allowed, but only after an explicit confirmation that names them.
    static let criticalHashes: Set<String> = [
        MGKey.prodType, MGKey.hardwareModel, MGKey.cpuModel,
        MGKey.storeDemo, MGKey.intInstall, MGKey.intStorage,
        MGKey.regionCode, MGKey.regionSysconfig, MGKey.appIntell,
        MGKey.version, MGKey.build, MGKey.hardwareModel,
        MGKey.ipadosCacheEx[0], MGKey.stageMgr
    ]

    static let criticalLiterals: Set<String> = [
        "UIParallaxCapability", "CacheData"
    ]

    static func isCritical(_ key: String) -> Bool {
        criticalHashes.contains(key) || criticalLiterals.contains(key)
    }

    static func warning(for key: String) -> String? {
        if key == MGKey.storeDemo {
            return "StoreDemoMode changes retail behaviour and can leave the device in demo mode."
        }
        if key == MGKey.prodType || key == MGKey.hardwareModel || key == MGKey.cpuModel {
            return "Changing the device identity can break Face ID, Siri and software updates."
        }
        if key == MGKey.regionCode || key == MGKey.regionSysconfig {
            return "Region spoofing can break the App Store, camera sounds and regional services."
        }
        if key == MGKey.appIntell {
            return "Apple Intelligence eligibility spoofing can break Siri and Face ID."
        }
        if key == MGKey.version || key == MGKey.build {
            return "Version spoofing can break OTA updates and version checks."
        }
        if key == MGKey.stageMgr || key == MGKey.ipadosCacheEx[0] {
            return "iPadOS UI mode can softbrick devices with an alphanumeric passcode."
        }
        if key == "CacheData" {
            return "CacheData is the binary MobileGestalt cache; a bad patch can prevent the device from booting."
        }
        if criticalHashes.contains(key) || criticalLiterals.contains(key) {
            return "This key changes device identity or system behaviour and may not be reversible."
        }
        return nil
    }
}
