//
//  CarrierBundleView.swift
//  Digger
//
//  EXPERIMENTAL. Read, export and (with explicit confirmation) overwrite carrier
//  bundle overlays. Wrong values can break cellular data, VoLTE, Wi-Fi calling
//  and emergency calling. A backup is written before every overwrite.
//

import SwiftUI
import UniformTypeIdentifiers

struct CarrierFile: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let size: Int
    let modified: Date?
}

struct CarrierBundleView: View {
    @State private var files: [CarrierFile] = []
    @State private var search = ""
    @State private var selected: CarrierFile?
    @State private var importTarget: CarrierFile?
    @State private var showImporter = false
    @State private var isWorking = false

    private let roots = [
        "/var/mobile/Library/Carrier Bundles/Overlay",
        "/var/mobile/Library/Carrier Bundles/iPhone",
        "/var/mobile/Library/Preferences"
    ]

    private var filtered: [CarrierFile] {
        guard !search.isEmpty else { return files }
        return files.filter { $0.path.localizedCaseInsensitiveContains(search) }
    }

    private var backupRoot: URL {
        swissDocumentsDirectory.appendingPathComponent("Carrier Backups", isDirectory: true)
    }

    var body: some View {
        List {
            Section {
                Label {
                    Text(DGL("Read-only by default. Overwriting a carrier plist can break cellular service. Swiss Knife backs up the original first and never edits it silently.",
                           "По умолчанию только чтение. Перезапись plist оператора может сломать сотовую связь. Swiss Knife сначала делает бэкап и никогда не меняет файл молча."))
                        .font(.caption)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                }
            }

            if isWorking {
                Section { HStack { ProgressView(); Text(DGL("Working…", "Работаю…")) } }
            }

            Section {
                if filtered.isEmpty {
                    Text(DGL("No carrier overlays found.", "Оверлеи оператора не найдены.")).foregroundStyle(.secondary)
                }
                ForEach(filtered) { file in
                    Button {
                        selected = file
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "antenna.radiowaves.left.and.right")
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(URL(fileURLWithPath: file.path).lastPathComponent).foregroundStyle(.primary).lineLimit(1)
                                Text(file.path).font(.caption2.monospaced()).foregroundStyle(.secondary).lineLimit(1).truncationMode(.middle)
                                Text("\(DiagnosticsReport.bytes(UInt64(max(0, file.size)))) · \(file.modified?.formatted(date: .abbreviated, time: .shortened) ?? "")")
                                    .font(.caption2).foregroundStyle(.tertiary)
                            }
                            Spacer()
                        }
                    }
                    .contextMenu {
                        Button {
                            if let temp = makeTemp(URL(fileURLWithPath: file.path)) { presentShareSheet(with: temp) }
                        } label: { Label(DGL("Export", "Экспорт"), systemImage: "square.and.arrow.up") }
                        Button {
                            importTarget = file
                            showImporter = true
                        } label: { Label(DGL("Overwrite…", "Перезаписать…"), systemImage: "arrow.down.doc") }
                    }
                }
            } header: {
                HeaderLabel(DGL("Overlays", "Оверлеи"), symbol: "simcard")
            } footer: {
                Text(DGL("\(filtered.count) carrier plists. Tap to inspect keys and values.", "Plists оператора: \(filtered.count). Откройте для просмотра ключей."))
            }

            Section {
                Button {
                    backupAll()
                } label: {
                    Label(DGL("Back Up All Overlays", "Бэкап всех оверлеев"), systemImage: "externaldrive.badge.plus")
                }
            } header: {
                HeaderLabel(DGL("Safety", "Безопасность"), symbol: "shield.lefthalf.filled")
            } footer: {
                Text(DGL("Backups are stored in Documents/Carrier Backups and can be shared from Files.", "Бэкапы лежат в Documents/Carrier Backups и доступны через Файлы."))
            }
        }
        .searchable(text: $search, prompt: DGL("Filter carrier files", "Фильтр файлов оператора"))
        .navigationTitle(DGL("Carrier Bundles", "Операторские бандлы"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .sheet(item: $selected) { file in
            CompatNavigationStack { CarrierFileDetail(file: file) }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.propertyList, .data]) { result in
            guard case .success(let url) = result, let target = importTarget else { return }
            overwrite(target, with: url)
            importTarget = nil
        }
    }

    private func reload() {
        isWorking = true
        DispatchQueue.global(qos: .userInitiated).async {
            var result: [CarrierFile] = []
            for root in roots {
                for path in access.listPaths(root, maxInode: nil) {
                    guard path.hasSuffix(".plist") else { continue }
                    let url = URL(fileURLWithPath: path)
                    if root.hasSuffix("Preferences") && !url.lastPathComponent.lowercased().contains("carrier") { continue }
                    let attrs = try? fm.attributesOfItem(atPath: path)
                    result.append(CarrierFile(path: path,
                                              size: (attrs?[.size] as? NSNumber)?.intValue ?? 0,
                                              modified: attrs?[.modificationDate] as? Date))
                }
            }
            let unique = Dictionary(grouping: result, by: \.path).compactMap { $0.value.first }
            DispatchQueue.main.async {
                files = unique.sorted { $0.path < $1.path }
                isWorking = false
            }
        }
    }

    private func backupAll() {
        try? fm.createDirectoryIfNeeded(at: backupRoot)
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let folder = backupRoot.appendingPathComponent(stamp, isDirectory: true)
        try? fm.createDirectoryIfNeeded(at: folder)
        var count = 0
        for file in files {
            if let data = access.read(file.path) {
                let dest = folder.appendingPathComponent("\(count)-\(URL(fileURLWithPath: file.path).lastPathComponent)")
                if (try? data.write(to: dest)) != nil { count += 1 }
            }
        }
        Alertinator.shared.alert(title: DGL("Backup complete", "Бэкап готов"),
                                 body: DGL("\(count) files saved to Documents/Carrier Backups.", "Сохранено файлов: \(count) в Documents/Carrier Backups."))
    }

    private func overwrite(_ target: CarrierFile, with url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else {
            Alertinator.shared.alert(title: DGL("Import failed", "Ошибка импорта"), body: DGL("Could not read the selected file.", "Не удалось прочитать файл."))
            return
        }
        guard (try? PropertyListSerialization.propertyList(from: data, options: [], format: nil)) != nil else {
            Alertinator.shared.alert(title: DGL("Not a plist", "Это не plist"), body: DGL("The selected file is not a property list.", "Выбранный файл не является plist."))
            return
        }
        // Safety backup next to the app's documents.
        try? fm.createDirectoryIfNeeded(at: backupRoot)
        if let original = access.read(target.path) {
            let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
            try? original.write(to: backupRoot.appendingPathComponent("\(stamp)-\(URL(fileURLWithPath: target.path).lastPathComponent)"))
        }
        let res = access.write(data, to: target.path)
        Alertinator.shared.alert(
            title: res.0 ? DGL("Overwritten", "Перезаписано") : DGL("Write failed", "Ошибка записи"),
            body: res.0 ? DGL("Reboot for carrier changes to take effect. If cellular breaks, restore the backup from Documents/Carrier Backups.",
                            "Перезагрузите устройство. Если связь пропала, восстановите бэкап из Documents/Carrier Backups.")
                         : res.1
        )
    }
}

struct CarrierFileDetail: View {
    let file: CarrierFile
    @State private var text = ""
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            Text(text)
                .font(.system(size: 10, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle(URL(fileURLWithPath: file.path).lastPathComponent)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarLeading) {
                Button {
                    if let temp = makeTemp(URL(fileURLWithPath: file.path)) { presentShareSheet(with: temp) }
                } label: { Image(systemName: "square.and.arrow.up") }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { dismiss() } label: { Image(systemName: "xmark") }
            }
        }
        .onAppear {
            DispatchQueue.global(qos: .userInitiated).async {
                var output = ""
                if let dict = getFileDict(URL(fileURLWithPath: file.path)),
                   let data = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) {
                    output = String(data: data, encoding: .utf8) ?? ""
                } else if let raw = access.read(file.path) {
                    output = String(data: raw.prefix(1_000_000), encoding: .utf8) ?? "<binary plist>"
                }
                DispatchQueue.main.async { text = output }
            }
        }
    }
}
