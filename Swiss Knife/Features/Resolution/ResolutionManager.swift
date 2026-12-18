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
    static let backupPlistPath = "/private/var/mobile/Library/Preferences/com.apple.iokit.IOMobileGraphicsFamily.native.plist"

    private static let prefsDirectory = "/private/var/mobile/Library/Preferences"
    private static let prefsPlistName = "com.apple.iokit.IOMobileGraphicsFamily.plist"
    private static let nativeBackupPlistName = "com.apple.iokit.IOMobileGraphicsFamily.native.plist"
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

        // 1. Save native backup plist inside the granted scope and keep the first
        // (true native) backup untouched when applying another custom resolution.
        // 2. Write custom resolution plist
        try withPreferencesAccess(requireWritable: true) { prefsDir in
            let plistPath = (prefsDir as NSString).appendingPathComponent(Self.prefsPlistName)
            let backupPath = (prefsDir as NSString).appendingPathComponent(Self.nativeBackupPlistName)
            if !fm.fileExists(atPath: backupPath) {
                try writeBackupPlist(at: backupPath, nativeWidth: nativeWidth, nativeHeight: nativeHeight)
            }
            if fm.fileExists(atPath: plistPath) {
                try? fm.removeItem(atPath: plistPath)
            }

            let dict: [String: Any] = [
                Self.widthKey: width,
                Self.heightKey: height
            ]
            let data: Data
            do {
                data = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
            } catch {
                throw ResolutionManagerError.ioFailed(plistPath, error.localizedDescription)
            }

            do {
                try data.write(to: URL(fileURLWithPath: plistPath), options: .atomic)
            } catch {
                try data.write(to: URL(fileURLWithPath: plistPath), options: [])
            }

            guard let saved = try? readSize(at: plistPath), saved == size else {
                throw ResolutionManagerError.verificationFailed
            }
        }

        _ = Self.updatePreferencesCache(width: width, height: height)
        Self.flushPreferencesCache()
        Self.log("Сохранено: \(size.label) (нативный бэкап подготовлен)")
    }

    private func writeBackupPlist(at path: String, nativeWidth: Int, nativeHeight: Int) throws {
        let dict: [String: Any] = [
            Self.widthKey: nativeWidth,
            Self.heightKey: nativeHeight
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .binary, options: 0)
        let url = URL(fileURLWithPath: path)
        try? FileManager.default.removeItem(at: url)
        do {
            try data.write(to: url, options: .atomic)
        } catch {
            try data.write(to: url, options: [])
        }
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
            let backupPath = (prefsDir as NSString).appendingPathComponent(Self.nativeBackupPlistName)
            if fm.fileExists(atPath: plistPath) {
                try fm.removeItem(atPath: plistPath)
            }
            if fm.fileExists(atPath: backupPath) {
                try? fm.removeItem(atPath: backupPath)
            }
        }

        _ = Self.updatePreferencesCache(width: nil, height: nil)
        Self.flushPreferencesCache()
        Self.log("Сброшено до нативного")
    }

    // MARK: - Applying

    static func applyDisplayStack() {
        flushPreferencesCache()
        usleep(200_000)

        let displayServices = [
            "com.apple.backboard.hid.services",
            "com.apple.backboard.hid-services.xpc",
            "com.apple.backboard.display.services",
            "com.apple.iohideventsystem",
            "com.apple.backboard.TouchDeliveryPolicyServer"
        ]
        for service in displayServices {
            crashService(service)
        }
        usleep(400_000)

        killProcess("SpringBoard", signal: "-9")
    }

    static func flushPreferencesCache() {
        let services = [
            "com.apple.cfprefsd.daemon",
            "com.apple.cfprefsd.agent",
            "com.apple.cfprefsd.xpc.daemon",
            "com.apple.cfprefsd.xpc.agent"
        ]
        for service in services {
            crashService(service)
        }

        killProcess("cfprefsd", signal: "-9")
        usleep(800_000)
    }

    // MARK: - CFPreferences

    @discardableResult
    private static func updatePreferencesCache(width: Int?, height: Int?) -> Bool {
        let widthValue: CFPropertyList? = width.map { NSNumber(value: $0) }
        let heightValue: CFPropertyList? = height.map { NSNumber(value: $0) }

        CFPreferencesSetValue(widthKey as CFString, widthValue, domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
        CFPreferencesSetValue(heightKey as CFString, heightValue, domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)

        return CFPreferencesSynchronize(domain as CFString, kCFPreferencesCurrentUser, kCFPreferencesAnyHost)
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

    private func readSize(at path: String) throws -> ResolutionSize? {
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        guard let object = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil),
              let dict = object as? [String: Any],
              let width = (dict[Self.widthKey] as? NSNumber)?.intValue,
              let height = (dict[Self.heightKey] as? NSNumber)?.intValue else {
            return nil
        }
        return ResolutionSize(width: width, height: height)
    }

    // MARK: - System services

    private static func crashService(_ name: String) {
        guard let serviceName = strdup(name) else { return }
        defer { free(serviceName) }
        xpc_crasher(serviceName)
    }

    private static func killProcess(_ name: String, signal: String) {
        let fm = FileManager.default
        let searchPaths = ["/usr/bin/killall", "/bin/killall", "/var/jb/usr/bin/killall"]
        guard let executable = searchPaths.first(where: { fm.isExecutableFile(atPath: $0) }) else { return }

        var pid: pid_t = 0
        let args: [UnsafeMutablePointer<CChar>?] = [
            strdup("killall"),
            strdup(signal),
            strdup(name),
            nil
        ]
        defer {
            for arg in args where arg != nil { free(arg) }
        }

        guard posix_spawn(&pid, executable, nil, nil, args, environ) == 0 else { return }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 {
            if errno != EINTR { break }
        }
    }

    private static func log(_ message: String) {
        DispatchQueue.main.async {
            globallogger.log("[Разрешение] \(message)")
        }
    }
}
