//
//  SnapshotsView.swift
//  Digger
//
//  MobileGestalt timeline: named snapshots, a key-level diff, and rollback to
//  any point. Apply creates an automatic snapshot first, so this is also the
//  "undo" history for tweaks.
//

import SwiftUI

struct SnapshotsView: View {
    @ObservedObject private var store = SnapshotStore.shared
    @State private var showCreate = false
    @State private var newName = ""
    @State private var diffSnapshot: MGSnapshot?
    @State private var renameTarget: MGSnapshot?
    @State private var renameText = ""
    @State private var pendingRestore: MGSnapshot?

    private var originalChanges: [MGChange] {
        SnapshotStore.currentChanges(against: fm.contents(atPath: MGURL.savedGestaltURL.path))
    }

    var body: some View {
        List {
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(DGL("Current vs original", "Текущее против оригинала"))
                        Text("\(originalChanges.count) " + DGL("changed keys", "изменённых ключей"))
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Image(systemName: originalChanges.isEmpty ? "checkmark.seal" : "exclamationmark.triangle.fill")
                        .foregroundStyle(originalChanges.isEmpty ? .green : .orange)
                }
                NavigationLink {
                    MGDiffView(title: DGL("Current vs Original", "Текущее против оригинала"), changes: originalChanges,
                               baseTitle: DGL("Original", "Оригинал"), targetTitle: DGL("Current", "Текущее"))
                } label: {
                    Label(DGL("Show Diff", "Показать разницу"), systemImage: "arrow.left.arrow.right")
                }
                Button {
                    newName = "Snapshot \(store.snapshots.count + 1)"
                    showCreate = true
                } label: {
                    Label(DGL("Create Snapshot", "Создать снапшот"), systemImage: "camera.aperture")
                }
            } header: {
                HeaderLabel(DGL("Timeline", "Таймлайн"), symbol: "clock.arrow.circlepath")
            } footer: {
                Text(DGL("Snapshots are binary copies of the whole MobileGestalt cache. Restoring one writes it back exactly, then asks for a respring.",
                       "Снапшоты — это полные бинарные копии кэша MobileGestalt. Восстановление записывает копию обратно и предлагает респринг."))
            }

            if store.snapshots.isEmpty {
                Section {
                    Text(DGL("No snapshots yet. Tap Create Snapshot or apply any tweak.", "Снапшотов пока нет. Создайте вручную или примените любой твик."))
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(store.snapshots) { snapshot in
                        Button {
                            diffSnapshot = snapshot
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: snapshot.automatic ? "clock.arrow.circlepath" : "bookmark.fill")
                                    .foregroundStyle(snapshot.automatic ? .orange : .accentColor)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(snapshot.name).foregroundStyle(.primary)
                                    HStack(spacing: 6) {
                                        Text(snapshot.createdAt.formatted(date: .abbreviated, time: .shortened))
                                        if snapshot.automatic {
                                            Text("auto").padding(.horizontal, 5).padding(.vertical, 1)
                                                .background(Color.orange.opacity(0.18), in: .capsule)
                                        }
                                    }
                                    .font(.caption).foregroundStyle(.secondary)
                                    if !snapshot.note.isEmpty {
                                        Text(snapshot.note).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                }
                                Spacer()
                            }
                        }
                        .contextMenu {
                            Button {
                                pendingRestore = snapshot
                            } label: {
                                Label(DGL("Restore", "Восстановить"), systemImage: "arrow.uturn.backward")
                            }
                            Button {
                                renameTarget = snapshot
                                renameText = snapshot.name
                            } label: {
                                Label(DGL("Rename", "Переименовать"), systemImage: "pencil")
                            }
                            Button(role: .destructive) {
                                store.delete(snapshot)
                            } label: {
                                Label(DGL("Delete", "Удалить"), systemImage: "trash")
                            }
                        }
                    }
                    .onDelete { indexSet in
                        for index in indexSet { store.delete(store.snapshots[index]) }
                    }
                } header: {
                    HeaderLabel(DGL("Snapshots", "Снапшоты"), symbol: "square.stack.3d.up")
                }
            }
        }
        .navigationTitle(DGL("Snapshots", "Снапшоты"))
        .navigationBarTitleDisplayMode(.inline)
        .alert(DGL("New Snapshot", "Новый снапшот"), isPresented: $showCreate) {
            TextField(DGL("Name", "Название"), text: $newName)
            Button(DGL("Cancel", "Отмена"), role: .cancel) {}
            Button(DGL("Save", "Сохранить")) {
                _ = store.captureCurrent(named: newName, note: "Manual snapshot")
            }
        }
        .alert(DGL("Rename Snapshot", "Переименовать снапшот"), isPresented: Binding(
            get: { renameTarget != nil },
            set: { if !$0 { renameTarget = nil } }
        )) {
            TextField(DGL("Name", "Название"), text: $renameText)
            Button(DGL("Cancel", "Отмена"), role: .cancel) { renameTarget = nil }
            Button(DGL("Save", "Сохранить")) {
                if let target = renameTarget { store.rename(target, to: renameText) }
                renameTarget = nil
            }
        }
        .alert(DGL("Restore snapshot?", "Восстановить снапшот?"), isPresented: Binding(
            get: { pendingRestore != nil },
            set: { if !$0 { pendingRestore = nil } }
        )) {
            Button(DGL("Cancel", "Отмена"), role: .cancel) { pendingRestore = nil }
            Button(DGL("Restore", "Восстановить"), role: .destructive) {
                if let target = pendingRestore {
                    let res = store.restore(target)
                    pendingRestore = nil
                    Alertinator.shared.alert(title: res.0 ? DGL("Snapshot restored", "Снапшот восстановлен") : DGL("Restore failed", "Ошибка восстановления"),
                                             body: res.1 + (res.0 ? "\n\n" + DGL("Respring to apply.", "Сделайте респринг, чтобы применить.") : ""),
                                             showCancel: !res.0,
                                             actionLabel: res.0 ? DGL("Respring", "Респринг") : "OK",
                                             action: { if res.0 { DiggerManager.shared.shouldRespring = true } })
                }
            }
        } message: {
            Text(DGL("The current MobileGestalt will be replaced by this snapshot.", "Текущий MobileGestalt будет заменён этим снапшотом."))
        }
        .sheet(item: $diffSnapshot) { snapshot in
            CompatNavigationStack {
                MGDiffView(
                    title: snapshot.name,
                    changes: SnapshotStore.changes(from: store.data(for: snapshot),
                                                   to: fm.contents(atPath: MGURL.fsGestaltURL.path)),
                    baseTitle: DGL("Snapshot", "Снапшот"),
                    targetTitle: DGL("Current", "Текущее")
                )
                .toolbar {
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button(DGL("Close", "Закрыть")) { diffSnapshot = nil }
                    }
                }
            }
        }
    }
}

struct MGDiffView: View {
    let title: String
    let changes: [MGChange]
    let baseTitle: String
    let targetTitle: String

    var body: some View {
        List {
            if changes.isEmpty {
                Section {
                    Label(DGL("No differences.", "Различий нет."), systemImage: "checkmark.circle")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    ForEach(changes) { change in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack(spacing: 6) {
                                Image(systemName: change.symbol)
                                    .foregroundStyle(change.isAddition ? .green : change.isRemoval ? .red : .orange)
                                Text(change.key)
                                    .font(.caption.monospaced())
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                if MGDanger.isCritical(change.key) {
                                    Image(systemName: "exclamationmark.triangle.fill")
                                        .font(.caption2)
                                        .foregroundStyle(.yellow)
                                }
                            }
                            HStack(alignment: .top, spacing: 4) {
                                Text(change.oldValue ?? "∅")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(.secondary)
                                    .modifier(DiggerStrikethrough(active: change.isRemoval))
                                Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
                                Text(change.newValue ?? "∅")
                                    .font(.caption2.monospaced())
                                    .foregroundStyle(change.isRemoval ? .red : .primary)
                            }
                        }
                        .padding(.vertical, 1)
                    }
                } header: {
                    HeaderLabel("\(baseTitle) → \(targetTitle)", symbol: "arrow.left.arrow.right")
                } footer: {
                    Text(DGL("\(changes.count) keys differ.", "Отличается ключей: \(changes.count)."))
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// R5: dry-run review of an Apply. Shown only when a high-risk key changes,
/// naming the keys and requiring an explicit confirmation.
struct ApplyReviewSheet: View {
    let changes: [MGChange]
    let onCancel: () -> Void
    let onConfirm: () -> Void

    private var critical: [MGChange] { changes.filter { MGDanger.isCritical($0.key) } }

    var body: some View {
        CompatNavigationStack {
            List {
                Section {
                    Label {
                        Text(DGL("These keys can change device identity, region, Siri, Face ID or boot behaviour. A snapshot will be saved before the write.",
                               "Эти ключи могут изменить идентичность устройства, регион, Siri, Face ID или загрузку. Перед записью будет создан снапшот."))
                            .font(.callout)
                    } icon: {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                    }
                }

                Section {
                    ForEach(changes) { change in
                        VStack(alignment: .leading, spacing: 3) {
                            HStack(spacing: 4) {
                                Image(systemName: change.symbol)
                                    .font(.caption2)
                                    .foregroundStyle(MGDanger.isCritical(change.key) ? .orange : .secondary)
                                Text(change.key).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                            }
                            HStack(spacing: 4) {
                                Text(change.oldValue ?? "∅").font(.caption2.monospaced()).foregroundStyle(.secondary)
                                Image(systemName: "arrow.right").font(.caption2).foregroundStyle(.tertiary)
                                Text(change.newValue ?? "∅").font(.caption2.monospaced())
                            }
                        }
                    }
                } header: {
                    HeaderLabel(DGL("\(changes.count) changes · \(critical.count) high risk", "Изменений: \(changes.count) · опасных: \(critical.count)"), symbol: "arrow.left.arrow.right")
                } footer: {
                    Text(critical.map(\.key).joined(separator: ", "))
                        .font(.caption2)
                }
            }
            .navigationTitle(DGL("Review Apply", "Проверка применения"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button(DGL("Cancel", "Отмена"), action: onCancel)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(DGL("Apply Anyway", "Всё равно применить"), role: .destructive, action: onConfirm)
                }
            }
        }
        .applyDiggerSheetDetents()
    }
}
