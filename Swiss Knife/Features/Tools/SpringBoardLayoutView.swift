//
//  SpringBoardLayoutView.swift
//  Digger
//
//  Back up, export and restore the SpringBoard icon layout. Editing the plist
//  by hand is intentionally not offered: the safe workflow is backup → change
//  on the home screen → backup, and restore if something breaks.
//

import SwiftUI
import UniformTypeIdentifiers

struct LayoutFile: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let exists: Bool
    let size: Int
    let modified: Date?
}

struct LayoutBackup: Identifiable, Hashable {
    var id: String { folder.path }
    let folder: URL
    let date: Date
    let files: [URL]
}

struct SpringBoardLayoutView: View {
    @State private var files: [LayoutFile] = []
    @State private var backups: [LayoutBackup] = []
    @State private var showImporter = false
    @State private var pendingRestore: LayoutBackup?
    @State private var pendingImport: URL?
    @State private var isWorking = false

    private let paths = [
        "/var/mobile/Library/SpringBoard/IconState.plist",
        "/var/mobile/Library/SpringBoard/IconLayoutState.plist",
        "/var/mobile/Library/SpringBoard/IconSupportState.plist",
        "/var/mobile/Library/SpringBoard/DesiredIconState.plist"
    ]

    private var backupRoot: URL {
        swissDocumentsDirectory.appendingPathComponent("SpringBoard Backups", isDirectory: true)
    }

    var body: some View {
        List {
            Section {
                ForEach(files) { file in
                    HStack(spacing: 10) {
                        Image(systemName: file.exists ? "doc.badge.checkmark" : "doc.badge.xmark")
                            .foregroundStyle(file.exists ? .green : .secondary)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(URL(fileURLWithPath: file.path).lastPathComponent)
                            if file.exists {
                                Text("\(DiagnosticsReport.bytes(UInt64(max(0, file.size)))) · \(file.modified?.formatted(date: .abbreviated, time: .shortened) ?? "")")
                                    .font(.caption2).foregroundStyle(.secondary)
                            } else {
                                Text(DGL("not present", "отсутствует")).font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if file.exists {
                            Menu {
                                Button {
                                    presentShareSheet(with: URL(fileURLWithPath: file.path))
                                } label: { Label(DGL("Share", "Поделиться"), systemImage: "square.and.arrow.up") }
                                Button {
                                    if let dict = getFileDict(URL(fileURLWithPath: file.path)) {
                                        UIPasteboard.general.string = dict.description
                                    }
                                } label: { Label(DGL("Copy Summary", "Скопировать сводку"), systemImage: "doc.on.doc") }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                            }
                        }
                    }
                }
            } header: {
                HeaderLabel(DGL("Current Layout", "Текущая раскладка"), symbol: "square.grid.3x3")
            } footer: {
                Text(DGL("IconState.plist is the home-screen layout. IconLayoutState holds folder and page geometry. Back these up before experiments.",
                       "IconState.plist — раскладка домашнего экрана. IconLayoutState хранит папки и страницы. Сделайте бэкап перед экспериментами."))
            }

            Section {
                Button {
                    createBackup()
                } label: {
                    HStack {
                        if isWorking { ProgressView().controlSize(.small) }
                        Label(DGL("Back Up Now", "Сделать бэкап"), systemImage: "externaldrive.badge.plus")
                    }
                }
                .disabled(isWorking)
                Button {
                    showImporter = true
                } label: {
                    Label(DGL("Import Backup Folder", "Импортировать папку бэкапа"), systemImage: "folder.badge.plus")
                }
            } header: {
                HeaderLabel(DGL("Backup", "Бэкап"), symbol: "clock.arrow.circlepath")
            }

            Section {
                if backups.isEmpty {
                    Text(DGL("No backups yet.", "Бэкапов пока нет.")).foregroundStyle(.secondary)
                }
                ForEach(backups) { backup in
                    Button {
                        pendingRestore = backup
                    } label: {
                        HStack {
                            Image(systemName: "clock.arrow.circlepath")
                            VStack(alignment: .leading, spacing: 2) {
                                Text(backup.date.formatted(date: .abbreviated, time: .shortened)).foregroundStyle(.primary)
                                Text("\(backup.files.count) " + DGL("files", "файлов"))
                                    .font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    }
                    .contextMenu {
                        Button { pendingRestore = backup } label: {
                            Label(DGL("Restore", "Восстановить"), systemImage: "arrow.uturn.backward")
                        }
                        Button {
                            presentShareSheet(with: backup.folder)
                        } label: { Label(DGL("Share", "Поделиться"), systemImage: "square.and.arrow.up") }
                        Button(role: .destructive) {
                            try? fm.removeItem(at: backup.folder)
                            reload()
                        } label: { Label(DGL("Delete", "Удалить"), systemImage: "trash") }
                    }
                }
            } header: {
                HeaderLabel(DGL("Backups", "Бэкапы"), symbol: "archivebox")
            }
        }
        .navigationTitle(DGL("SpringBoard Layout", "Раскладка SpringBoard"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { pendingImport = url }
        }
        .alert(DGL("Restore layout?", "Восстановить раскладку?"), isPresented: Binding(
            get: { pendingRestore != nil },
            set: { if !$0 { pendingRestore = nil } }
        )) {
            Button(DGL("Cancel", "Отмена"), role: .cancel) { pendingRestore = nil }
            Button(DGL("Restore", "Восстановить"), role: .destructive) {
                if let backup = pendingRestore { restore(backup) }
                pendingRestore = nil
            }
        } message: {
            Text(DGL("SpringBoard will need a respring. Current files are backed up first.",
                   "Потребуется респринг SpringBoard. Текущие файлы сначала будут сохранены."))
        }
        .alert(DGL("Import backup?", "Импортировать бэкап?"), isPresented: Binding(
            get: { pendingImport != nil },
            set: { if !$0 { pendingImport = nil } }
        )) {
            Button(DGL("Cancel", "Отмена"), role: .cancel) { pendingImport = nil }
            Button(DGL("Import", "Импортировать")) {
                if let url = pendingImport { importFolder(url) }
                pendingImport = nil
            }
        } message: {
            Text(DGL("Copies the folder into Swiss Knife's backup list. Nothing is restored yet.",
                   "Копирует папку в список бэкапов Swiss Knife. Восстановление не выполняется."))
        }
    }

    private func reload() {
        files = paths.map { path in
            let attrs = try? fm.attributesOfItem(atPath: path)
            return LayoutFile(
                path: path,
                exists: fm.fileExists(atPath: path),
                size: (attrs?[.size] as? NSNumber)?.intValue ?? 0,
                modified: attrs?[.modificationDate] as? Date
            )
        }

        try? fm.createDirectoryIfNeeded(at: backupRoot)
        let folders = (try? fm.contentsOfDirectory(at: backupRoot, includingPropertiesForKeys: [.contentModificationDateKey], options: .skipsHiddenFiles)) ?? []
        backups = folders.compactMap { folder in
            let contents = (try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
            let date = (try? folder.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate ?? Date.distantPast
            return LayoutBackup(folder: folder, date: date, files: contents)
        }
        .sorted { $0.date > $1.date }
    }

    private func createBackup() {
        isWorking = true
        DispatchQueue.global(qos: .userInitiated).async {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let folder = backupRoot.appendingPathComponent(stamp, isDirectory: true)
            try? fm.createDirectoryIfNeeded(at: folder)
            for path in paths where fm.fileExists(atPath: path) {
                let dest = folder.appendingPathComponent(URL(fileURLWithPath: path).lastPathComponent)
                if let data = access.read(path) {
                    try? data.write(to: dest)
                }
            }
            DispatchQueue.main.async {
                isWorking = false
                reload()
            }
        }
    }

    private func restore(_ backup: LayoutBackup) {
        let snapshot = backup
        DispatchQueue.global(qos: .userInitiated).async {
            // Back up the current state first.
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            let safety = backupRoot.appendingPathComponent("pre-restore-\(stamp)", isDirectory: true)
            try? fm.createDirectoryIfNeeded(at: safety)
            for path in paths where fm.fileExists(atPath: path) {
                if let data = access.read(path) {
                    try? data.write(to: safety.appendingPathComponent(URL(fileURLWithPath: path).lastPathComponent))
                }
            }

            var restored = 0
            for file in snapshot.files {
                guard let data = try? Data(contentsOf: file) else { continue }
                let target = "/var/mobile/Library/SpringBoard/\(file.lastPathComponent)"
                if access.write(data, to: target).0 { restored += 1 }
            }
            DispatchQueue.main.async {
                reload()
                Alertinator.shared.alert(
                    title: restored > 0 ? DGL("Layout restored", "Раскладка восстановлена") : DGL("Restore failed", "Ошибка восстановления"),
                    body: DGL("\(restored) files written. Respring to apply.", "Записано файлов: \(restored). Сделайте респринг."),
                    actionLabel: DGL("Respring", "Респринг"),
                    action: { DiggerManager.shared.shouldRespring = true }
                )
            }
        }
    }

    private func importFolder(_ url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let folder = backupRoot.appendingPathComponent("imported-\(stamp)", isDirectory: true)
        do {
            try fm.createDirectoryIfNeeded(at: folder)
            let children = try fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)
            for child in children where child.pathExtension == "plist" {
                try? fm.copyItem(at: child, to: folder.appendingPathComponent(child.lastPathComponent))
            }
            reload()
        } catch {
            Alertinator.shared.alert(title: DGL("Import failed", "Ошибка импорта"), body: error.localizedDescription)
        }
    }
}
