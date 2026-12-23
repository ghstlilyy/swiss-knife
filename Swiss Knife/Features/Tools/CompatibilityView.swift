//
//  CompatibilityView.swift
//  Digger
//
//  Honest capability matrix: what actually works on this build, measured on
//  the device instead of promised by a version range.
//

import SwiftUI
import Darwin

struct CompatibilityRow: Identifiable {
    enum Status {
        case works, partial, unsupported, info

        var color: Color {
            switch self {
            case .works: return .green
            case .partial: return .orange
            case .unsupported: return .red
            case .info: return .secondary
            }
        }

        var symbol: String {
            switch self {
            case .works: return "checkmark.circle.fill"
            case .partial: return "exclamationmark.triangle.fill"
            case .unsupported: return "xmark.circle.fill"
            case .info: return "info.circle"
            }
        }

        var label: String {
            switch self {
            case .works: return DGL("works", "работает")
            case .partial: return DGL("partial", "частично")
            case .unsupported: return DGL("unavailable", "недоступно")
            case .info: return DGL("info", "справка")
            }
        }
    }

    var id: String { feature }
    let feature: String
    let status: Status
    let detail: String
}

struct CompatibilityView: View {
    @State private var rows: [CompatibilityRow] = []
    @State private var isLoading = true

    var body: some View {
        List {
            if isLoading {
                Section { HStack { ProgressView(); Text(DGL("Probing…", "Проверяю…")) } }
            } else {
                Section {
                    ForEach(rows) { row in
                        HStack(alignment: .top, spacing: 10) {
                            Image(systemName: row.status.symbol)
                                .foregroundStyle(row.status.color)
                                .frame(width: 20)
                            VStack(alignment: .leading, spacing: 2) {
                                HStack {
                                    Text(row.feature).font(.subheadline.weight(.medium))
                                    Spacer()
                                    Text(row.status.label)
                                        .font(.caption2)
                                        .foregroundStyle(row.status.color)
                                }
                                Text(row.detail)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                } header: {
                    HeaderLabel(DGL("This Device", "Это устройство"), symbol: "iphone.gen3")
                } footer: {
                    Text(DGL("Statuses are computed at runtime: entitlement checks, sandbox probes, container discovery and file writability. They can differ from the marketing version range.",
                           "Статусы вычисляются на месте: проверка entitlement'ов, проба песочницы, поиск контейнеров и запись файлов. Они могут отличаться от заявленного диапазона версий."))
                }

                Section {
                    Text(DGL("iOS 26.x: pathleak and worse_query remain the main path. MobileGestalt depends on writability; PosterBoard descriptors differ from iOS 27 and some providers are missing.\n\niOS 27.0–27.1: hotd0g works on development signatures with the Siri entitlement. Airlift is patched from 27.2 beta 3 (CVE-2026-112612).\n\niOS 27.2+: pathleak + worse_query only; Airlift and most host-side media escapes are dead.",
                           "iOS 26.x: основной путь — pathleak и worse_query. MobileGestalt зависит от доступности записи; дескрипторы PosterBoard отличаются от iOS 27, часть провайдеров отсутствует.\n\niOS 27.0–27.1: hotd0g работает на dev-подписи с Siri entitlement. Airlift пропатчен с 27.2 beta 3 (CVE-2026-112612).\n\niOS 27.2+: только pathleak + worse_query; Airlift и большинство host-side media escape мертвы."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } header: {
                    HeaderLabel(DGL("Version Notes", "Заметки по версиям"), symbol: "calendar.badge.clock")
                }

                Section {
                    NavigationLink { DiagnosticsHubView() } label: {
                        Label(DGL("Run Full Diagnostics", "Запустить полную диагностику"), systemImage: "stethoscope")
                    }
                    NavigationLink { AccessMatrixView() } label: {
                        Label(DGL("Access Matrix", "Матрица доступа"), systemImage: "square.grid.3x3")
                    }
                } header: {
                    HeaderLabel(DGL("More", "Ещё"), symbol: "ellipsis.circle")
                }
            }
        }
        .navigationTitle(DGL("Compatibility", "Совместимость"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: build)
    }

    private func build() {
        isLoading = true
        DispatchQueue.global(qos: .userInitiated).async {
            var result: [CompatibilityRow] = []

            result.append(CompatibilityRow(
                feature: DGL("iOS support", "Поддержка iOS"),
                status: isSupported() ? .works : .unsupported,
                detail: "iOS \(vrs.majorVersion).\(vrs.minorVersion).\(vrs.patchVersion) (\(buildNumber()))"
            ))

            let mgWritable = fm.isWritableFile(atPath: MGURL.fsGestaltURL.path)
            let mgReadable = fm.isReadableFile(atPath: MGURL.fsGestaltURL.path)
            result.append(CompatibilityRow(
                feature: "MobileGestalt",
                status: mgWritable ? .works : (mgReadable ? .partial : .unsupported),
                detail: mgWritable ? DGL("Cache is writable; tweaks can be applied.", "Кэш доступен для записи; твики применяются.")
                    : mgReadable ? DGL("Readable only; tweaks will not apply.", "Только чтение; твики не применятся.")
                    : DGL("No access to the MobileGestalt cache.", "Нет доступа к кэшу MobileGestalt.")
            ))

            switch Hotd0g.shared.availability {
            case .available(let control):
                result.append(CompatibilityRow(feature: "hotd0g", status: .works, detail: DGL("Connected via \(control).", "Подключён через \(control).")))
            case .unavailable(let reason):
                result.append(CompatibilityRow(feature: "hotd0g", status: .unsupported, detail: reason))
            case .disabled:
                result.append(CompatibilityRow(feature: "hotd0g", status: .partial, detail: DGL("Disabled in Settings; worse_query is used.", "Отключён в настройках; используется worse_query.")))
            case .checking:
                result.append(CompatibilityRow(feature: "hotd0g", status: .partial, detail: DGL("Not probed yet.", "Ещё не проверялся.")))
            }

            let probe = access.probe()
            let wqOK = probe.first { $0.method == .worseQuery }?.ok ?? false
            let directOK = probe.first { $0.method == .direct }?.ok ?? false
            result.append(CompatibilityRow(
                feature: "worse_query / pathleak",
                status: (wqOK || directOK) ? .works : .unsupported,
                detail: wqOK ? DGL("Sandbox extension granted.", "Расширение песочницы выдано.")
                    : directOK ? DGL("Paths already reachable.", "Пути уже доступны.")
                    : DGL("Could not reach /var/mobile/Library/Preferences.", "Не удалось достать /var/mobile/Library/Preferences.")
            ))

            let pb = containerRegistry.path(for: "com.apple.PosterBoard")
            result.append(CompatibilityRow(
                feature: DGL("PosterBoard wallpapers", "Обои PosterBoard"),
                status: pb == nil ? .unsupported : .works,
                detail: pb.map { DGL("Container found: \(URL(fileURLWithPath: $0).lastPathComponent)", "Контейнер найден: \(URL(fileURLWithPath: $0).lastPathComponent)") }
                    ?? DGL("PosterBoard container not discovered; run Settings → Fetch.", "Контейнер PosterBoard не найден; запустите Fetch в настройках.")
            ))

            let phone = containerRegistry.path(for: "com.apple.mobilephone")
            result.append(CompatibilityRow(
                feature: DGL("Dialer themes", "Темы дозвона"),
                status: phone == nil ? .unsupported : .works,
                detail: phone == nil ? DGL("Phone container not discovered.", "Контейнер Phone не найден.") : DGL("TelephonyUI caches are reachable.", "Кэши TelephonyUI доступны.")
            ))

            result.append(CompatibilityRow(
                feature: DGL("Gester tweaks", "Твики Gester"),
                status: mgWritable ? .works : .unsupported,
                detail: DGL("Version spoof, AI region, personas and recipes need MobileGestalt write access.",
                          "Спуф версии, AI-регион, персоны и рецепты требуют записи MobileGestalt.")
            ))

            let airliftDead: Bool = {
                if vrs.majorVersion > 27 { return true }
                if vrs.majorVersion < 27 { return false }
                return vrs.minorVersion >= 2
            }()
            result.append(CompatibilityRow(
                feature: "Airlift",
                status: airliftDead ? .unsupported : .partial,
                detail: airliftDead
                    ? DGL("Patched from iOS 27.2 beta 3; needs iOS 18–27.2 beta 2 and a loopback tunnel.",
                        "Пропатчен с iOS 27.2 beta 3; нужен iOS 18–27.2 beta 2 и loopback-туннель.")
                    : DGL("Possible with a loopback tunnel and a pairing record. MobileGestalt is still out of reach.",
                        "Возможен с loopback-туннелем и pairing-записью. MobileGestalt всё равно недоступен.")
            ))

            let tunnel = currentUTUN()
            result.append(CompatibilityRow(
                feature: DGL("Loopback tunnel", "Loopback-туннель"),
                status: tunnel.isEmpty ? .unsupported : .works,
                detail: tunnel.isEmpty ? DGL("No utun interface with a 10.7.x address.", "Нет utun с адресом 10.7.x.")
                    : DGL("Found: \(tunnel)", "Найден: \(tunnel)")
            ))

            let final = result
            DispatchQueue.main.async {
                rows = final
                isLoading = false
            }
        }
    }

    private func currentUTUN() -> String {
        var pointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&pointer) == 0, let first = pointer else { return "" }
        defer { freeifaddrs(pointer) }
        var found = ""
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let entry = cursor {
            let name = String(cString: entry.pointee.ifa_name)
            if name.hasPrefix("utun"), let addr = entry.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) {
                var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(addr, socklen_t(addr.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                    let address = String(cString: host)
                    if address.hasPrefix("10.7.") || address.hasPrefix("10.0.") {
                        found = "\(name) \(address)"
                    }
                }
            }
            cursor = entry.pointee.ifa_next
        }
        return found
    }
}
