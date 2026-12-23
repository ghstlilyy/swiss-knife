//
//  CrashLogsView.swift
//  Digger
//
//  On-device crash, panic and jetsam log browser.
//

import SwiftUI

struct CrashLogFile: Identifiable, Hashable {
    var id: String { url.path }
    let url: URL
    let date: Date
    let size: Int

    var name: String { url.lastPathComponent }

    var kind: String {
        let lower = name.lowercased()
        if lower.contains("panic") { return "Panic" }
        if lower.contains("jetsam") { return "Jetsam" }
        if lower.hasSuffix(".ips") { return "Crash" }
        if lower.hasSuffix(".synced") { return "Synced" }
        return "Log"
    }
}

struct CrashLogsView: View {
    @State private var logs: [CrashLogFile] = []
    @State private var isLoading = true
    @State private var filter = "All"
    @State private var search = ""
    @State private var selected: CrashLogFile?

    private let roots = [
        "/var/mobile/Library/Logs/CrashReporter",
        "/var/mobile/Library/Logs/CrashReporter/DiagnosticLogs",
        "/var/mobile/Library/Logs/CrashReporter/DiagnosticLogs/sysdiagnose",
        "/var/mobile/Library/Logs/CrashReporter/Retired",
        "/var/mobile/Library/Logs/CrashReporter/DiagnosticLogs/Retired"
    ]

    private var kinds: [String] { ["All", "Crash", "Panic", "Jetsam", "Log"] }

    private var filtered: [CrashLogFile] {
        logs.filter { log in
            (filter == "All" || log.kind == filter)
            && (search.isEmpty || log.name.localizedCaseInsensitiveContains(search))
        }
    }

    var body: some View {
        Group {
            if isLoading {
                ProgressView(DGL("Reading logs…", "Читаю логи…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if filtered.isEmpty {
                CompatContentUnavailableView(DGL("No crash logs", "Логов падений нет"),
                                       systemImage: "checkmark.seal",
                                       description: Text(DGL("Nothing matches this filter.", "По этому фильтру ничего нет.")))
            } else {
                List {
                    ForEach(filtered) { log in
                        Button {
                            selected = log
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: symbol(log.kind))
                                    .foregroundStyle(color(log.kind))
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(log.name).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                                    HStack(spacing: 8) {
                                        Text(log.date.formatted(date: .abbreviated, time: .shortened))
                                        Text(DiagnosticsReport.bytes(UInt64(max(0, log.size))))
                                        Text(log.kind)
                                    }
                                    .font(.caption2).foregroundStyle(.secondary)
                                }
                                Spacer()
                            }
                        }
                        .contextMenu {
                            Button { presentShareSheet(with: log.url) } label: {
                                Label(DGL("Share", "Поделиться"), systemImage: "square.and.arrow.up")
                            }
                            Button(role: .destructive) {
                                try? fm.removeItem(at: log.url)
                                reload()
                            } label: { Label(DGL("Delete", "Удалить"), systemImage: "trash") }
                        }
                    }
                }
                .searchable(text: $search, prompt: DGL("Search logs", "Поиск логов"))
            }
        }
        .navigationTitle(DGL("Crash Logs", "Логи падений"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Picker(DGL("Filter", "Фильтр"), selection: $filter) {
                        ForEach(kinds, id: \.self) { Text($0).tag($0) }
                    }
                    Button { reload() } label: { Label(DGL("Refresh", "Обновить"), systemImage: "arrow.clockwise") }
                } label: {
                    Image(systemName: "line.3.horizontal.decrease")
                }
            }
        }
        .onAppear(perform: reload)
        .sheet(item: $selected) { log in
            CompatNavigationStack {
                CrashLogDetail(log: log)
            }
        }
    }

    private func symbol(_ kind: String) -> String {
        switch kind {
        case "Panic": return "exclamationmark.octagon.fill"
        case "Jetsam": return "memorychip.fill"
        case "Crash": return "xmark.octagon.fill"
        default: return "doc.text"
        }
    }

    private func color(_ kind: String) -> Color {
        switch kind {
        case "Panic": return .red
        case "Jetsam": return .orange
        case "Crash": return .pink
        default: return .secondary
        }
    }

    private func reload() {
        isLoading = true
        DispatchQueue.global(qos: .userInitiated).async {
            var found: [CrashLogFile] = []
            var seen = Set<String>()
            for root in roots {
                for path in access.listPaths(root, maxInode: nil) {
                    guard !seen.contains(path) else { continue }
                    let url = URL(fileURLWithPath: path)
                    let ext = url.pathExtension.lowercased()
                    guard ["ips", "crash", "synced", "panic", "diag"].contains(ext) || url.lastPathComponent.lowercased().contains("panic") else { continue }
                    guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile ?? false else { continue }
                    seen.insert(path)
                    let attrs = try? fm.attributesOfItem(atPath: path)
                    let date = (attrs?[.modificationDate] as? Date) ?? Date.distantPast
                    let size = (attrs?[.size] as? NSNumber)?.intValue ?? 0
                    found.append(CrashLogFile(url: url, date: date, size: size))
                }
            }
            found.sort { $0.date > $1.date }
            DispatchQueue.main.async {
                logs = found
                isLoading = false
            }
        }
    }
}

struct CrashLogDetail: View {
    let log: CrashLogFile
    @State private var text = ""
    @State private var isLoading = true
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            if isLoading {
                ProgressView()
            } else {
                ScrollView {
                    Text(text)
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            }
        }
        .navigationTitle(log.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    presentShareSheet(with: log.url)
                } label: { Image(systemName: "square.and.arrow.up") }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { dismiss() } label: { Image(systemName: "xmark") }
            }
        }
        .onAppear {
            DispatchQueue.global(qos: .userInitiated).async {
                let data = access.read(log.url.path) ?? Data()
                let prefix = data.prefix(3 * 1024 * 1024)
                let decoded = String(data: prefix, encoding: .utf8) ?? String(decoding: prefix, as: UTF8.self)
                DispatchQueue.main.async {
                    text = decoded.isEmpty ? DGL("Could not read this log.", "Не удалось прочитать лог.") : decoded
                    isLoading = false
                }
            }
        }
    }
}
