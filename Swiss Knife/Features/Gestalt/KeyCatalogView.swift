//
//  KeyCatalogView.swift
//  Digger
//
//  Searchable catalogue of every MobileGestalt key Digger knows about, plus the
//  feature flags that were previously only reachable through the custom-key
//  editor. It is a safer front-end for the same CacheExtra writes: nothing here
//  invents a hash, every entry maps to a key the app already uses.
//

import SwiftUI

struct MGKeyEntry: Identifiable, Hashable {
    var id: String { hash + name }
    let hash: String
    let name: String
    let group: String
    let note: String
    var isFlag: Bool = true
}

let mgKeyCatalog: [MGKeyEntry] = [
    MGKeyEntry(hash: MGKey.island, name: "Dynamic Island", group: "Display", note: "DeviceSupportsDynamicIsland"),
    MGKeyEntry(hash: MGKey.AOD, name: "Always-On Display", group: "Display", note: "DeviceSupportsAlwaysOnDisplay"),
    MGKeyEntry(hash: MGKey.AOTime, name: "Always-On Time", group: "Display", note: "DeviceSupportsAlwaysOnTime"),
    MGKeyEntry(hash: MGKey.AODVibrancy, name: "AOD Vibrancy", group: "Display", note: "DeviceSupportsAODVibrancy"),
    MGKeyEntry(hash: MGKey.parallax, name: "Parallax", group: "Display", note: "Literal key; true = system default. Disable with the toggle."),
    MGKeyEntry(hash: MGKey.chargeLim, name: "80% Charge Limit", group: "Hardware", note: "DeviceSupports80ChargeLimit"),
    MGKeyEntry(hash: MGKey.bootChime, name: "Boot Chime", group: "Hardware", note: "DeviceSupportsBootChime"),
    MGKeyEntry(hash: MGKey.crashDet, name: "Crash Detection", group: "Hardware", note: "DeviceSupportsCollisionSOS"),
    MGKeyEntry(hash: MGKey.pwm, name: "Pulse Width Maximization", group: "Hardware", note: "DeviceSupportsPulseWidthMaximization"),
    MGKeyEntry(hash: MGKey.tapToWake, name: "Tap to Wake", group: "Hardware", note: "DeviceSupportsTapToWake"),
    MGKeyEntry(hash: MGKey.camButton, name: "Camera Control", group: "Hardware", note: "CameraButtonCapability"),
    MGKeyEntry(hash: MGKey.actButton, name: "Action Button", group: "Hardware", note: "RingerButtonCapability"),
    MGKeyEntry(hash: MGKey.appPencil, name: "Apple Pencil", group: "Hardware", note: "DeviceSupportsApplePencil"),
    MGKeyEntry(hash: MGKey.intInstall, name: "Internal Install", group: "Internal", note: "apple-internal-install"),
    MGKeyEntry(hash: MGKey.intStorage, name: "Internal Storage", group: "Internal", note: "InternalBuild"),
    MGKeyEntry(hash: MGKey.srd, name: "SRD UI", group: "Internal", note: "ResearchFuse"),
    MGKeyEntry(hash: MGKey.appIntell, name: "Apple Intelligence", group: "Eligibility", note: "DeviceSupportsGenerativeModelSystems"),
    MGKeyEntry(hash: MGKey.stageMgr, name: "Stage Manager", group: "iPadOS", note: "DeviceSupportsEnhancedMultitasking"),
    MGKeyEntry(hash: MGKey.ipadosCacheEx[1], name: "Floating Live App", group: "iPadOS", note: "MedusaFloatingLiveAppCapability"),
    MGKeyEntry(hash: MGKey.ipadosCacheEx[2], name: "Overlay Apps", group: "iPadOS", note: "MedusaOverlayAppCapability"),
    MGKeyEntry(hash: MGKey.ipadosCacheEx[3], name: "Pinned Apps", group: "iPadOS", note: "MedusaPinnedAppCapability"),
    MGKeyEntry(hash: MGKey.ipadosCacheEx[4], name: "Picture in Picture", group: "iPadOS", note: "MedusaPIPCapability"),
]

struct KeyCatalogView: View {
    @ObservedObject private var store = GestaltStore.shared
    @AppStorage("mgCustKeyArray") private var customKeys: [MGCustomKey] = []
    @State private var search = ""
    @State private var showAdd = false
    @State private var addHash = ""
    @State private var addName = ""
    @AppStorage("autoRespring") private var autoRespring = false

    private var groups: [String] {
        let filtered = filteredEntries
        var seen: [String] = []
        for entry in filtered where !seen.contains(entry.group) { seen.append(entry.group) }
        return seen
    }

    private var filteredEntries: [MGKeyEntry] {
        guard !search.isEmpty else { return mgKeyCatalog }
        return mgKeyCatalog.filter {
            $0.name.localizedCaseInsensitiveContains(search)
            || $0.hash.localizedCaseInsensitiveContains(search)
            || $0.note.localizedCaseInsensitiveContains(search)
            || $0.group.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        List {
            Section {
                ForEach(groups, id: \.self) { group in
                    Section {
                        ForEach(filteredEntries.filter { $0.group == group }) { entry in
                            entryRow(entry)
                        }
                    } header: {
                        HeaderLabel(group, symbol: groupSymbol(group))
                    }
                }
            } footer: {
                Text(DGL("Toggles write CacheExtra in memory. Tap Apply on the MobileGestalt screen to write the file. High-risk keys are marked with a warning.",
                       "Переключатели меняют CacheExtra в памяти. Нажмите Apply на экране MobileGestalt, чтобы записать файл. Опасные ключи помечены предупреждением."))
            }

            Section {
                Button {
                    addHash = ""
                    addName = ""
                    showAdd = true
                } label: {
                    Label(DGL("Add Custom Key", "Добавить свой ключ"), systemImage: "plus")
                }
                NavigationLink {
                    CustomKeyView()
                } label: {
                    Label(DGL("Manage Custom Keys", "Управление своими ключами"), systemImage: "list.bullet")
                }
            } header: {
                HeaderLabel(DGL("Custom", "Свои"), symbol: "wrench.adjustable")
            }

            Section {
                Button {
                    applyChanges()
                } label: {
                    Label(DGL("Apply Now", "Применить сейчас"), systemImage: "checkmark.circle")
                }
                .disabled(fm.isWritableFile(atPath: MGURL.fsGestaltURL.path) == false && !fm.isReadableFile(atPath: MGURL.fsGestaltURL.path))
            } footer: {
                Text(DGL("Creates a snapshot, writes MobileGestalt and offers a respring.", "Создаёт снапшот, пишет MobileGestalt и предлагает респринг."))
            }
        }
        .searchable(text: $search, prompt: DGL("Search keys", "Поиск ключей"))
        .navigationTitle(DGL("Key Catalog", "Каталог ключей"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(DGL("Add Custom Key", "Добавить свой ключ"), isPresented: $showAdd) {
            TextField(DGL("Hash or literal key", "Хэш или литеральный ключ"), text: $addHash)
                .font(.caption.monospaced())
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            TextField(DGL("Name", "Название"), text: $addName)
            Button(DGL("Cancel", "Отмена"), role: .cancel) {}
            Button(DGL("Add", "Добавить")) {
                guard !addHash.isEmpty else { return }
                customKeys.append(MGCustomKey(key: addHash, value: 1, isOn: true))
            }
        } message: {
            Text(DGL("A wrong hash writes an unknown key. Keep a snapshot.", "Неверный хэш запишет неизвестный ключ. Держите снапшот."))
        }
    }

    @ViewBuilder
    private func entryRow(_ entry: MGKeyEntry) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(entry.name)
                    if MGDanger.isCritical(entry.hash) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption2).foregroundStyle(.orange)
                    }
                }
                Text(entry.hash)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if store.cacheExtra[entry.hash] != nil {
                    Text(DGL("present in CacheExtra", "есть в CacheExtra"))
                        .font(.caption2).foregroundStyle(.green)
                }
            }
            Spacer()
            if entry.isFlag {
                if entry.hash == MGKey.parallax {
                    Toggle("", isOn: store.mgDisabledBinding(entry.hash))
                        .labelsHidden()
                } else {
                    Toggle("", isOn: store.mgKeyBinding([entry.hash]))
                        .labelsHidden()
                }
            }
        }
        .contextMenu {
            Button {
                UIPasteboard.general.string = entry.hash
                Haptic.shared.play(.soft)
            } label: { Label(DGL("Copy Hash", "Скопировать хэш"), systemImage: "doc.on.doc") }
            Button {
                customKeys.append(MGCustomKey(key: entry.hash, value: 1, isOn: true))
            } label: { Label(DGL("Add to Custom Keys", "Добавить в свои ключи"), systemImage: "plus") }
        }
    }

    private func groupSymbol(_ group: String) -> String {
        switch group {
        case "Display": return "display"
        case "Hardware": return "cpu"
        case "Internal": return "ant"
        case "Eligibility": return "apple.intelligence"
        case "iPadOS": return "ipad"
        default: return "square.grid.3x3"
        }
    }

    private func applyChanges() {
        _ = SnapshotStore.shared.captureCurrent(named: "Before key catalog apply", automatic: true)
        guard let data = try? PropertyListSerialization.data(fromPropertyList: store.mgCurrentDict, format: .binary, options: 0),
              mgWrite(data) else {
            Alertinator.shared.alert(title: DGL("Apply failed", "Ошибка применения"), body: DGL("MobileGestalt write failed.", "Не удалось записать MobileGestalt."))
            return
        }
        Haptic.shared.play(.soft)
        Alertinator.shared.alert(title: DGL("Applied", "Применено"), body: AppMsg.applied,
                                 actionLabel: DGL("Respring", "Респринг"),
                                 action: { DiggerManager.shared.shouldRespring = true })
    }
}
