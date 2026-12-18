//
//  ResolutionManager.swift
//  Swiss Knife
//
//  Screen resolution override for the hotd0g engine with native backup support.
//

import Foundation
import Darwin

nonisolated struct ResolutionSize: Equatable {
    static let widthRange = 320...4096
    static let heightRange = 480...4096

    let width: Int
    let height: Int

    var isValid: Bool {
        Self.widthRange.contains(width) && Self.heightRange.contains(height)
    }

    var label: String {
        "\(width) × \(height)"
    }
}

nonisolated enum ResolutionManagerError: LocalizedError {
    case engineNotStarted
    case invalidBounds
    case verificationFailed
    case invalidPlist(String)
    case ioFailed(String, String)

    var errorDescription: String? {
        switch self {
        case .engineNotStarted:
            return L("Движок hotd0g не запущен. Нажмите «Запустить эксплойт» на главном экране.")
        case .invalidBounds:
            return L("Разрешение вне безопасных границ (320×480 – 4096×4096).")
        case .verificationFailed:
            return L("Переопределение разрешения не удалось подтвердить после записи.")
        case .invalidPlist(let path):
            return L("Не удалось декодировать список свойств по пути «%@».", path)
        case .ioFailed(let path, let reason):
            return L("Ошибка ввода-вывода для «%@»: %@", path, reason)
        }
    }
}

nonisolated final class ResolutionManager {
    static let shared = ResolutionManager()

    static let domain = "com.apple.iokit.IOMobileGraphicsFamily"
    static let plistPath = "/private/var/mobile/Library/Preferences/com.apple.iokit.IOMobileGraphicsFamily.plist"

    private static let prefsDirectory = "/private/var/mobile/Library/Preferences"
    private static let prefsPlistName = "com.apple.iokit.IOMobileGraphicsFamily.plist"
    // Old builds wrote this file directly into Preferences. Keep its name only
    // so we can clean it up; the real backup lives in the app's Documents.
    private static let legacyBackupPlistName = "com.apple.iokit.IOMobileGraphicsFamily.native.plist"
    private static let backupFileName = "com.apple.iokit.IOMobileGraphicsFamily.native.plist"
    private static let widthKey = "canvas_width"
    private static let heightKey = "canvas_height"

    private let lock = NSRecursiveLock()

    // MARK: - Engine availability

    static var isJailbreakMode: Bool {
        let raw = UserDefaults.standard.string(forKey: "selectedExploitEngine") ?? ""
        return raw.caseInsensitiveCompare("Jailbreak") == .orderedSame
            || raw.caseInsensitiveCompare("Root") == .orderedSame
    }

    static var isReady: Bool {
        isJailbreakMode || Hotd0gEngine.isStarted
    }

    // MARK: - Reading

    func currentOverride() throws -> ResolutionSize? {
        lock.lock()
        defer { lock.unlock() }

        return try withPreferencesAccess(requireWritable: false) { prefsDir in
            let plistPath = (prefsDir as NSString).appendingPathComponent(Self.prefsPlistName)
            return try readSize(at: plistPath)
        }
    }

    // MARK: - Writing

    func setResolution(width: Int, height: Int, nativeWidth: Int, nativeHeight: Int) throws {
        let size = ResolutionSize(width: width, height: height)
        guard size.isValid else {
            throw ResolutionManagerError.invalidBounds
        }

        lock.lock()
        defer { lock.unlock() }

        guard Self.isReady else {
            throw ResolutionManagerError.engineNotStarted
        }

        let fm = FileManager.default

        // Keep the original plist contents intact: only canvas_width and
        // canvas_height are updated. Replacing the whole plist used to drop
        // any other system keys and could leave SpringBoard unable to start.
        var backupDictionary: [String: Any]?

        try withPreferencesAccess(requireWritable: true) { prefsDir in
            let plistPath = (prefsDir as NSString).appendingPathComponent(Self.prefsPlistName)
            let legacyBackupPath = (prefsDir as NSString).appendingPathComponent(Self.legacyBackupPlistName)

            if fm.fileExists(atPath: legacyBackupPath) {
                try? fm.removeItem(atPath: legacyBackupPath)
            }

            var dict: [String: Any] = [:]
            if fm.fileExists(atPath: plistPath) {
                dict = try readDictionary(at: plistPath)
            }
            backupDictionary = dict

            dict[Self.widthKey] = width
            dict[Self.heightKey] = height

            let data: Data
            do {
                data = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
            } catch {
                throw ResolutionManagerError.ioFailed(plistPath, error.localizedDescription)
            }

            do {
                try data.write(to: URL(fileURLWithPath: plistPath), options: .atomic)
            } catch {
                do {
                    try data.write(to: URL(fileURLWithPath: plistPath), options: [])
                } catch let fallbackError {
                    throw ResolutionManagerError.ioFailed(plistPath, fallbackError.localizedDescription)
                }
            }

            guard let saved = try? readSize(at: plistPath), saved == size else {
                throw ResolutionManagerError.verificationFailed
            }
        }

        // Best-effort native backup inside the app sandbox, never in Preferences.
        // First (true native) backup is kept when applying another resolution.
        saveNativeBackupIfNeeded(from: backupDictionary, nativeWidth: nativeWidth, nativeHeight: nativeHeight)
        Self.log("Сохранено: \(size.label) (нативный бэкап подготовлен)")
    }

    func resetResolution() throws {
        lock.lock()
        defer { lock.unlock() }

        guard Self.isReady else {
            throw ResolutionManagerError.engineNotStarted
        }

        let fm = FileManager.default
        try withPreferencesAccess(requireWritable: true) { prefsDir in
            let plistPath = (prefsDir as NSString).appendingPathComponent(Self.prefsPlistName)
            let legacyBackupPath = (prefsDir as NSString).appendingPathComponent(Self.legacyBackupPlistName)
            if fm.fileExists(atPath: plistPath) {
                try fm.removeItem(atPath: plistPath)
            }
            if fm.fileExists(atPath: legacyBackupPath) {
                try? fm.removeItem(atPath: legacyBackupPath)
            }
        }

        removeNativeBackup()
        Self.log("Сброшено до нативного")
    }

    // MARK: - Native backup

    private static var backupDirectoryURL: URL? {
        guard let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        return documents.appendingPathComponent("ResolutionBackup", isDirectory: true)
    }

    private static var backupFileURL: URL? {
        backupDirectoryURL?.appendingPathComponent(backupFileName)
    }

    private func saveNativeBackupIfNeeded(from original: [String: Any]?, nativeWidth: Int, nativeHeight: Int) {
        let fm = FileManager.default
        guard let directory = Self.backupDirectoryURL, let url = Self.backupFileURL else { return }
        guard !fm.fileExists(atPath: url.path) else { return }

        var dict = original ?? [:]
        if dict[Self.widthKey] == nil { dict[Self.widthKey] = nativeWidth }
        if dict[Self.heightKey] == nil { dict[Self.heightKey] = nativeHeight }

        do {
            if !fm.fileExists(atPath: directory.path) {
                try fm.createDirectory(at: directory, withIntermediateDirectories: true)
            }
            let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
            try? fm.removeItem(at: url)
            do {
                try data.write(to: url, options: .atomic)
            } catch {
                try data.write(to: url, options: [])
            }
        } catch {
            Self.log("Не удалось сохранить нативный бэкап в Documents: \(error.localizedDescription)")
        }
    }

    private func removeNativeBackup() {
        guard let url = Self.backupFileURL else { return }
        try? FileManager.default.removeItem(at: url)
    }

    // MARK: - File access

    private func withPreferencesAccess<T>(requireWritable: Bool, _ body: (String) throws -> T) throws -> T {
        // Jailbreak / Root mode: write directly to Preferences like ResSet16,
        // without the hotd0g engine.
        if Self.isJailbreakMode {
            let fm = FileManager.default
            if !fm.fileExists(atPath: Self.prefsDirectory) {
                do {
                    try fm.createDirectory(atPath: Self.prefsDirectory, withIntermediateDirectories: true)
                } catch {
                    throw ResolutionManagerError.ioFailed(Self.prefsDirectory, error.localizedDescription)
                }
            }
            if requireWritable {
                let probe = (Self.prefsDirectory as NSString).appendingPathComponent(".sk_resolution_probe")
                try? fm.removeItem(atPath: probe)
                guard fm.createFile(atPath: probe, contents: Data()) else {
                    throw ResolutionManagerError.ioFailed(Self.prefsDirectory, "Jailbreak/Root: нет прав на запись в Preferences")
                }
                try? fm.removeItem(atPath: probe)
            }
            return try body(Self.prefsDirectory)
        }

        guard Hotd0gEngine.isStarted else {
            throw ResolutionManagerError.engineNotStarted
        }
        return try Hotd0gEngine.withAccess(
            path: Self.prefsDirectory,
            createDir: true,
            requireWritable: requireWritable
        ) { accessibleDir in
            try body(accessibleDir)
        }
    }

    private func readDictionary(at path: String) throws -> [String: Any] {
        let data: Data
        do {
            data = try Data(contentsOf: URL(fileURLWithPath: path))
        } catch {
            throw ResolutionManagerError.ioFailed(path, error.localizedDescription)
        }
        guard let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = object as? [String: Any] else {
            throw ResolutionManagerError.invalidPlist(path)
        }
        return dict
    }

    private func readSize(at path: String) throws -> ResolutionSize? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let dict = try readDictionary(at: path)
        guard let width = (dict[Self.widthKey] as? NSNumber)?.intValue,
              let height = (dict[Self.heightKey] as? NSNumber)?.intValue else {
            return nil
        }
        return ResolutionSize(width: width, height: height)
    }

    private static func log(_ message: String) {
        DispatchQueue.main.async {
            globallogger.log("[Разрешение] \(message)")
        }
    }
}
