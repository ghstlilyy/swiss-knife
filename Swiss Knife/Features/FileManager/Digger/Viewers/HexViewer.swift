//
//  HexViewer.swift
//  Digger
//
//  Paginated hex viewer/editor used as the fallback editor for any file type
//  that is not text, plist or SQLite.
//

import SwiftUI

struct HexViewer: View {
    @Environment(\.dismiss) var dismiss

    let fileURL: URL

    @State private var pageOffset: UInt64 = 0
    @State private var fileSize: UInt64 = 0
    @State private var chunk = Data()
    @State private var rows: [HexRow] = []
    @State private var canEdit = false
    @State private var loadError: String?
    @State private var editTarget: HexByte?

    private let pageSize: UInt64 = 16 * 1024
    private let bytesPerRow = 16

    init(_ fileURL: URL) {
        self.fileURL = fileURL
    }

    var body: some View {
        CompatNavigationStack {
            Group {
                if let loadError {
                    CompatContentUnavailableView("Could Not Read File", systemImage: "doc.questionmark", description: Text(loadError))
                } else {
                    ScrollView([.horizontal, .vertical]) {
                        LazyVStack(alignment: .leading, spacing: 2) {
                            ForEach(rows) { row in
                                hexRow(row)
                            }
                        }
                        .padding(.vertical, 8)
                    }
                    .background(Color(.systemBackground))
                }
            }
            .navigationTitle(fileURL.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                HStack(spacing: 6) {
                    Button {
                        previousPage()
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .disabled(pageOffset == 0)

                    Text(offsetLabel)
                        .font(.system(size: 10, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity)

                    Button {
                        nextPage()
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .disabled(pageOffset + pageSize >= fileSize)

                    if !canEdit {
                        Image(systemName: "lock")
                            .foregroundStyle(.secondary)
                    }
                }
                .font(.caption)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(.bar)
            }
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        Button {
                            goToOffset()
                        } label: {
                            Label("Go to Offset...", systemImage: "arrow.right.arrow.left")
                        }
                        Button {
                            pageOffset = 0
                            load()
                        } label: {
                            Label("Beginning", systemImage: "backward.end")
                        }
                        Button {
                            load()
                        } label: {
                            Label("Reload", systemImage: "arrow.clockwise")
                        }
                    } label: {
                        Label("Menu", systemImage: "ellipsis")
                            .labelStyle(.iconOnly)
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        ToolbarLabel("Close", symbol: "xmark")
                    }
                }
            }
            .sheet(item: $editTarget) { target in
                HexByteEditor(fileURL: fileURL, offset: target.offset, original: target.value, canEdit: canEdit) {
                    load()
                }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear {
            load()
        }
    }

    private var offsetLabel: String {
        guard fileSize > 0 else { return "empty file" }
        let start = pageOffset
        let end = min(pageOffset + pageSize, fileSize)
        return String(format: "0x%llX – 0x%llX of 0x%llX", start, end, fileSize)
    }

    private func hexRow(_ row: HexRow) -> some View {
        HStack(spacing: 3) {
            Text(String(format: "%08llX", row.offset))
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 74, alignment: .leading)

            ForEach(0..<bytesPerRow, id: \.self) { index in
                if index < row.bytes.count {
                    let byte = row.bytes[index]
                    Button {
                        editTarget = HexByte(offset: row.offset + UInt64(index), value: byte)
                    } label: {
                        Text(String(format: "%02X", byte))
                            .font(.system(size: 11, design: .monospaced))
                            .foregroundStyle(byte == 0 ? Color.secondary : Color.primary)
                            .frame(width: 18)
                    }
                    .buttonStyle(.plain)
                    .disabled(!canEdit)
                } else {
                    Text("  ")
                        .font(.system(size: 11, design: .monospaced))
                        .frame(width: 18)
                }
            }

            Text(row.ascii)
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 145, alignment: .leading)
                .padding(.leading, 6)
        }
        .padding(.horizontal, 10)
        .frame(height: 18)
    }

    private func load() {
        loadError = nil
        canEdit = fm.isWritableFile(atPath: fileURL.path)

        if !fm.isReadableFile(atPath: fileURL.path) {
            _ = Hotd0g.shared.ensureAccess(to: fileURL.path)
            if !fm.isReadableFile(atPath: fileURL.path) {
                _ = wq.grantAccess(path: fileURL.path)
            }
            canEdit = fm.isWritableFile(atPath: fileURL.path)
        }

        do {
            let handle = try FileHandle(forReadingFrom: fileURL)
            defer { try? handle.close() }

            let end = try handle.seekToEnd()
            fileSize = end

            if end == 0 {
                pageOffset = 0
                chunk = Data()
                rows = []
                return
            }

            if pageOffset >= end {
                pageOffset = ((end - 1) / pageSize) * pageSize
            }

            try handle.seek(toOffset: pageOffset)
            chunk = try handle.read(upToCount: Int(pageSize)) ?? Data()

            var nextRows: [HexRow] = []
            var offset = 0
            while offset < chunk.count {
                let upper = min(offset + bytesPerRow, chunk.count)
                let bytes = Array(chunk[offset..<upper])
                nextRows.append(HexRow(offset: pageOffset + UInt64(offset), bytes: bytes))
                offset = upper
            }
            rows = nextRows
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func previousPage() {
        guard pageOffset >= pageSize else { return }
        pageOffset -= pageSize
        load()
    }

    private func nextPage() {
        guard pageOffset + pageSize < fileSize else { return }
        pageOffset += pageSize
        load()
    }

    private func goToOffset() {
        Alertinator.shared.prompt(
            title: "Go to Offset",
            placeholder: "0x1000 or 4096",
            text: String(format: "%llX", pageOffset)
        ) { input in
            guard var value = input?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else {
                return
            }

            var parsed: UInt64?
            if value.lowercased().hasPrefix("0x") {
                value.removeFirst(2)
                parsed = UInt64(value, radix: 16)
            } else {
                parsed = UInt64(value, radix: 10) ?? UInt64(value, radix: 16)
            }

            guard let parsed else { return }
            DispatchQueue.main.async {
                pageOffset = (parsed / pageSize) * pageSize
                load()
            }
        }
    }
}

private struct HexRow: Identifiable {
    let id = UUID()
    let offset: UInt64
    let bytes: [UInt8]

    var ascii: String {
        bytes.map { byte in
            (byte >= 0x20 && byte < 0x7F) ? String(UnicodeScalar(byte)) : "."
        }.joined()
    }
}

private struct HexByte: Identifiable {
    let id = UUID()
    let offset: UInt64
    let value: UInt8
}

private struct HexByteEditor: View {
    @Environment(\.dismiss) var dismiss

    let fileURL: URL
    let offset: UInt64
    let original: UInt8
    let canEdit: Bool
    var onSaved: () -> Void

    @State private var text: String
    @State private var error: String?

    init(fileURL: URL, offset: UInt64, original: UInt8, canEdit: Bool, onSaved: @escaping () -> Void) {
        self.fileURL = fileURL
        self.offset = offset
        self.original = original
        self.canEdit = canEdit
        self.onSaved = onSaved
        _text = State(initialValue: String(format: "%02X", original))
    }

    var body: some View {
        CompatNavigationStack {
            Form {
                Section {
                    Text(String(format: "Offset 0x%llX", offset))
                        .font(.system(.body, design: .monospaced))
                    Text("Current byte: \(original) (0x\(String(format: "%02X", original)))")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    HeaderLabel("Location", symbol: "number")
                }

                Section {
                    TextField("Hex byte", text: $text)
                        .font(.system(.body, design: .monospaced))
                        .textInputAutocapitalization(.characters)
                        .autocorrectionDisabled()
                } header: {
                    HeaderLabel("New Value", symbol: "pencil")
                } footer: {
                    Text("Enter one byte in hexadecimal, for example FF or 0A.")
                }

                if let error {
                    Section {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Edit Byte")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        ToolbarLabel("Cancel", symbol: "xmark")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(role: .adaptiveConfirm) {
                        save()
                    } label: {
                        ToolbarLabel("Save", symbol: "checkmark")
                    }
                    .disabled(!canEdit)
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func save() {
        guard canEdit else {
            error = "This file is read-only."
            return
        }

        var cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.lowercased().hasPrefix("0x") {
            cleaned.removeFirst(2)
        }

        guard let byte = UInt8(cleaned, radix: 16) else {
            error = "Enter a value between 00 and FF."
            return
        }

        do {
            let handle = try FileHandle(forWritingTo: fileURL)
            defer { try? handle.close() }
            try handle.seek(toOffset: offset)
            try handle.write(contentsOf: Data([byte]))
            Haptic.shared.play(.soft)
            onSaved()
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
