//
//  ContainerInspectorView.swift
//  Digger
//
//  Human-readable container browser: bundle IDs, app names, versions and sizes
//  instead of bare UUID folders, with a direct jump into the file browser.
//

import SwiftUI

struct InspectedContainer: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let bundleID: String
    let kind: String
    var displayName: String = ""
    var version: String = ""
    var bundlePath: String?
    var size: Int64?

    var subtitle: String {
        var parts: [String] = []
        if !displayName.isEmpty { parts.append(displayName) }
        if !version.isEmpty { parts.append("v\(version)") }
        parts.append(bundleID.isEmpty ? URL(fileURLWithPath: path).lastPathComponent : bundleID)
        return parts.joined(separator: " · ")
    }
}

struct ContainerInspectorView: View {
    enum Scope: String, CaseIterable, Identifiable {
        case apps, groups, bundles
        var id: String { rawValue }
        var title: String {
            switch self {
            case .apps: return DGL("Data", "Данные")
            case .groups: return DGL("App Groups", "Группы")
            case .bundles: return DGL("Bundles", "Бандлы")
            }
        }
    }

    @State private var scope: Scope = .apps
    @State private var items: [InspectedContainer] = []
    @State private var bundleMap: [String: String] = [:]
    @State private var isLoading = true
    @State private var search = ""
    @State private var computing: Set<String> = []

    private var filtered: [InspectedContainer] {
        guard !search.isEmpty else { return items }
        return items.filter {
            $0.bundleID.localizedCaseInsensitiveContains(search)
            || $0.displayName.localizedCaseInsensitiveContains(search)
            || $0.path.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        Group {
            if isLoading {
                ProgressView(DGL("Scanning containers…", "Сканирую контейнеры…"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                List {
                    Section {
                        Picker(DGL("Scope", "Раздел"), selection: $scope) {
                            ForEach(Scope.allCases) { Text($0.title).tag($0) }
                        }
                        .pickerStyle(.segmented)
                    }

                    Section {
                        ForEach(filtered) { item in
                            NavigationLink {
                                ContainerDetailView(item: item)
                            } label: {
                                HStack(spacing: 10) {
                                    Image(systemName: symbol(for: item))
                                        .foregroundStyle(Color.accentColor)
                                        .frame(width: 22)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(item.displayName.isEmpty ? item.bundleID : item.displayName)
                                            .lineLimit(1)
                                        Text(item.bundleID.isEmpty ? item.path : item.bundleID)
                                            .font(.caption2.monospaced())
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                        HStack(spacing: 8) {
                                            if !item.version.isEmpty { Text("v\(item.version)") }
                                            if let size = item.size {
                                                Text(DiagnosticsReport.bytes(UInt64(max(0, size))))
                                            } else {
                                                Text(DGL("size —", "размер —"))
                                            }
                                        }
                                        .font(.caption2)
                                        .foregroundStyle(.tertiary)
                                    }
                                    Spacer()
                                }
                            }
                            .contextMenu {
                                Button {
                                    UIPasteboard.general.string = item.path
                                } label: {
                                    Label(DGL("Copy Path", "Скопировать путь"), systemImage: "doc.on.doc")
                                }
                                Button {
                                    UIPasteboard.general.string = item.bundleID
                                } label: {
                                    Label(DGL("Copy Bundle ID", "Скопировать Bundle ID"), systemImage: "number")
                                }
                            }
                        }
                    } footer: {
                        Text(summary)
                    }
                }
                .searchable(text: $search, prompt: DGL("Filter containers", "Фильтр контейнеров"))
            }
        }
        .navigationTitle(DGL("Containers", "Контейнеры"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .compatibleOnChange(of: scope) { _ in reload() }
    }

    private var summary: String {
        switch scope {
        case .apps:
            return DGL("\(filtered.count) app data containers. Tap one for metadata, size and a direct file-browser jump.",
                     "\(filtered.count) контейнеров данных. Откройте для метаданных, размера и перехода в файловый браузер.")
        case .groups:
            return DGL("\(filtered.count) shared app-group containers.", "\(filtered.count) общих контейнеров групп.")
        case .bundles:
            return DGL("\(filtered.count) installed app bundles with Info.plist metadata.", "\(filtered.count) установленных бандлов с данными Info.plist.")
        }
    }

    private func symbol(for item: InspectedContainer) -> String {
        switch item.kind {
        case "application": return "app.dashed"
        case "group": return "person.3"
        case "bundle": return "shippingbox"
        default: return "folder"
        }
    }

    private func reload() {
        isLoading = true
        let scope = scope
        DispatchQueue.global(qos: .userInitiated).async {
            var result: [InspectedContainer] = []

            switch scope {
            case .apps:
                result = containerRegistry.allRecords().map {
                    InspectedContainer(path: $0.path, bundleID: $0.bundleID, kind: $0.kind)
                }
            case .groups:
                let paths = access.listPaths(FSURL.appGroup.path, maxInode: nil)
                for path in paths {
                    let url = URL(fileURLWithPath: path)
                    var bundleID = containerRegistry.bundleID(forPath: path) ?? ""
                    if bundleID.isEmpty {
                        bundleID = readContainerIdentifier(url) ?? ""
                    }
                    result.append(InspectedContainer(path: path, bundleID: bundleID, kind: "group"))
                }
            case .bundles:
                let paths = access.listPaths(FSPaths.appBundles, maxInode: nil)
                for path in paths {
                    let url = URL(fileURLWithPath: path)
                    guard let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles),
                          let app = children.first(where: { $0.pathExtension == "app" }) else { continue }
                    let info = (getFileDict(app.appendingPathComponent("Info.plist"))) ?? [:]
                    let bid = info["CFBundleIdentifier"] as? String ?? getBIDFromXattr(url) ?? ""
                    let name = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? app.deletingPathExtension().lastPathComponent
                    let version = (info["CFBundleShortVersionString"] as? String) ?? ""
                    result.append(InspectedContainer(path: app.path, bundleID: bid, kind: "bundle",
                                                     displayName: name, version: version, bundlePath: app.path))
                }
            }

            result.sort { $0.bundleID.localizedStandardCompare($1.bundleID) == .orderedAscending }

            // Resolve bundle paths and display names for data containers.
            var map: [String: String] = [:]
            if scope == .apps || scope == .groups {
                let bundlePaths = access.listPaths(FSPaths.appBundles, maxInode: nil)
                map = buildBundleMap(bundlePaths)
                for index in result.indices {
                    if let bundle = map[result[index].bundleID] {
                        result[index].bundlePath = bundle
                        let info = getFileDict(URL(fileURLWithPath: bundle).appendingPathComponent("Info.plist")) ?? [:]
                        result[index].displayName = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? ""
                        result[index].version = (info["CFBundleShortVersionString"] as? String) ?? ""
                    } else {
                        result[index].displayName = friendlyName(for: result[index].bundleID)
                    }
                }
            } else {
                for index in result.indices {
                    result[index].size = directorySize(URL(fileURLWithPath: result[index].path))
                }
            }

            let final = result
            DispatchQueue.main.async {
                items = final
                bundleMap = map
                isLoading = false
            }
        }
    }
}

struct ContainerDetailView: View {
    let item: InspectedContainer
    @State private var size: String?
    @State private var metadata: [String: Any] = [:]
    @State private var isWorking = false
    @State private var confirmDelete = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                Text(item.path)
                    .font(.caption.monospaced())
                    .textSelection(.enabled)
                if !item.bundleID.isEmpty {
                    CompatLabeledContent("Bundle ID", value: item.bundleID)
                }
                if !item.displayName.isEmpty {
                    CompatLabeledContent(DGL("Name", "Название"), value: item.displayName)
                }
                if !item.version.isEmpty {
                    CompatLabeledContent(DGL("Version", "Версия"), value: item.version)
                }
                if let bundle = item.bundlePath {
                    Text(bundle).font(.caption2.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                }
                CompatLabeledContent(DGL("Size", "Размер"), value: size ?? DGL("tap to calculate", "нажмите для расчёта"))
                    .onTapGesture { computeSize() }
            } header: {
                HeaderLabel(DGL("Container", "Контейнер"), symbol: "shippingbox")
            }

            if !metadata.isEmpty {
                Section {
                    ForEach(metadata.keys.sorted(), id: \.self) { key in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(key).font(.caption.monospaced()).foregroundStyle(.secondary)
                            Text(String(describing: metadata[key]!)).font(.caption).textSelection(.enabled)
                        }
                    }
                } header: {
                    HeaderLabel(".com.apple.mobile_container_manager.metadata.plist", symbol: "list.bullet.rectangle")
                }
            }

            Section {
                NavigationLink {
                    FileBrowserView(path: URL(fileURLWithPath: item.path), isContainer: false, shouldGrant: true)
                } label: {
                    Label(DGL("Browse Files", "Открыть файлы"), systemImage: "folder")
                }
                if let bundle = item.bundlePath {
                    NavigationLink {
                        FileBrowserView(path: URL(fileURLWithPath: bundle), isContainer: false, shouldGrant: true)
                    } label: {
                        Label(DGL("Browse Bundle", "Открыть бандл"), systemImage: "shippingbox")
                    }
                }
                Button {
                    presentShareSheet(with: URL(fileURLWithPath: item.path))
                } label: {
                    Label(DGL("Share Container", "Поделиться контейнером"), systemImage: "square.and.arrow.up")
                }
            } header: {
                HeaderLabel(DGL("Actions", "Действия"), symbol: "bolt")
            }

            Section {
                Button(role: .destructive) {
                    confirmDelete = true
                } label: {
                    Label(DGL("Delete Container", "Удалить контейнер"), systemImage: "trash")
                }
            } footer: {
                Text(DGL("Deleting an app data container removes the app's data. The app must be reinstalled or relaunched to recreate it.",
                       "Удаление контейнера данных стирает данные приложения. Для восстановления приложение нужно переустановить или перезапустить."))
            }
        }
        .navigationTitle(item.displayName.isEmpty ? (item.bundleID.isEmpty ? "Container" : item.bundleID) : item.displayName)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            metadata = getFileDict(URL(fileURLWithPath: item.path).appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")) ?? [:]
        }
        .alert(DGL("Delete container?", "Удалить контейнер?"), isPresented: $confirmDelete) {
            Button(DGL("Cancel", "Отмена"), role: .cancel) {}
            Button(DGL("Delete", "Удалить"), role: .destructive) {
                do {
                    try fm.removeItem(atPath: item.path)
                    Haptic.shared.play(.heavy)
                    dismiss()
                } catch {
                    Alertinator.shared.alert(title: DGL("Delete failed", "Ошибка удаления"), body: error.localizedDescription)
                }
            }
        } message: {
            Text(item.path)
        }
    }

    private func computeSize() {
        guard size == nil, !isWorking else { return }
        isWorking = true
        let path = item.path
        DispatchQueue.global(qos: .utility).async {
            let bytes = directorySize(URL(fileURLWithPath: path))
            DispatchQueue.main.async {
                size = DiagnosticsReport.bytes(UInt64(max(0, bytes)))
                isWorking = false
            }
        }
    }
}

// MARK: - helpers

private func readContainerIdentifier(_ url: URL) -> String? {
    let meta = url.appendingPathComponent(".com.apple.mobile_container_manager.metadata.plist")
    guard let dict = getFileDict(meta) else { return nil }
    return (dict["MCMMetadataIdentifier"] as? String)
}

private func buildBundleMap(_ bundlePaths: [String]) -> [String: String] {
    var map: [String: String] = [:]
    for path in bundlePaths {
        let url = URL(fileURLWithPath: path)
        guard let children = try? fm.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { continue }
        for child in children where child.pathExtension == "app" || child.pathExtension == "appex" {
            if let info = getFileDict(child.appendingPathComponent("Info.plist")),
               let bid = info["CFBundleIdentifier"] as? String {
                map[bid] = child.path
            }
        }
    }
    return map
}

private func directorySize(_ url: URL) -> Int64 {
    let keys: Set<URLResourceKey> = [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .isRegularFileKey]
    guard let enumerator = fm.enumerator(at: url, includingPropertiesForKeys: Array(keys), options: [.skipsHiddenFiles]) else { return 0 }
    var total: Int64 = 0
    var count = 0
    for case let child as URL in enumerator {
        count += 1
        if count > 200_000 { break }
        if let values = try? child.resourceValues(forKeys: keys) {
            total += Int64(values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0)
        }
    }
    return total
}

private func friendlyName(for bundleID: String) -> String {
    let last = bundleID.split(separator: ".").last.map(String.init) ?? bundleID
    return last.replacingOccurrences(of: "-", with: " ").capitalized
}
