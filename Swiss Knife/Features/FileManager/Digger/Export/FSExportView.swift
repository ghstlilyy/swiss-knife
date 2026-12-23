//
//  FSExportView.swift
//  Digger
//
//  Sheet for the one-button filesystem export.
//

import SwiftUI

struct FSExportView: View {
    @ObservedObject private var exporter = FilesystemExporter.shared
    @Environment(\.dismiss) private var dismiss

    @State private var selected: Set<String> = Set(FSExportRoot.all.map { $0.id })
    @State private var format: FSExportFormat = .zip

    private var selectedRoots: [FSExportRoot] {
        FSExportRoot.all.filter { selected.contains($0.id) }
    }

    var body: some View {
        CompatNavigationStack {
            content
                .navigationTitle("Export Files")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            dismiss()
                        } label: {
                            Label("Close", systemImage: "xmark").labelStyle(.iconOnly)
                        }
                        .disabled(exporter.isExporting)
                    }
                }
                .interactiveDismissDisabled(exporter.isExporting)
        }
        .onAppear {
            exporter.prepareForPresentation()
        }
    }

    @ViewBuilder
    private var content: some View {
        if exporter.isExporting {
            exportingView
        } else if let archive = exporter.finishedArchive {
            finishedView(archive)
        } else {
            setupView
        }
    }

    // MARK: - Setup

    private var setupView: some View {
        List {
            Section {
                ForEach(FSExportRoot.all) { root in
                    Toggle(isOn: binding(for: root)) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(root.label)
                            Text(root.detail)
                                .font(.footnote)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                HeaderLabel("Include", symbol: "folder")
            } footer: {
                Text("Every readable file in the selected locations is packed into one archive. A full dump of app data can easily be several gigabytes, so make sure there is enough free space.")
            }

            Section {
                Picker("Format", selection: $format) {
                    ForEach(FSExportFormat.allCases) { option in
                        Text(option.title).tag(option)
                    }
                }
                HStack {
                    Text("Free Space")
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: exporter.freeSpace, countStyle: .file))
                        .foregroundStyle(.secondary)
                }
            } header: {
                HeaderLabel("Archive", symbol: "archivebox")
            } footer: {
                Text(format.detail)
            }

            if let error = exporter.lastError {
                Section {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.red)
                } header: {
                    HeaderLabel("Last Attempt", symbol: "exclamationmark.triangle")
                }
            }

            if exporter.wasCancelled {
                Section {
                    Text("The last export was cancelled.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Button {
                    exporter.start(roots: selectedRoots, format: format)
                } label: {
                    HStack {
                        Spacer()
                        Label("Export Everything", systemImage: "square.and.arrow.up.on.square")
                            .font(.body.weight(.semibold))
                        Spacer()
                    }
                }
                .disabled(selectedRoots.isEmpty)
            } footer: {
                Text("The archive is saved in Swiss Knife's Documents folder, which is visible in the Files app under On My iPhone > Swiss Knife.")
            }
        }
    }

    // MARK: - Progress

    private var exportingView: some View {
        VStack(spacing: 24) {
            Spacer()

            ProgressView()
                .scaleEffect(1.5)

            VStack(spacing: 6) {
                Text("Exporting Filesystem")
                    .font(.headline)
                Text("Do not close Swiss Knife while the export is running. Scanning container directories can take a minute.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            Text(exporter.currentPath)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
                .lineLimit(2)
                .truncationMode(.middle)
                .frame(maxWidth: 320)
                .multilineTextAlignment(.center)

            HStack(spacing: 28) {
                statBlock("Files", "\(exporter.fileCount)")
                statBlock("Folders", "\(exporter.folderCount)")
                statBlock("Written", ByteCountFormatter.string(fromByteCount: exporter.bytesWritten, countStyle: .file))
            }

            VStack(spacing: 4) {
                if exporter.skippedCount > 0 {
                    Text("\(exporter.skippedCount) items skipped")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Text("Free space: \(ByteCountFormatter.string(fromByteCount: exporter.freeSpace, countStyle: .file))")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(role: .destructive) {
                exporter.cancel()
            } label: {
                Text("Cancel Export")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.bordered)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    // MARK: - Finished

    private func finishedView(_ archive: URL) -> some View {
        VStack(spacing: 20) {
            Spacer()

            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 54))
                .foregroundStyle(.green)

            VStack(spacing: 4) {
                Text("Export Complete")
                    .font(.title2.weight(.bold))
                Text(archive.lastPathComponent)
                    .font(.footnote.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(sizeString(for: archive))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 28) {
                statBlock("Files", "\(exporter.fileCount)")
                statBlock("Folders", "\(exporter.folderCount)")
                statBlock("Skipped", "\(exporter.skippedCount)")
            }

            if exporter.errorCount > 0 {
                Text("Some files could not be read and were skipped. Details are in EXPORT-MANIFEST.txt inside the archive.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            }

            Spacer()

            VStack(spacing: 12) {
                Button {
                    presentShareSheet(with: archive)
                } label: {
                    Label("Share Archive", systemImage: "square.and.arrow.up")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)

                Button {
                    dismiss()
                } label: {
                    Text("Done")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
    }

    // MARK: - Helpers

    private func binding(for root: FSExportRoot) -> Binding<Bool> {
        Binding(
            get: { selected.contains(root.id) },
            set: { isOn in
                if isOn {
                    selected.insert(root.id)
                } else {
                    selected.remove(root.id)
                }
            }
        )
    }

    private func statBlock(_ title: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headline.monospacedDigit())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func sizeString(for url: URL) -> String {
        let attributes = try? fm.attributesOfItem(atPath: url.path)
        let size = (attributes?[.size] as? NSNumber)?.int64Value ?? 0
        return ByteCountFormatter.string(fromByteCount: size, countStyle: .file)
    }
}
