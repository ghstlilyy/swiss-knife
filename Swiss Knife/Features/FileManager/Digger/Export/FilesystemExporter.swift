//
//  FilesystemExporter.swift
//  Digger
//
//  One-button backup of everything Digger can reach through the
//  worse_query sandbox escape. Walks the selected roots, streams every
//  readable file into a single archive and keeps a manifest of what was
//  skipped.
//

import Foundation
import Combine
import UIKit

// MARK: - Roots

struct FSExportRoot: Identifiable, Hashable {
    var id: String { path }

    let label: String
    let path: String
    let detail: String
    /// Container directories are listed with pathleak, and every child
    /// container gets its own sandbox extension (same strategy as the
    /// File Browser).
    let isContainerDirectory: Bool

    init(label: String, path: String, detail: String, isContainerDirectory: Bool = true) {
        self.label = label
        self.path = path
        self.detail = detail
        self.isContainerDirectory = isContainerDirectory
    }

    static let all: [FSExportRoot] = [
        FSExportRoot(
            label: "App Data Containers",
            path: FSPaths.appContainers,
            detail: "Documents, preferences and caches of every app"
        ),
        FSExportRoot(
            label: "App Bundles",
            path: FSPaths.appBundles,
            detail: "Installed .app bundles (large, not required for restores)"
        ),
        FSExportRoot(
            label: "App Groups",
            path: FSURL.appGroup.path,
            detail: "Shared containers used by apps and extensions"
        ),
        FSExportRoot(
            label: "Plugin Containers",
            path: FSURL.appPlugins.path,
            detail: "Data belonging to widgets and other plug-ins"
        ),
        FSExportRoot(
            label: "Plugin Bundles",
            path: FSURL.pluginBundles.path,
            detail: "Installed extension bundles"
        ),
        FSExportRoot(
            label: "Daemon Containers",
            path: FSURL.internalDaemons.path,
            detail: "Containers owned by internal daemons"
        ),
        FSExportRoot(
            label: "SystemGroup Containers",
            path: FSURL.sysGroup.path,
            detail: "System-wide shared containers"
        ),
        FSExportRoot(
            label: "System Containers",
            path: FSURL.systemData.path,
            detail: "Container data owned by the system"
        ),
        FSExportRoot(
            label: "Mobile Library",
            path: FSURL.mobileLibrary.path,
            detail: "Preferences, databases, logs and app support files"
        ),
        FSExportRoot(
            label: "Mobile Media",
            path: FSURL.mobileMedia.path,
            detail: "Photos, recordings and other user media"
        ),
        FSExportRoot(
            label: "Mobile Documents",
            path: FSURL.mobileDocuments.path,
            detail: "Documents shared by apps"
        ),
        FSExportRoot(
            label: "Databases",
            path: FSURL.varDb.path,
            detail: "System databases (keychain metadata, location, timezone)"
        ),
        FSExportRoot(
            label: "Configuration",
            path: FSURL.privateEtc.path,
            detail: "Plain-text system configuration"
        ),
        FSExportRoot(
            label: "System Library",
            path: FSURL.systemLibrary.path,
            detail: "Read-only system frameworks (very large)"
        ),
        FSExportRoot(
            label: "Swiss Knife Documents",
            path: swissDocumentsDirectory.path,
            detail: "Files Swiss Knife itself stores in its sandbox",
            isContainerDirectory: false
        )
    ]
}

// MARK: - Format

enum FSExportFormat: String, CaseIterable, Identifiable {
    case zip
    case tarGz

    var id: String { rawValue }

    var title: String {
        switch self {
        case .zip: return "ZIP"
        case .tarGz: return "TAR.GZ"
        }
    }

    var detail: String {
        switch self {
        case .zip: return "Opens almost anywhere. Best choice for browsing the result."
        case .tarGz: return "Smaller for big dumps and keeps symlinks intact."
        }
    }

    var fileExtension: String {
        switch self {
        case .zip: return "zip"
        case .tarGz: return "tar.gz"
        }
    }
}

// MARK: - Errors

private struct FSExportCancelled: Error {}
private struct FSExportAbort: Error {
    let message: String

    init(_ message: String) {
        self.message = message
    }
}

// MARK: - Exporter

final class FilesystemExporter: ObservableObject {
    static let shared = FilesystemExporter()

    @Published private(set) var isExporting = false
    @Published private(set) var currentPath = ""
    @Published private(set) var fileCount = 0
    @Published private(set) var folderCount = 0
    @Published private(set) var symlinkCount = 0
    @Published private(set) var skippedCount = 0
    @Published private(set) var errorCount = 0
    @Published private(set) var bytesWritten: Int64 = 0
    @Published private(set) var freeSpace: Int64 = 0
    @Published private(set) var finishedArchive: URL?
    @Published private(set) var lastError: String?
    @Published private(set) var wasCancelled = false

    private let stateLock = NSLock()
    private var _cancelled = false
    private let workQueue = DispatchQueue(label: "party.jailbreak.digger.filesystem-export", qos: .userInitiated)

    private init() {}

    var isCancelled: Bool {
        stateLock.lock()
        defer { stateLock.unlock() }
        return _cancelled
    }

    func cancel() {
        stateLock.lock()
        _cancelled = true
        stateLock.unlock()
    }

    func prepareForPresentation() {
        guard !isExporting else { return }

        stateLock.lock()
        _cancelled = false
        stateLock.unlock()

        finishedArchive = nil
        lastError = nil
        wasCancelled = false
        currentPath = ""
        fileCount = 0
        folderCount = 0
        symlinkCount = 0
        skippedCount = 0
        errorCount = 0
        bytesWritten = 0
        freeSpace = Self.availableSpace()
    }

    // MARK: - Start

    func start(roots: [FSExportRoot], format: FSExportFormat) {
        guard !isExporting, !roots.isEmpty else { return }

        stateLock.lock()
        _cancelled = false
        stateLock.unlock()

        isExporting = true
        finishedArchive = nil
        lastError = nil
        wasCancelled = false
        currentPath = ""
        fileCount = 0
        folderCount = 0
        symlinkCount = 0
        skippedCount = 0
        errorCount = 0
        bytesWritten = 0
        freeSpace = Self.availableSpace()

        if freeSpace > 0 && freeSpace < 400_000_000 {
            isExporting = false
            lastError = "Not enough free space. At least 400 MB is required to start an export."
            return
        }

        let outputURL = Self.makeOutputURL(format: format)
        let deviceInfo = "\(UIDevice.current.model), \(UIDevice.current.systemName) \(UIDevice.current.systemVersion)"

        workQueue.async { [weak self] in
            self?.performExport(roots: roots, outputURL: outputURL, format: format, deviceInfo: deviceInfo)
        }
    }

    // MARK: - Export loop

    private func performExport(roots: [FSExportRoot], outputURL: URL, format: FSExportFormat, deviceInfo: String) {
        let archivePath = outputURL.path
        let previousExportsPrefix = swissDocumentsDirectory.path + "/SwissKnife-Filesystem-"

        var errors: [String] = []
        var usageHandles: [Int64] = []

        var files = 0
        var folders = 0
        var symlinks = 0
        var skipped = 0
        var bytes: Int64 = 0
        var lastPublish = Date.distantPast
        var lastSpaceCheck = Date.distantPast
        var cancelled = false
        var failure: String?
        var writtenDirectories = Set<String>()

        func record(_ message: String) {
            if errors.count < 200 {
                errors.append(message)
            }
            skipped += 1
        }

        func publish(_ current: String, force: Bool = false) {
            let now = Date()
            if !force && now.timeIntervalSince(lastPublish) < 0.25 { return }
            lastPublish = now

            let snapshot = (files, folders, symlinks, skipped, errors.count, bytes, current)
            DispatchQueue.main.async {
                self.fileCount = snapshot.0
                self.folderCount = snapshot.1
                self.symlinkCount = snapshot.2
                self.skippedCount = snapshot.3
                self.errorCount = snapshot.4
                self.bytesWritten = snapshot.5
                self.currentPath = snapshot.6
            }
        }

        guard let writer = ArchiveWriter(outputURL: outputURL, format: format) else {
            DispatchQueue.main.async {
                self.isExporting = false
                self.lastError = "Could not create the archive at \(outputURL.path)."
            }
            return
        }
        defer { writer.abort() }

        /// Recursively writes `path` (and everything below it) into the archive.
        func walk(_ path: String, archiveName: String) throws {
            var stack: [(path: String, name: String)] = [(path, archiveName)]

            while let item = stack.popLast() {
                if self.isCancelled { throw FSExportCancelled() }
                if item.path == archivePath || item.path.hasPrefix(previousExportsPrefix) { continue }

                let now = Date()
                if now.timeIntervalSince(lastSpaceCheck) > 5 {
                    lastSpaceCheck = now
                    let free = Self.availableSpace()
                    DispatchQueue.main.async { self.freeSpace = free }
                    if free > 0 && free < 300_000_000 {
                        throw FSExportAbort("Ran out of free disk space. The partial archive was deleted.")
                    }
                }

                let attributes = (try? fm.attributesOfItem(atPath: item.path)) ?? [:]
                guard let type = attributes[.type] as? FileAttributeType else {
                    record("Could not read attributes of \(item.path).")
                    publish(item.path)
                    continue
                }

                let rawPermissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0o644
                let permissions = mode_t(truncatingIfNeeded: rawPermissions & 0o7777)
                let modified = (attributes[.modificationDate] as? Date) ?? Date()

                switch type {
                case .typeDirectory:
                    let directoryName = item.name + "/"
                    if !writtenDirectories.contains(directoryName) {
                        try writer.addDirectory(directoryName, permissions: permissions, modificationDate: modified)
                        writtenDirectories.insert(directoryName)
                        folders += 1
                    }

                    do {
                        let children = try fm.contentsOfDirectory(atPath: item.path)
                        for child in children.reversed() {
                            stack.append((item.path + "/" + child, item.name + "/" + child))
                        }
                    } catch {
                        record("Could not list \(item.path): \(error.localizedDescription)")
                    }

                case .typeRegular:
                    if let size = try self.readFileIntoArchive(writer: writer, path: item.path, name: item.name, permissions: permissions, modificationDate: modified) {
                        files += 1
                        bytes += size
                    } else {
                        record("Could not read \(item.path).")
                    }

                case .typeSymbolicLink:
                    if let target = try? fm.destinationOfSymbolicLink(atPath: item.path) {
                        try writer.addSymlink(item.name, target: target, permissions: permissions, modificationDate: modified)
                        symlinks += 1
                    } else {
                        record("Could not read symlink \(item.path).")
                    }

                default:
                    record("Skipped special file \(item.path).")
                }

                publish(item.path)
            }
        }

        /// Adds the archive entry for a directory (used for container roots).
        func ensureDirectoryEntry(_ path: String) throws {
            let name = "filesystem" + path + "/"
            if writtenDirectories.contains(name) { return }

            let attributes = (try? fm.attributesOfItem(atPath: path)) ?? [:]
            let rawPermissions = (attributes[.posixPermissions] as? NSNumber)?.intValue ?? 0o755
            let modified = (attributes[.modificationDate] as? Date) ?? Date()

            try writer.addDirectory(name, permissions: mode_t(truncatingIfNeeded: rawPermissions & 0o7777), modificationDate: modified)
            writtenDirectories.insert(name)
            folders += 1
        }

        /// Writes all intermediate parents of `path` so archives extract cleanly.
        func ensureParents(_ path: String) throws {
            let components = path.split(separator: "/").map(String.init)
            guard components.count > 1 else { return }

            var prefix = "filesystem"
            for component in components.dropLast() {
                prefix += "/" + component
                let name = prefix + "/"
                if writtenDirectories.contains(name) { continue }
                try writer.addDirectory(name, permissions: mode_t(0o755), modificationDate: Date())
                writtenDirectories.insert(name)
            }
        }

        /// Lists every direct child of a container directory with pathleak and
        /// exports each child with its own sandbox extension.
        func exportContainer(_ root: FSExportRoot) throws {
            try ensureParents(root.path)
            try ensureDirectoryEntry(root.path)

            publish("Scanning \(root.path)...", force: true)

            var children = fsHandlers.getDirPaths(root.path, maxInode: Self.inodeLimit())

            if children.isEmpty {
                // pathleak can fail on exotic setups; try a plain listing as a fallback.
                if let direct = try? fm.contentsOfDirectory(atPath: root.path) {
                    children = direct.map { root.path + "/" + $0 }
                }
            }

            if children.isEmpty {
                errors.append("Found no entries in \(root.path). Try a higher inode value in File Browser settings and export again.")
                return
            }

            for child in children {
                if self.isCancelled { throw FSExportCancelled() }
                if child == archivePath { continue }

                let hot = Hotd0g.shared.ensureAccess(to: child)
                var grant: (Bool, Int64, String) = (false, 0, "")
                if !hot {
                    grant = wq.grantAccess(path: child)
                }
                defer {
                    if grant.0 {
                        wq.releaseHandle(grant.1)
                    }
                }

                if !hot && !grant.0 && !fm.isReadableFile(atPath: child) {
                    record("\(child): no access (\(grant.2)).")
                    continue
                }

                try walk(child, archiveName: "filesystem" + child)
            }
        }

        do {
            for root in roots {
                if self.isCancelled { throw FSExportCancelled() }

                // Grant before fileExists: the sandbox can hide the path from
                // stat() even though hotd0g / worse_query can reach it.
                let hot = Hotd0g.shared.ensureAccess(to: root.path)

                guard fm.fileExists(atPath: root.path) else {
                    errors.append("\(root.path) does not exist on this device.")
                    continue
                }

                if root.isContainerDirectory {
                    try exportContainer(root)
                } else {
                    var grant: (Bool, Int64, String) = (false, 0, "")
                    if !hot {
                        grant = wq.grantAccess(path: root.path)
                    }
                    if grant.0 {
                        usageHandles.append(grant.1)
                    } else if !hot && !fm.isReadableFile(atPath: root.path) {
                        errors.append("\(root.path): no access (\(grant.2)).")
                        continue
                    }

                    try ensureParents(root.path)
                    try walk(root.path, archiveName: "filesystem" + root.path)
                }
            }
        } catch is FSExportCancelled {
            cancelled = true
        } catch let abort as FSExportAbort {
            failure = abort.message
        } catch {
            failure = error.localizedDescription
        }

        for handle in usageHandles {
            wq.releaseHandle(handle)
        }

        publish("", force: true)

        if cancelled {
            writer.abort()
            try? fm.removeItem(at: outputURL)
            DispatchQueue.main.async {
                self.isExporting = false
                self.wasCancelled = true
                self.currentPath = ""
                self.freeSpace = Self.availableSpace()
            }
            return
        }

        if let failure = failure {
            writer.abort()
            try? fm.removeItem(at: outputURL)
            DispatchQueue.main.async {
                self.isExporting = false
                self.lastError = failure
                self.currentPath = ""
                self.freeSpace = Self.availableSpace()
            }
            return
        }

        let manifest = Self.makeManifest(
            roots: roots,
            deviceInfo: deviceInfo,
            files: files,
            folders: folders,
            symlinks: symlinks,
            skipped: skipped,
            bytes: bytes,
            errors: errors
        )

        do {
            try writer.addData(Data(manifest.utf8), path: "EXPORT-MANIFEST.txt")
            try writer.finish()
        } catch {
            writer.abort()
            try? fm.removeItem(at: outputURL)
            DispatchQueue.main.async {
                self.isExporting = false
                self.lastError = error.localizedDescription
                self.currentPath = ""
                self.freeSpace = Self.availableSpace()
            }
            return
        }

        DispatchQueue.main.async {
            self.isExporting = false
            self.currentPath = ""
            self.finishedArchive = outputURL
            self.freeSpace = Self.availableSpace()
        }
    }

    // MARK: - Files

    private func readFileIntoArchive(writer: ArchiveWriter, path: String, name: String, permissions: mode_t, modificationDate: Date) throws -> Int64? {
        var fd: Int32 = -1
        path.withCString { cPath in
            fd = open(cPath, O_RDONLY)
        }

        guard fd >= 0 else {
            print("(export) open failed for \(path): \(String(cString: strerror(errno)))")
            return nil
        }
        defer { close(fd) }

        var fileStat = stat()
        guard fstat(fd, &fileStat) == 0 else {
            print("(export) fstat failed for \(path): \(String(cString: strerror(errno)))")
            return nil
        }

        let size = Int64(fileStat.st_size)
        try writer.beginFile(name, size: size, permissions: permissions, modificationDate: modificationDate)
        let written = try writer.writeFileContents(fd: fd, limit: size)
        try writer.endFile()
        return written
    }

    // MARK: - Helpers

    private static func inodeLimit() -> Int? {
        let stored = UserDefaults.standard.integer(forKey: "fmInode")
        return stored > 0 ? stored : nil
    }

    private static func makeOutputURL(format: FSExportFormat) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd-HHmmss"
        let stamp = formatter.string(from: Date())

        var url = swissDocumentsDirectory.appendingPathComponent("SwissKnife-Filesystem-\(stamp).\(format.fileExtension)")
        var counter = 2
        while fm.fileExists(atPath: url.path) {
            url = swissDocumentsDirectory.appendingPathComponent("SwissKnife-Filesystem-\(stamp)-\(counter).\(format.fileExtension)")
            counter += 1
        }
        return url
    }

    static func availableSpace() -> Int64 {
        let url = swissDocumentsDirectory

        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let capacity = values.volumeAvailableCapacityForImportantUsage {
            return Int64(capacity)
        }

        if let values = try? url.resourceValues(forKeys: [.volumeAvailableCapacityKey]),
           let capacity = values.volumeAvailableCapacity {
            return Int64(capacity)
        }

        return 0
    }

    private static func makeManifest(roots: [FSExportRoot], deviceInfo: String, files: Int, folders: Int, symlinks: Int, skipped: Int, bytes: Int64, errors: [String]) -> String {
        var lines: [String] = []

        lines.append("Swiss Knife filesystem export")
        lines.append("Swiss Knife filesystem export")
        lines.append("Date: \(Date())")
        lines.append("Device: \(deviceInfo)")
        lines.append("")
        lines.append("Roots (archive entries are stored under filesystem/<absolute path>):")
        for root in roots {
            lines.append("  - \(root.label): \(root.path)")
        }
        lines.append("")
        lines.append("Statistics:")
        lines.append("  Files: \(files)")
        lines.append("  Folders: \(folders)")
        lines.append("  Symlinks: \(symlinks)")
        lines.append("  Skipped: \(skipped)")
        lines.append("  Bytes read: \(bytes)")
        lines.append("")

        if errors.isEmpty {
            lines.append("No errors were reported.")
        } else {
            lines.append("Errors (\(errors.count), up to 200 are recorded):")
            for error in errors {
                lines.append("  - \(error)")
            }
        }

        lines.append("")
        return lines.joined(separator: "\n")
    }
}
