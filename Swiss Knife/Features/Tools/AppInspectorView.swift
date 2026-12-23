//
//  AppInspectorView.swift
//  Digger
//
//  Inspect installed .app bundles and imported .ipa files: Info.plist, URL
//  schemes, embedded provisioning profile and entitlements. Useful when a
//  sideloaded build behaves differently from what its signature claims.
//

import SwiftUI
import UniformTypeIdentifiers

struct BundleInfo: Identifiable, Hashable {
    var id: String { path }
    let path: String
    let bundleID: String
    let name: String
    let version: String
    let build: String
    let minimumOS: String
    let schemes: [String]
}

enum BundleInspector {
    static func installedBundles() -> [BundleInfo] {
        var result: [BundleInfo] = []
        for path in access.listPaths(FSPaths.appBundles, maxInode: nil) {
            let dir = URL(fileURLWithPath: path)
            guard let children = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil, options: .skipsHiddenFiles) else { continue }
            for child in children where child.pathExtension == "app" || child.pathExtension == "appex" {
                if let info = bundleInfo(at: child) { result.append(info) }
            }
        }
        return result.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func bundleInfo(at url: URL) -> BundleInfo? {
        guard let info = getFileDict(url.appendingPathComponent("Info.plist")) else { return nil }
        let bid = info["CFBundleIdentifier"] as? String ?? ""
        let name = (info["CFBundleDisplayName"] as? String) ?? (info["CFBundleName"] as? String) ?? url.deletingPathExtension().lastPathComponent
        var schemes: [String] = []
        if let types = info["CFBundleURLTypes"] as? [[String: Any]] {
            for type in types {
                if let list = type["CFBundleURLSchemes"] as? [String] { schemes.append(contentsOf: list) }
            }
        }
        return BundleInfo(
            path: url.path,
            bundleID: bid,
            name: name,
            version: info["CFBundleShortVersionString"] as? String ?? "",
            build: info["CFBundleVersion"] as? String ?? "",
            minimumOS: info["MinimumOSVersion"] as? String ?? "",
            schemes: schemes
        )
    }

    static func provisioning(at bundle: URL) -> [String: Any]? {
        let url = bundle.appendingPathComponent("embedded.mobileprovision")
        guard let data = fm.contents(atPath: url.path) else { return nil }
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), options: [], in: start.lowerBound..<data.endIndex) else {
            return nil
        }
        let plistData = data.subdata(in: start.lowerBound..<end.upperBound)
        return try? PropertyListSerialization.propertyList(from: plistData, options: [], format: nil) as? [String: Any]
    }

    static func profileSummary(_ plist: [String: Any]?) -> [(String, String)] {
        guard let plist else { return [] }
        var rows: [(String, String)] = []
        if let name = plist["Name"] as? String { rows.append(("Profile", name)) }
        if let appID = plist["AppIDName"] as? String { rows.append(("App ID name", appID)) }
        if let team = plist["TeamName"] as? String { rows.append(("Team", team)) }
        if let teamID = plist["TeamIdentifier"] as? [String] { rows.append(("Team ID", teamID.joined(separator: ", "))) }
        let entitlements = plist["Entitlements"] as? [String: Any] ?? [:]
        if let appID = entitlements["application-identifier"] as? String { rows.append(("application-identifier", appID)) }
        if let groups = entitlements["com.apple.security.application-groups"] as? [String] {
            rows.append(("App groups", groups.joined(separator: "\n")))
        }
        rows.append(("Siri entitlement", entitlements["com.apple.developer.siri"] != nil ? "present" : "absent"))
        rows.append(("get-task-allow", "\(entitlements["get-task-allow"] as? Bool ?? false)"))
        if let devices = plist["ProvisionedDevices"] as? [String] {
            rows.append(("Provisioned devices", "\(devices.count)"))
        }
        if let exp = plist["ExpirationDate"] as? Date {
            rows.append(("Expires", exp.formatted(date: .abbreviated, time: .shortened)))
        }
        rows.append(("Allows debug", "\(plist["ProvisionsAllDevices"] as? Bool ?? false)"))
        return rows
    }
}

struct AppInspectorView: View {
    @State private var bundles: [BundleInfo] = []
    @State private var isLoading = true
    @State private var search = ""
    @State private var imported: BundleInfo?
    @State private var importedURL: URL?
    @State private var showImporter = false

    private var filtered: [BundleInfo] {
        guard !search.isEmpty else { return bundles }
        return bundles.filter {
            $0.bundleID.localizedCaseInsensitiveContains(search)
            || $0.name.localizedCaseInsensitiveContains(search)
            || $0.schemes.contains { $0.localizedCaseInsensitiveContains(search) }
        }
    }

    var body: some View {
        List {
            if isLoading {
                Section { HStack { ProgressView(); Text(DGL("Scanning bundles…", "Сканирую бандлы…")) } }
            } else {
                Section {
                    ForEach(filtered) { bundle in
                        NavigationLink {
                            BundleDetailView(info: bundle)
                        } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(bundle.name).lineLimit(1)
                                Text(bundle.bundleID)
                                    .font(.caption2.monospaced()).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                                HStack(spacing: 8) {
                                    if !bundle.version.isEmpty { Text("v\(bundle.version)") }
                                    if !bundle.schemes.isEmpty { Text("\(bundle.schemes.count) schemes") }
                                }
                                .font(.caption2).foregroundStyle(.tertiary)
                            }
                        }
                    }
                } header: {
                    HeaderLabel(DGL("Installed Bundles", "Установленные бандлы"), symbol: "shippingbox")
                } footer: {
                    Text(DGL("\(filtered.count) bundles. Tap one for Info.plist, URL schemes and the embedded provisioning profile.",
                           "Бандлов: \(filtered.count). Откройте для Info.plist, URL-схем и встроенного профиля."))
                }
            }

            Section {
                Button {
                    showImporter = true
                } label: {
                    Label(DGL("Inspect .ipa File", "Проверить .ipa"), systemImage: "doc.badge.gearshape")
                }
                if let imported {
                    NavigationLink {
                        BundleDetailView(info: imported, temporary: true)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Label(imported.name, systemImage: "doc.zipper")
                            Text(imported.bundleID).font(.caption2.monospaced()).foregroundStyle(.secondary)
                        }
                    }
                }
            } header: {
                HeaderLabel(DGL("IPA", "IPA"), symbol: "archivebox")
            } footer: {
                Text(DGL("The IPA is extracted to a temporary folder and never installed.", "IPA распаковывается во временную папку и не устанавливается."))
            }
        }
        .searchable(text: $search, prompt: DGL("Filter bundles", "Фильтр бандлов"))
        .navigationTitle(DGL("App Inspector", "Инспектор приложений"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: reload)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.data, .archive, .zip]) { result in
            handleIPA(result)
        }
    }

    private func reload() {
        isLoading = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = BundleInspector.installedBundles()
            DispatchQueue.main.async {
                bundles = result
                isLoading = false
            }
        }
    }

    private func handleIPA(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let scoped = url.startAccessingSecurityScopedResource()
        let tmp = swissTemporaryDirectory.appendingPathComponent("IPA-\(UUID().uuidString)")
        do {
            try fm.createDirectoryIfNeeded(at: tmp)
            let copy = tmp.appendingPathComponent(url.lastPathComponent)
            try fm.copyItem(at: url, to: copy)
            if scoped { url.stopAccessingSecurityScopedResource() }

            try Compression.shared.extract(path: copy, to: tmp)
            let payload = tmp.appendingPathComponent("Payload")
            let apps = (try? fm.contentsOfDirectory(at: payload, includingPropertiesForKeys: nil, options: .skipsHiddenFiles))?
                .filter { $0.pathExtension == "app" } ?? []
            guard let app = apps.first, let info = BundleInspector.bundleInfo(at: app) else {
                Alertinator.shared.alert(title: DGL("Invalid IPA", "Некорректный IPA"), body: DGL("No Payload/*.app with an Info.plist was found.", "В Payload нет *.app с Info.plist."))
                return
            }
            imported = info
            importedURL = url
        } catch {
            Alertinator.shared.alert(title: DGL("Could not read IPA", "Не удалось прочитать IPA"), body: error.localizedDescription)
        }
    }
}

struct BundleDetailView: View {
    let info: BundleInfo
    var temporary = false

    @State private var rawInfo = ""
    @State private var profileRows: [(String, String)] = []
    @State private var entitlementsText = ""
    @State private var expanded = false

    private var url: URL { URL(fileURLWithPath: info.path) }

    var body: some View {
        List {
            Section {
                CompatLabeledContent("Bundle ID", value: info.bundleID.isEmpty ? "—" : info.bundleID)
                CompatLabeledContent(DGL("Version", "Версия"), value: "\(info.version) (\(info.build))")
                CompatLabeledContent(DGL("Minimum iOS", "Минимальная iOS"), value: info.minimumOS.isEmpty ? "—" : info.minimumOS)
                Text(info.path).font(.caption2.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
            } header: {
                HeaderLabel(info.name, symbol: "app.dashed")
            }

            if !info.schemes.isEmpty {
                Section {
                    ForEach(info.schemes, id: \.self) { scheme in
                        Text(scheme).font(.caption.monospaced())
                    }
                } header: {
                    HeaderLabel(DGL("URL Schemes", "URL-схемы"), symbol: "link")
                }
            }

            Section {
                if profileRows.isEmpty {
                    Text(DGL("No embedded.mobileprovision (re-signed or TrollStore build).", "Нет embedded.mobileprovision (переподписано или TrollStore)."))
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(profileRows.indices, id: \.self) { index in
                        CompatLabeledContent(profileRows[index].0, value: profileRows[index].1)
                    }
                }
            } header: {
                HeaderLabel(DGL("Provisioning", "Профиль"), symbol: "signature")
            }

            if !entitlementsText.isEmpty {
                Section {
                    Text(entitlementsText)
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                } header: {
                    HeaderLabel(DGL("Entitlements", "Entitlements"), symbol: "key.horizontal")
                }
            }

            Section {
                DisclosureGroup(DGL("Raw Info.plist", "Сырой Info.plist"), isExpanded: $expanded) {
                    Text(rawInfo)
                        .font(.system(size: 9, design: .monospaced))
                        .textSelection(.enabled)
                }
                Button {
                    let plist = url.appendingPathComponent("Info.plist")
                    if let temp = makeTemp(plist) { presentShareSheet(with: temp) }
                } label: {
                    Label(DGL("Share Info.plist", "Поделиться Info.plist"), systemImage: "square.and.arrow.up")
                }
                if !profileRows.isEmpty {
                    Button {
                        let prov = url.appendingPathComponent("embedded.mobileprovision")
                        if let temp = makeTemp(prov) { presentShareSheet(with: temp) }
                    } label: {
                        Label(DGL("Share Provisioning Profile", "Поделиться профилем"), systemImage: "doc.badge.arrow.up")
                    }
                }
            } header: {
                HeaderLabel(DGL("Raw", "Данные"), symbol: "doc.text.magnifyingglass")
            }
        }
        .navigationTitle(info.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: load)
    }

    private func load() {
        if let dict = getFileDict(url.appendingPathComponent("Info.plist")),
           let data = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0) {
            rawInfo = String(data: data, encoding: .utf8) ?? ""
        }

        let profile = BundleInspector.provisioning(at: url)
        profileRows = BundleInspector.profileSummary(profile)
        if let entitlements = profile?["Entitlements"] as? [String: Any],
           let data = try? PropertyListSerialization.data(fromPropertyList: entitlements, format: .xml, options: 0) {
            entitlementsText = String(data: data, encoding: .utf8) ?? ""
        }
    }
}
