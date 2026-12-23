//
//  DiagnosticsHubView.swift
//  Digger
//
//  The "why isn't this working?" screen. It shows measured facts (signature,
//  entitlement, mach-lookup, exploit latency, MobileGestalt writability) and
//  can export everything as one support bundle.
//

import SwiftUI

struct DiagnosticsHubView: View {
    @State private var probes: [AccessProbe] = []
    @State private var isProbing = false
    @State private var includePrivate = false
    @State private var isBuilding = false
    @Environment(\.dismiss) private var dismiss

    private var mgWritable: Bool { fm.isWritableFile(atPath: MGURL.fsGestaltURL.path) }
    private var mgReadable: Bool { fm.isReadableFile(atPath: MGURL.fsGestaltURL.path) }

    var body: some View {
        List {
            Section {
                Text(DiagnosticsReport.deviceSummary())
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
            } header: {
                HeaderLabel(DGL("Device", "Устройство"), symbol: "iphone")
            }

            Section {
                Text(DiagnosticsReport.signatureSummary())
                    .font(.system(size: 11, design: .monospaced))
                    .textSelection(.enabled)
                Button {
                    UIPasteboard.general.string = DiagnosticsReport.signatureSummary()
                    Haptic.shared.play(.soft)
                } label: {
                    Label(DGL("Copy Signature Report", "Скопировать отчёт о подписи"), systemImage: "doc.on.doc")
                }
            } header: {
                HeaderLabel(DGL("Signature", "Подпись"), symbol: "signature")
            } footer: {
                Text(DGL("This explains why hotd0g may refuse to connect. JIT is listed for reference only; hotd0g does not require it.",
                       "Здесь указана реальная причина, по которой hotd0g может не подключаться. JIT показан только для справки — hotd0g его не требует."))
            }

            Section {
                ForEach(probes) { probe in
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: probe.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                            .foregroundStyle(probe.ok ? .green : .red)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(probe.method.title)
                                    .font(.subheadline.weight(.semibold))
                                Spacer()
                                Text(String(format: "%.1f ms", probe.milliseconds))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Text(probe.detail)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                Button {
                    runProbe()
                } label: {
                    HStack {
                        if isProbing { ProgressView().controlSize(.small) }
                        Text(isProbing ? DGL("Testing…", "Проверяю…") : DGL("Run Access Matrix", "Проверить доступ"))
                    }
                }
                .disabled(isProbing)
            } header: {
                HeaderLabel(DGL("Access Matrix", "Матрица доступа"), symbol: "square.grid.3x3")
            } footer: {
                Text(DGL("Each method is timed against /var/mobile/Library/Preferences. The first green row is what Swiss Knife will use.",
                       "Каждый метод проверяется на /var/mobile/Library/Preferences. Первая зелёная строка — то, что Swiss Knife использует на этом устройстве."))
            }

            Section {
                CompatLabeledContent(DGL("MobileGestalt", "MobileGestalt"),
                               value: mgReadable ? (mgWritable ? DGL("read + write", "чтение + запись") : DGL("read only", "только чтение")) : DGL("no access", "нет доступа"))
                CompatLabeledContent(DGL("Changed keys", "Изменённых ключей"),
                               value: "\(SnapshotStore.currentChanges(against: fm.contents(atPath: MGURL.savedGestaltURL.path)).count)")
                CompatLabeledContent(DGL("Snapshots", "Снапшоты"), value: "\(SnapshotStore.shared.snapshots.count)")
                CompatLabeledContent(DGL("Containers", "Контейнеры"), value: "\(containerRegistry.count)")
                NavigationLink(DGL("Open Snapshots", "Открыть снапшоты")) { SnapshotsView() }
                NavigationLink(DGL("Open Access Matrix", "Проверка доступа")) { AccessMatrixView() }
            } header: {
                HeaderLabel(DGL("State", "Состояние"), symbol: "waveform.path.ecg")
            }

            Section {
                Toggle(isOn: $includePrivate) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(DGL("Include MG snapshots", "Включить снапшоты MG"))
                        Text(DGL("Snapshots may contain serial numbers and device identifiers.", "Снапшоты могут содержать серийные номера и идентификаторы устройства."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Button {
                    buildBundle()
                } label: {
                    HStack {
                        if isBuilding { ProgressView().controlSize(.small) }
                        Label(DGL("Create Support Bundle", "Создать support bundle"), systemImage: "shippingbox")
                    }
                }
                .disabled(isBuilding)
            } header: {
                HeaderLabel(DGL("Support", "Поддержка"), symbol: "lifepreserver")
            } footer: {
                Text(DGL("One zip with the report, both MobileGestalt copies and the recent log. Share it with the maintainer instead of screenshots.",
                       "Один zip с отчётом, обеими копиями MobileGestalt и свежим логом. Отправьте его вместо скриншотов."))
            }

            Section {
                Text(DiagnosticsReport.gestaltSummary())
                    .font(.system(size: 10, design: .monospaced))
                    .textSelection(.enabled)
            } header: {
                HeaderLabel(DGL("Gestalt Diff", "Разница Gestalt"), symbol: "arrow.left.arrow.right")
            }
        }
        .navigationTitle(DGL("Diagnostics", "Диагностика"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if probes.isEmpty { runProbe() }
        }
    }

    private func runProbe() {
        isProbing = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = access.probe()
            DispatchQueue.main.async {
                probes = result
                isProbing = false
            }
        }
    }

    private func buildBundle() {
        isBuilding = true
        let include = includePrivate
        DispatchQueue.global(qos: .userInitiated).async {
            let url = SupportBundle.shared.make(includePrivateData: include)
            DispatchQueue.main.async {
                isBuilding = false
                if let url {
                    presentShareSheet(with: url)
                } else {
                    Alertinator.shared.alert(title: DGL("Could not create bundle", "Не удалось создать bundle"),
                                             body: DGL("Check the log for details.", "Подробности в логе."))
                }
            }
        }
    }
}

/// Standalone page for the exploit probe, linked from Diagnostics and Settings.
struct AccessMatrixView: View {
    @State private var probes: [AccessProbe] = []
    @State private var isRunning = false
    @State private var customPath = ""

    var body: some View {
        List {
            Section {
                ForEach(probes) { probe in
                    VStack(alignment: .leading, spacing: 3) {
                        HStack {
                            Image(systemName: probe.ok ? "checkmark.circle.fill" : "xmark.circle.fill")
                                .foregroundStyle(probe.ok ? .green : .red)
                            Text(probe.method.title).font(.subheadline.weight(.semibold))
                            Spacer()
                            Text(String(format: "%.1f ms", probe.milliseconds))
                                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                        }
                        Text(probe.path).font(.caption2.monospaced()).foregroundStyle(.secondary)
                        Text(probe.detail).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } header: {
                HeaderLabel(DGL("Results", "Результаты"), symbol: "gauge.with.dots.needle.67percent")
            }

            Section {
                TextField(DGL("Custom path", "Свой путь"), text: $customPath)
                    .font(.caption.monospaced())
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                Button(DGL("Test Custom Path", "Проверить свой путь")) {
                    run(path: customPath.isEmpty ? AccessProvider.probePath : customPath)
                }
                Button(DGL("Test Default Path", "Проверить стандартный путь")) {
                    run(path: AccessProvider.probePath)
                }
            } header: {
                HeaderLabel(DGL("Probe", "Проверка"), symbol: "testtube.2")
            } footer: {
                Text(DGL("A green row means that method can reach the path right now, on this exact build and signature.",
                       "Зелёная строка означает, что метод реально достаёт до пути на этой сборке и подписи."))
            }
        }
        .navigationTitle(DGL("Access Matrix", "Матрица доступа"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            if probes.isEmpty { run(path: AccessProvider.probePath) }
        }
    }

    private func run(path: String) {
        guard !isRunning else { return }
        isRunning = true
        DispatchQueue.global(qos: .userInitiated).async {
            let result = access.probe(path: path)
            DispatchQueue.main.async {
                probes = result
                isRunning = false
            }
        }
    }
}
