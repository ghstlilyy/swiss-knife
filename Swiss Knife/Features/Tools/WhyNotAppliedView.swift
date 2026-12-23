//
//  WhyNotAppliedView.swift
//  Digger
//
//  F14: the "why didn't my tweak apply?" wizard. It walks the actual pipeline
//  (file access → read → edit → write → daemon → respring) and names the first
//  broken step instead of telling the user to reinstall.
//

import SwiftUI

struct ApplyCheck: Identifiable {
    enum State {
        case ok, warn, fail, info

        var color: Color {
            switch self {
            case .ok: return .green
            case .warn: return .orange
            case .fail: return .red
            case .info: return .secondary
            }
        }

        var symbol: String {
            switch self {
            case .ok: return "checkmark.circle.fill"
            case .warn: return "exclamationmark.triangle.fill"
            case .fail: return "xmark.circle.fill"
            case .info: return "info.circle"
            }
        }
    }

    var id: String { title }
    let title: String
    let detail: String
    let state: State
    let fix: Fix?

    enum Fix {
        case grantAccess, respring, openDiagnostics, openSnapshots, restoreOriginal, reapply
    }
}

struct WhyNotAppliedView: View {
    @State private var checks: [ApplyCheck] = []
    @State private var isRunning = true

    var body: some View {
        List {
            Section {
                if isRunning {
                    HStack { ProgressView(); Text(DGL("Checking the pipeline…", "Проверяю цепочку…")) }
                }
                ForEach(checks) { check in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: check.state.symbol)
                            .foregroundStyle(check.state.color)
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(check.title).font(.subheadline.weight(.medium))
                            Text(check.detail).font(.caption).foregroundStyle(.secondary)
                            if let fix = check.fix {
                                fixButton(fix)
                            }
                        }
                    }
                }
            } header: {
                HeaderLabel(DGL("Pipeline", "Цепочка"), symbol: "list.bullet.clipboard")
            } footer: {
                Text(DGL("Checks run against the live MobileGestalt file, not against what the UI thinks it wrote.",
                       "Проверки идут по реальному файлу MobileGestalt, а не по тому, что UI думает, что записал."))
            }

            Section {
                NavigationLink { DiagnosticsHubView() } label: {
                    Label(DGL("Full Diagnostics", "Полная диагностика"), systemImage: "stethoscope")
                }
                NavigationLink { SnapshotsView() } label: {
                    Label(DGL("Snapshots", "Снапшоты"), systemImage: "clock.arrow.circlepath")
                }
                NavigationLink { AccessMatrixView() } label: {
                    Label(DGL("Access Matrix", "Матрица доступа"), systemImage: "square.grid.3x3")
                }
            } header: {
                HeaderLabel(DGL("Tools", "Инструменты"), symbol: "wrench.and.screwdriver")
            }
        }
        .navigationTitle(DGL("Why Didn't It Apply?", "Почему не применилось?"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: run)
        .refreshable { run() }
    }

    @ViewBuilder
    private func fixButton(_ fix: ApplyCheck.Fix) -> some View {
        switch fix {
        case .grantAccess:
            Button(DGL("Grant Access Now", "Выдать доступ")) {
                let res = access.grant(MGURL.fsGestaltURL.deletingLastPathComponent().path)
                if !res.ok {
                    Alertinator.shared.alert(title: DGL("Access denied", "Доступ запрещён"), body: res.detail)
                }
                run()
            }
            .font(.caption)
        case .respring:
            Button(DGL("Respring", "Респринг")) { DiggerManager.shared.shouldRespring = true }
                .font(.caption)
        case .openDiagnostics:
            NavigationLink(DGL("Open Diagnostics", "Открыть диагностику")) { DiagnosticsHubView() }
                .font(.caption)
        case .openSnapshots:
            NavigationLink(DGL("Open Snapshots", "Открыть снапшоты")) { SnapshotsView() }
                .font(.caption)
        case .restoreOriginal:
            Button(DGL("Restore Original", "Восстановить оригинал"), role: .destructive) {
                guard let data = fm.contents(atPath: MGURL.savedGestaltURL.path) else {
                    Alertinator.shared.alert(title: DGL("No backup", "Нет бэкапа"), body: DGL("OriginalGestalt.plist is missing.", "OriginalGestalt.plist отсутствует."))
                    return
                }
                if mgWrite(data) {
                    if let dict = NSMutableDictionary(contentsOf: MGURL.savedGestaltURL) {
                        GestaltStore.shared.mgCurrentDict = dict
                    }
                    Alertinator.shared.alert(title: DGL("Original restored", "Оригинал восстановлен"), body: AppMsg.applied,
                                             actionLabel: DGL("Respring", "Респринг"),
                                             action: { DiggerManager.shared.shouldRespring = true })
                    run()
                } else {
                    Alertinator.shared.alert(title: DGL("Write failed", "Ошибка записи"), body: DGL("MobileGestalt is not writable.", "MobileGestalt недоступен для записи."))
                }
            }
            .font(.caption)
        case .reapply:
            Button(DGL("Re-Apply Current Tweaks", "Применить текущие твики")) {
                let mg = GestaltStore.shared.mgCurrentDict
                guard mg.count > 0,
                      let data = try? PropertyListSerialization.data(fromPropertyList: mg, format: .binary, options: 0) else {
                    Alertinator.shared.alert(title: DGL("Nothing to apply", "Нечего применять"), body: DGL("Open MobileGestalt first.", "Сначала откройте MobileGestalt."))
                    return
                }
                _ = SnapshotStore.shared.captureCurrent(named: "Before re-apply", automatic: true)
                if mgWrite(data) {
                    Alertinator.shared.alert(title: DGL("Applied", "Применено"), body: AppMsg.applied,
                                             actionLabel: DGL("Respring", "Респринг"),
                                             action: { DiggerManager.shared.shouldRespring = true })
                } else {
                    Alertinator.shared.alert(title: DGL("Write failed", "Ошибка записи"), body: DGL("Check access in Diagnostics.", "Проверьте доступ в диагностике."))
                }
                run()
            }
            .font(.caption)
        }
    }

    private func run() {
        isRunning = true
        DispatchQueue.global(qos: .userInitiated).async {
            var result: [ApplyCheck] = []

            result.append(ApplyCheck(
                title: DGL("iOS is supported", "iOS поддерживается"),
                detail: "iOS \(vrs.majorVersion).\(vrs.minorVersion).\(vrs.patchVersion) (\(buildNumber()))",
                state: isSupported() ? .ok : .fail,
                fix: nil
            ))

            let mgPath = MGURL.fsGestaltURL.path
            let exists = fm.fileExists(atPath: mgPath)
            let readable = fm.isReadableFile(atPath: mgPath)
            let writable = fm.isWritableFile(atPath: mgPath)
            result.append(ApplyCheck(
                title: DGL("MobileGestalt file", "Файл MobileGestalt"),
                detail: !exists ? DGL("The cache does not exist at the expected path.", "Кэш отсутствует по ожидаемому пути.")
                    : !readable ? DGL("The cache exists but cannot be read.", "Кэш есть, но недоступен для чтения.")
                    : writable ? DGL("Readable and writable.", "Доступен для чтения и записи.")
                    : DGL("Readable but not writable: tweaks cannot be saved.", "Читается, но не пишется: твики не сохранятся."),
                state: !exists ? .fail : !readable ? .fail : writable ? .ok : .fail,
                fix: writable ? nil : .grantAccess
            ))

            let backup = fm.fileExists(atPath: MGURL.savedGestaltURL.path)
            result.append(ApplyCheck(
                title: DGL("Original backup", "Бэкап оригинала"),
                detail: backup ? DGL("OriginalGestalt.plist is present.", "OriginalGestalt.plist на месте.")
                    : DGL("No original backup. Apply again after opening MobileGestalt to create one.", "Нет бэкапа оригинала. Откройте MobileGestalt, чтобы создать его."),
                state: backup ? .ok : .warn,
                fix: backup ? nil : .reapply
            ))

            let onDisk = fm.contents(atPath: mgPath)
            let changes = SnapshotStore.changes(from: fm.contents(atPath: MGURL.savedGestaltURL.path), to: onDisk)
            result.append(ApplyCheck(
                title: DGL("File contains changes", "В файле есть изменения"),
                detail: changes.isEmpty
                    ? DGL("The file matches the original: nothing has been written yet.", "Файл совпадает с оригиналом: изменения ещё не записаны.")
                    : DGL("\(changes.count) keys differ from the original.", "От оригинала отличаются ключей: \(changes.count)."),
                state: changes.isEmpty ? .warn : .ok,
                fix: changes.isEmpty ? .reapply : nil
            ))

            let inMemory = GestaltStore.shared.mgCurrentDict
            let inMemoryData = try? PropertyListSerialization.data(fromPropertyList: inMemory, format: .binary, options: 0)
            let unsaved = inMemory.count > 0 && inMemoryData != onDisk
            result.append(ApplyCheck(
                title: DGL("Editor vs disk", "Редактор и файл"),
                detail: unsaved
                    ? DGL("The editor has unsaved changes. Tap Apply on the MobileGestalt screen.", "В редакторе есть неприменённые изменения. Нажмите Apply на экране MobileGestalt.")
                    : DGL("Editor matches the file on disk.", "Редактор совпадает с файлом на диске."),
                state: unsaved ? .warn : .ok,
                fix: unsaved ? .reapply : nil
            ))

            let needsRespring = DiggerManager.shared.shouldRespring
            result.append(ApplyCheck(
                title: DGL("Respring", "Респринг"),
                detail: needsRespring
                    ? DGL("A respring is pending and was not performed.", "Респринг был запрошен, но не выполнен.")
                    : DGL("No pending respring. Some changes only appear after one.", "Нет отложенного респринга. Часть изменений видна только после него."),
                state: needsRespring ? .warn : .info,
                fix: needsRespring ? .respring : .respring
            ))

            if let diag = Hotd0g.shared.diagnostics(), let reason = diag.blockingReason {
                result.append(ApplyCheck(
                    title: "hotd0g",
                    detail: reason + " " + DGL("Swiss Knife falls back to worse_query automatically, but it is slower.", "Swiss Knife автоматически переходит на worse_query, но это медленнее."),
                    state: .warn,
                    fix: .openDiagnostics
                ))
            } else if case .unavailable(let reason) = Hotd0g.shared.availability {
                result.append(ApplyCheck(
                    title: "hotd0g",
                    detail: reason,
                    state: .warn,
                    fix: .openDiagnostics
                ))
            } else {
                result.append(ApplyCheck(
                    title: "hotd0g",
                    detail: DGL("No blocker reported for the current signature.", "Для текущей подписи блокеров нет."),
                    state: .ok,
                    fix: nil
                ))
            }

            let hotCritical = changes.filter { MGDanger.isCritical($0.key) }
            if !hotCritical.isEmpty {
                result.append(ApplyCheck(
                    title: DGL("High-risk keys changed", "Изменены опасные ключи"),
                    detail: hotCritical.prefix(8).map(\.key).joined(separator: ", "),
                    state: .warn,
                    fix: .openSnapshots
                ))
            }

            let final = result
            DispatchQueue.main.async {
                checks = final
                isRunning = false
            }
        }
    }
}
