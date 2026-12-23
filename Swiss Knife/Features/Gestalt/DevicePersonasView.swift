//
//  DevicePersonasView.swift
//  Digger
//
//  Named "device personas": a full CacheExtra snapshot you can switch with one
//  tap (AI spoof + region + version + demo mode together), instead of toggling
//  ten rows by hand.
//

import SwiftUI
import Combine

struct DevicePersona: Identifiable, Codable, Equatable {
    var id: UUID
    var name: String
    var createdAt: Date
    var note: String
    /// Binary plist of the whole CacheExtra dictionary.
    var cacheExtra: Data
}

final class PersonaStore: ObservableObject {
    static let shared = PersonaStore()

    @Published private(set) var personas: [DevicePersona] = []
    private let key = "devicePersonas.v1"

    private init() { load() }

    var currentSummary: String {
        let extra = GestaltStore.shared.cacheExtra
        let ai = GestaltStore.shared.aiModelSummary
        let version = GestaltStore.shared.versionSpoofSummary
        let region = extra[MGKey.regionCode] as? String ?? "—"
        return "\(ai) · \(version) · \(region)"
    }

    @discardableResult
    func captureCurrent(named name: String, note: String = "") -> Bool {
        guard let data = try? PropertyListSerialization.data(fromPropertyList: GestaltStore.shared.cacheExtra, format: .binary, options: 0) else {
            return false
        }
        personas.insert(DevicePersona(id: UUID(), name: name.isEmpty ? "Persona" : name,
                                      createdAt: Date(), note: note, cacheExtra: data), at: 0)
        persist()
        return true
    }

    func cacheExtra(for persona: DevicePersona) -> NSMutableDictionary? {
        guard let plist = try? PropertyListSerialization.propertyList(from: persona.cacheExtra, options: [], format: nil) else { return nil }
        return NSMutableDictionary(dictionary: (plist as? NSDictionary) ?? [:])
    }

    /// Replaces CacheExtra with the persona and writes MobileGestalt.
    @discardableResult
    func apply(_ persona: DevicePersona) -> (Bool, String) {
        guard let extra = cacheExtra(for: persona) else {
            return (false, "Persona data is unreadable.")
        }
        let mg = GestaltStore.shared.mgCurrentDict
        if mg.count == 0 {
            return (false, "MobileGestalt is not loaded.")
        }
        _ = SnapshotStore.shared.captureCurrent(named: "Before \(persona.name)", note: "Automatic before applying persona", automatic: true)
        mg["CacheExtra"] = extra
        guard let data = try? PropertyListSerialization.data(fromPropertyList: mg, format: .binary, options: 0) else {
            return (false, "Could not serialize MobileGestalt.")
        }
        guard mgWrite(data) else {
            return (false, "MobileGestalt write failed. Check access.")
        }
        GestaltStore.shared.mgCurrentDict = mg
        GestaltStore.shared.objectWillChange.send()
        return (true, "Applied \(persona.name).")
    }

    func delete(_ persona: DevicePersona) {
        personas.removeAll { $0.id == persona.id }
        persist()
    }

    func rename(_ persona: DevicePersona, to name: String) {
        guard let index = personas.firstIndex(where: { $0.id == persona.id }) else { return }
        personas[index].name = name
        persist()
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([DevicePersona].self, from: data) else { return }
        personas = decoded
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(personas) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }
}

struct DevicePersonasView: View {
    @ObservedObject private var store = PersonaStore.shared
    @AppStorage("autoRespring") private var autoRespring = false
    @State private var showCapture = false
    @State private var name = ""
    @State private var note = ""
    @State private var pendingApply: DevicePersona?
    @State private var renameTarget: DevicePersona?
    @State private var renameText = ""

    var body: some View {
        List {
            Section {
                CompatLabeledContent(DGL("Current", "Сейчас"), value: store.currentSummary)
                Button {
                    name = "Persona \(store.personas.count + 1)"
                    note = ""
                    showCapture = true
                } label: {
                    Label(DGL("Save Current as Persona", "Сохранить текущее как персону"), systemImage: "person.crop.square.badge.camera")
                }
            } header: {
                HeaderLabel(DGL("Device Persona", "Персона устройства"), symbol: "person.2.badge.gearshape")
            } footer: {
                Text(DGL("A persona stores the entire CacheExtra dictionary. Switching restores it exactly and writes MobileGestalt once. An automatic snapshot is taken before every switch.",
                       "Персона хранит весь словарь CacheExtra. Переключение восстанавливает его целиком и один раз пишет MobileGestalt. Перед переключением автоматически создаётся снапшот."))
            }

            Section {
                if store.personas.isEmpty {
                    Text(DGL("No personas yet.", "Персон пока нет.")).foregroundStyle(.secondary)
                }
                ForEach(store.personas) { persona in
                    Button {
                        pendingApply = persona
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: "person.crop.circle.fill")
                                .foregroundStyle(Color.accentColor)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(persona.name).foregroundStyle(.primary)
                                Text(persona.createdAt.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption).foregroundStyle(.secondary)
                                if !persona.note.isEmpty {
                                    Text(persona.note).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption2).foregroundStyle(.tertiary)
                        }
                    }
                    .contextMenu {
                        Button {
                            pendingApply = persona
                        } label: { Label(DGL("Apply", "Применить"), systemImage: "checkmark.circle") }
                        Button {
                            renameTarget = persona
                            renameText = persona.name
                        } label: { Label(DGL("Rename", "Переименовать"), systemImage: "pencil") }
                        Button(role: .destructive) {
                            store.delete(persona)
                        } label: { Label(DGL("Delete", "Удалить"), systemImage: "trash") }
                    }
                }
            } header: {
                HeaderLabel(DGL("Saved", "Сохранённые"), symbol: "square.stack.3d.up")
            }
        }
        .navigationTitle(DGL("Personas", "Персоны"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(DGL("Save Persona", "Сохранить персону"), isPresented: $showCapture) {
            TextField(DGL("Name", "Название"), text: $name)
            TextField(DGL("Note (optional)", "Заметка (необязательно)"), text: $note)
            Button(DGL("Cancel", "Отмена"), role: .cancel) {}
            Button(DGL("Save", "Сохранить")) {
                _ = store.captureCurrent(named: name, note: note)
            }
        }
        .alert(DGL("Apply persona?", "Применить персону?"), isPresented: Binding(
            get: { pendingApply != nil },
            set: { if !$0 { pendingApply = nil } }
        )) {
            Button(DGL("Cancel", "Отмена"), role: .cancel) { pendingApply = nil }
            Button(DGL("Apply", "Применить")) {
                guard let persona = pendingApply else { return }
                pendingApply = nil
                let res = store.apply(persona)
                if res.0 {
                    Haptic.shared.play(.soft)
                    if autoRespring {
                        DiggerManager.shared.shouldRespring = true
                    } else {
                        Alertinator.shared.alert(title: DGL("Persona applied", "Персона применена"), body: res.1 + "\n\n" + AppMsg.applied,
                                                 actionLabel: DGL("Respring", "Респринг"),
                                                 action: { DiggerManager.shared.shouldRespring = true })
                    }
                } else {
                    Alertinator.shared.alert(title: DGL("Apply failed", "Ошибка применения"), body: res.1)
                }
            }
        } message: {
            Text(DGL("This replaces the whole CacheExtra dictionary. A snapshot is saved first.",
                   "Это заменит весь словарь CacheExtra. Сначала будет создан снапшот."))
        }
    }
}
