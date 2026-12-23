//
//  BatchOperationsView.swift
//  Digger
//
//  F8: select several files at once and act on all of them. Deleting system
//  files in bulk is the fastest way to break a device, so the destructive
//  actions always show a confirmation with the exact list.
//

import SwiftUI
import UniformTypeIdentifiers

struct BatchOperationsView: View {
    let files: [FileItem]
    let directory: URL

    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var mgr: DiggerManager

    @State private var selected = Set<String>()
    @State private var showDeleteConfirm = false
    @State private var showMovePicker = false
    @State private var moveDestination: URL?
    @State private var isWorking = false
    @State private var status = ""

    private var selectedFiles: [FileItem] {
        files.filter { selected.contains($0.id) }
    }

    private var totalSize: Int {
        selectedFiles.reduce(0) { $0 + $1.size }
    }

    var body: some View {
        CompatNavigationStack {
            List {
                Section {
                    ForEach(files) { file in
                        Button {
                            if selected.contains(file.id) {
                                selected.remove(file.id)
                            } else {
                                selected.insert(file.id)
                            }
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: selected.contains(file.id) ? "checkmark.circle.fill" : "circle")
                                    .foregroundStyle(selected.contains(file.id) ? Color.accentColor : .secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(file.name)
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    HStack(spacing: 8) {
                                        Text(file.type == .folder ? "Folder" : file.uttype.localizedDescription ?? file.type.rawValue)
                                        if file.type != .folder {
                                            Text(DiagnosticsReport.bytes(UInt64(max(0, file.size))))
                                        }
                                    }
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                    }
                } header: {
                    HeaderLabel("Select Files", symbol: "checklist")
                } footer: {
                    Text("\(selected.count) of \(files.count) selected" +
                         (selected.isEmpty ? "" : " · \(DiagnosticsReport.bytes(UInt64(max(0, totalSize))))"))
                }

                Section {
                    Button {
                        isWorking = true
                        status = "Zipping…"
                        zipSelected()
                    } label: {
                        Label("Zip Selected", systemImage: "doc.zipper")
                    }
                    .disabled(selected.isEmpty || isWorking)

                    Button {
                        presentShareSheet(with: selectedFiles.map(\.fileURL))
                    } label: {
                        Label("Share Selected", systemImage: "square.and.arrow.up")
                    }
                    .disabled(selected.isEmpty || isWorking)

                    Button {
                        UIPasteboard.general.string = selectedFiles.map(\.fileURL.path).joined(separator: "\n")
                        Haptic.shared.play(.soft)
                        status = "Copied \(selected.count) paths."
                    } label: {
                        Label("Copy Paths", systemImage: "doc.on.doc")
                    }
                    .disabled(selected.isEmpty || isWorking)

                    Button {
                        showMovePicker = true
                    } label: {
                        Label("Move Selected…", systemImage: "folder.badge.arrow.right")
                    }
                    .disabled(selected.isEmpty || isWorking)

                    Button(role: .destructive) {
                        showDeleteConfirm = true
                    } label: {
                        Label("Delete Selected", systemImage: "trash")
                    }
                    .disabled(selected.isEmpty || isWorking)
                } header: {
                    HeaderLabel("Actions", symbol: "wand.and.stars")
                }

                if !status.isEmpty {
                    Section {
                        Text(status).font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Batch Operations")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(selected.count == files.count ? "None" : "All") {
                        if selected.count == files.count {
                            selected.removeAll()
                        } else {
                            selected = Set(files.map(\.id))
                        }
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done") { dismiss() }
                }
            }
            .alert("Delete \(selected.count) items?", isPresented: $showDeleteConfirm) {
                Button("Cancel", role: .cancel) {}
                Button("Delete", role: .destructive) { deleteSelected() }
            } message: {
                Text(selectedFiles.prefix(20).map(\.name).joined(separator: "\n") +
                     (selectedFiles.count > 20 ? "\n…" : "") +
                     "\n\nThis cannot be undone.")
            }
            .sheet(isPresented: $showMovePicker) {
                BatchMovePicker(start: directory) { destination in
                    showMovePicker = false
                    moveSelected(to: destination)
                }
            }
        }
        .onAppear {
            // Nothing preselected: bulk delete is too easy to trigger by accident.
        }
    }

    private func zipSelected() {
        let items = selectedFiles.map(\.fileURL)
        let output = directory.appendingPathComponent("Archive-\(Int(Date().timeIntervalSince1970)).zip")
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                try Compression.shared.compress(paths: items, outputPath: output, format: .zip)
                DispatchQueue.main.async {
                    isWorking = false
                    status = "Created \(output.lastPathComponent)"
                    mgr.refreshFiles.toggle()
                    presentShareSheet(with: output)
                }
            } catch {
                DispatchQueue.main.async {
                    isWorking = false
                    status = "Zip failed: \(error.localizedDescription)"
                }
            }
        }
    }

    private func deleteSelected() {
        let items = selectedFiles
        isWorking = true
        DispatchQueue.global(qos: .userInitiated).async {
            var removed = 0
            var failed: [String] = []
            for item in items {
                do {
                    try fm.removeItem(at: item.fileURL)
                    removed += 1
                } catch {
                    failed.append(item.name)
                }
            }
            DispatchQueue.main.async {
                isWorking = false
                selected.removeAll()
                mgr.refreshFiles.toggle()
                status = "Deleted \(removed)" + (failed.isEmpty ? "" : ", failed: \(failed.prefix(5).joined(separator: ", "))")
            }
        }
    }

    private func moveSelected(to destination: URL) {
        let items = selectedFiles
        isWorking = true
        DispatchQueue.global(qos: .userInitiated).async {
            var moved = 0
            var failed: [String] = []
            for item in items {
                let target = destination.appendingPathComponent(item.name)
                do {
                    try fm.moveItem(at: item.fileURL, to: target)
                    moved += 1
                } catch {
                    failed.append(item.name)
                }
            }
            DispatchQueue.main.async {
                isWorking = false
                selected.removeAll()
                mgr.refreshFiles.toggle()
                status = "Moved \(moved)" + (failed.isEmpty ? "" : ", failed: \(failed.prefix(5).joined(separator: ", "))")
            }
        }
    }
}

/// Minimal directory browser used to choose a move destination without
/// leaving the batch sheet.
struct BatchMovePicker: View {
    let start: URL
    let onPick: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var current: URL
    @State private var folders: [URL] = []

    init(start: URL, onPick: @escaping (URL) -> Void) {
        self.start = start
        self.onPick = onPick
        _current = State(initialValue: start)
    }

    var body: some View {
        CompatNavigationStack {
            List {
                Section {
                    if current.path != "/" {
                        Button {
                            current = current.deletingLastPathComponent()
                            reload()
                        } label: {
                            Label("..", systemImage: "arrow.up.left")
                        }
                    }
                    ForEach(folders, id: \.path) { folder in
                        Button {
                            current = folder
                            reload()
                        } label: {
                            Label(folder.lastPathComponent, systemImage: "folder")
                        }
                    }
                } header: {
                    HeaderLabel(current.path, symbol: "folder")
                }
            }
            .navigationTitle("Move To")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Move Here") {
                        onPick(current)
                        dismiss()
                    }
                }
            }
            .onAppear(perform: reload)
        }
    }

    private func reload() {
        let contents = (try? fm.contentsOfDirectory(at: current,
                                                    includingPropertiesForKeys: [.isDirectoryKey],
                                                    options: .skipsHiddenFiles)) ?? []
        folders = contents.filter {
            (try? $0.resourceValues(forKeys: [.isDirectoryKey]))?.isDirectory ?? false
        }
        .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}
