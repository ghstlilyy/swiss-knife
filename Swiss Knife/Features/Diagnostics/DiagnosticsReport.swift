//
//  DiagnosticsReport.swift
//  Digger
//
//  One text report shared by the in-app diagnostics screen and the support
//  bundle. It answers the questions support actually needs: which iOS build,
//  which signature, which exploit is alive, and whether MobileGestalt is
//  writable right now.
//

import Foundation
import UIKit

enum DiagnosticsReport {

    static func deviceSummary() -> String {
        let process = ProcessInfo.processInfo
        var lines: [String] = []
        lines.append("Swiss Knife \(AppInfo.appVersion) (\(AppInfo.appBuild)) \(build)")
        lines.append("iOS \(vrs.majorVersion).\(vrs.minorVersion).\(vrs.patchVersion) (\(buildNumber()))")
        lines.append("Model: \(machineName())")
        lines.append("Name: \(UIDevice.current.name)")
        lines.append("Idiom: \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")")
        lines.append("Cores: \(process.processorCount) (\(process.activeProcessorCount) active)")
        lines.append("Memory: \(bytes(process.physicalMemory))")
        lines.append("Uptime: \(duration(process.systemUptime))")
        lines.append("Locale: \(Locale.current.identifier)")
        lines.append("Language: \(AppLocalization.selectedLanguageCode)")
        return lines.joined(separator: "\n")
    }

    static func signatureSummary() -> String {
        var lines: [String] = []
        if let diag = Hotd0g.shared.diagnostics() {
            lines.append("Siri entitlement: \(diag.siri ? "yes" : "no")")
            lines.append("get-task-allow: \(diag.getTaskAllow ? "yes" : "no")")
            lines.append("Provisioning: \(diag.provisioningLabel)")
            if !diag.profileName.isEmpty { lines.append("Profile name: \(diag.profileName)") }
            if !diag.teamIdentifier.isEmpty { lines.append("Team: \(diag.teamIdentifier)") }
            if !diag.applicationIdentifier.isEmpty { lines.append("App ID: \(diag.applicationIdentifier)") }
            lines.append("Bundle: \(diag.bundleIdentifier.isEmpty ? Bundle.main.bundleIdentifier ?? "?" : diag.bundleIdentifier)")
            if let expires = diag.expires {
                lines.append("Profile expires: \(expires.formatted(date: .abbreviated, time: .shortened))")
            }
            lines.append("mach-lookup: \(diag.machLookup < 0 ? "unknown" : diag.machLookup == 0 ? "allowed" : "denied")")
            lines.append("debugged: \(diag.debugged < 0 ? "unknown" : diag.debugged == 1 ? "yes" : "no")")
            lines.append("JIT allowed: \(diag.jit < 0 ? "unknown" : diag.jit == 1 ? "yes (not required)" : "no (not required)")")
            if let reason = diag.blockingReason {
                lines.append("hotd0g blocker: \(reason)")
            }
        } else {
            lines.append("Signature diagnostics unavailable (hotd0g shim did not report).")
        }

        switch Hotd0g.shared.availability {
        case .available(let control):
            lines.append("hotd0g: active (\(control))")
        case .unavailable(let reason):
            lines.append("hotd0g: unavailable — \(reason)")
        case .checking:
            lines.append("hotd0g: not probed")
        case .disabled:
            lines.append("hotd0g: disabled in Settings")
        }
        return lines.joined(separator: "\n")
    }

    static func accessSummary() -> String {
        var lines: [String] = []
        for probe in access.probe() {
            let status = probe.ok ? "OK" : "FAIL"
            lines.append("[\(status)] \(probe.method.title) — \(String(format: "%.1f ms", probe.milliseconds)) — \(probe.detail)")
        }
        return lines.joined(separator: "\n")
    }

    static func gestaltSummary() -> String {
        let path = MGURL.fsGestaltURL.path
        var lines: [String] = []
        lines.append("Path: \(path)")
        lines.append("Exists: \(fm.fileExists(atPath: path) ? "yes" : "no")")
        lines.append("Readable: \(fm.isReadableFile(atPath: path) ? "yes" : "no")")
        lines.append("Writable: \(fm.isWritableFile(atPath: path) ? "yes" : "no")")
        if let attrs = try? fm.attributesOfItem(atPath: path) {
            if let size = attrs[.size] as? NSNumber { lines.append("Size: \(size.intValue) bytes") }
            if let date = attrs[.modificationDate] as? Date { lines.append("Modified: \(date.formatted())") }
        }
        lines.append("Original backup: \(fm.fileExists(atPath: MGURL.savedGestaltURL.path) ? "present" : "missing")")
        lines.append("Snapshots: \(SnapshotStore.shared.snapshots.count)")
        let current = fm.contents(atPath: path)
        let original = fm.contents(atPath: MGURL.savedGestaltURL.path)
        let changes = SnapshotStore.changes(from: original, to: current)
        lines.append("Keys changed vs original: \(changes.count)")
        for change in changes.prefix(40) {
            lines.append("  \(change.key): \(change.oldValue ?? "∅") -> \(change.newValue ?? "∅")")
        }
        return lines.joined(separator: "\n")
    }

    static func containerSummary() -> String {
        let records = containerRegistry.allRecords()
        var lines: [String] = ["Known containers: \(records.count)"]
        for record in records.prefix(200) {
            lines.append("\(record.bundleID)\t\(record.path)")
        }
        if records.count > 200 { lines.append("… \(records.count - 200) more") }
        return lines.joined(separator: "\n")
    }

    static func fullReport() -> String {
        [
            "=== DEVICE ===", deviceSummary(),
            "\n=== SIGNATURE / HOTD0G ===", signatureSummary(),
            "\n=== ACCESS MATRIX ===", accessSummary(),
            "\n=== MOBILEGESTALT ===", gestaltSummary(),
            "\n=== CONTAINERS ===", containerSummary(),
            "\n=== RECENT LOG ===", String(DiggerManager.shared.logOutput.suffix(40_000))
        ].joined(separator: "\n")
    }

    // MARK: - formatting

    static func bytes(_ value: UInt64) -> String {
        let formatter = ByteCountFormatter()
        formatter.countStyle = .memory
        return formatter.string(fromByteCount: Int64(value))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        let s = Int(seconds)
        let d = s / 86_400
        let h = (s % 86_400) / 3_600
        let m = (s % 3_600) / 60
        if d > 0 { return "\(d)d \(h)h \(m)m" }
        if h > 0 { return "\(h)h \(m)m" }
        return "\(m)m"
    }
}

/// Builds a single zip with the report, device facts and the current log so a
/// bug report is one tap instead of ten screenshots.
final class SupportBundle {
    static let shared = SupportBundle()

    private init() {}

    func make(includePrivateData: Bool = false) -> URL? {
        let stamp = ISO8601DateFormatter().string(from: Date())
            .replacingOccurrences(of: ":", with: "-")
        let folder = swissTemporaryDirectory.appendingPathComponent("SwissKnifeSupport-\(stamp)", isDirectory: true)
        do {
            try fm.createDirectoryIfNeeded(at: folder)

            let report = DiagnosticsReport.fullReport()
            try report.write(to: folder.appendingPathComponent("report.txt"), atomically: true, encoding: .utf8)
            try DiagnosticsReport.containerSummary()
                .write(to: folder.appendingPathComponent("containers.tsv"), atomically: true, encoding: .utf8)

            if let plist = fm.contents(atPath: MGURL.fsGestaltURL.path) {
                try plist.write(to: folder.appendingPathComponent("MobileGestalt.current.plist"))
            }
            if let original = fm.contents(atPath: MGURL.savedGestaltURL.path) {
                try original.write(to: folder.appendingPathComponent("MobileGestalt.original.plist"))
            }

            if includePrivateData {
                let snapshots = folder.appendingPathComponent("MGSnapshots", isDirectory: true)
                try fm.createDirectoryIfNeeded(at: snapshots)
                for snapshot in SnapshotStore.shared.snapshots {
                    if let data = SnapshotStore.shared.data(for: snapshot) {
                        try data.write(to: snapshots.appendingPathComponent("\(snapshot.name.replacingOccurrences(of: "/", with: "-")).plist"))
                    }
                }
            }

            let zipURL = swissTemporaryDirectory.appendingPathComponent("SwissKnifeSupport-\(stamp).zip")
            try? fm.removeItem(at: zipURL)
            try Compression.shared.compress(paths: [folder], outputPath: zipURL, format: .zip)
            try? fm.removeItem(at: folder)
            print("(diag) support bundle at \(zipURL.path)")
            return zipURL
        } catch {
            print("(diag) support bundle failed: \(error.localizedDescription)")
            return nil
        }
    }
}
