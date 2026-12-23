//
//  GlobalSearchView.swift
//  Digger
//
//  F13: one search field over screens, tweaks, MobileGestalt keys and recipes.
//  Results navigate straight to the right editor instead of hunting through
//  three tabs.
//

import SwiftUI

struct SearchItem: Identifiable {
    var id: String { title + category }
    let title: String
    let subtitle: String
    let symbol: String
    let category: String
    let keywords: String
    let destination: AnyView
}

struct GlobalSearchView: View {
    @State private var query = ""
    @State private var items: [SearchItem] = []

    private var filtered: [SearchItem] {
        guard !query.isEmpty else { return items }
        return items.filter {
            $0.title.localizedCaseInsensitiveContains(query)
            || $0.subtitle.localizedCaseInsensitiveContains(query)
            || $0.keywords.localizedCaseInsensitiveContains(query)
            || $0.category.localizedCaseInsensitiveContains(query)
        }
    }

    private var categories: [String] {
        var seen: [String] = []
        for item in filtered where !seen.contains(item.category) { seen.append(item.category) }
        return seen
    }

    var body: some View {
        List {
            if filtered.isEmpty {
                CompatContentUnavailableView.search(text: query)
            }
            ForEach(categories, id: \.self) { category in
                Section {
                    ForEach(filtered.filter { $0.category == category }) { item in
                        NavigationLink {
                            item.destination
                        } label: {
                            HStack(spacing: 10) {
                                Image(systemName: item.symbol)
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 22)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(item.title)
                                    Text(item.subtitle)
                                        .font(.caption).foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                            }
                        }
                    }
                } header: {
                    HeaderLabel(category, symbol: "magnifyingglass")
                }
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                    prompt: DGL("Screens, tweaks, keys…", "Экраны, твики, ключи…"))
        .navigationTitle(DGL("Search", "Поиск"))
        .navigationBarTitleDisplayMode(.inline)
        .onAppear(perform: build)
    }

    private func build() {
        var result: [SearchItem] = []

        func add(_ title: String, _ subtitle: String, _ symbol: String, _ category: String,
                 _ keywords: String = "", destination: AnyView) {
            result.append(SearchItem(title: title, subtitle: subtitle, symbol: symbol,
                                     category: category, keywords: keywords, destination: destination))
        }

        add(DGL("MobileGestalt", "MobileGestalt"), DGL("Hardware flags, region, AI, version", "Флаги железа, регион, AI, версия"),
            "cpu", DGL("Tweaks", "Твики"), "gestalt mg cacheextra", destination: AnyView(GestaltView()))
        add(DGL("Config Tweaks", "Config Tweaks"), DGL("Device name, supervision, footnote", "Имя устройства, надзор, сноска"),
            "doc.badge.gearshape", DGL("Tweaks", "Твики"), "config setup assistant", destination: AnyView(ConfigView()))
        add(DGL("File Operations", "File Operations"), DGL("Grant access, import, overwrite", "Доступ, импорт, перезапись"),
            "wrench.and.screwdriver", DGL("Tweaks", "Твики"), "overwrite move delete", destination: AnyView(OperationsView()))
        add(DGL("Dialer Themer", "Dialer Themer"), DGL("TelephonyUI keys", "Клавиши TelephonyUI"),
            "phone", DGL("Theming", "Темы"), "keypad dialer keys", destination: AnyView(KeypadView()))

        add(DGL("Snapshots", "Снапшоты"), DGL("MobileGestalt timeline and rollback", "Таймлайн и откат MobileGestalt"),
            "clock.arrow.circlepath", DGL("Safety", "Безопасность"), "backup restore diff", destination: AnyView(SnapshotsView()))
        add(DGL("Personas", "Персоны"), DGL("Switch full CacheExtra profiles", "Переключение профилей CacheExtra"),
            "person.2.badge.gearshape", DGL("Safety", "Безопасность"), "persona profile ai region version", destination: AnyView(DevicePersonasView()))
        add(DGL("Gestalt Recipes", "Рецепты Gestalt"), DGL("Curated and shareable presets", "Готовые и общие пресеты"),
            "sparkles", DGL("Safety", "Безопасность"), "recipe preset json qr", destination: AnyView(GestaltPresetsView()))
        add(DGL("Key Catalog", "Каталог ключей"), DGL("All known MobileGestalt keys", "Все известные ключи MobileGestalt"),
            "key.horizontal", DGL("Safety", "Безопасность"), "keys hashes custom", destination: AnyView(KeyCatalogView()))
        add(DGL("Why Didn't It Apply?", "Почему не применилось?"), DGL("Pipeline wizard", "Визард цепочки"),
            "questionmark.circle", DGL("Diagnostics", "Диагностика"), "troubleshoot apply failed", destination: AnyView(WhyNotAppliedView()))
        add(DGL("Diagnostics", "Диагностика"), DGL("Signature, access, support bundle", "Подпись, доступ, support bundle"),
            "stethoscope", DGL("Diagnostics", "Диагностика"), "support signature hotd0g", destination: AnyView(DiagnosticsHubView()))
        add(DGL("Access Matrix", "Матрица доступа"), DGL("Measure every escape method", "Замерить каждый метод"),
            "square.grid.3x3", DGL("Diagnostics", "Диагностика"), "probe hotd0g worse_query", destination: AnyView(AccessMatrixView()))
        add(DGL("Compatibility", "Совместимость"), DGL("What works on this build", "Что работает на этой сборке"),
            "checkmark.seal", DGL("Diagnostics", "Диагностика"), "matrix ios 26 27", destination: AnyView(CompatibilityView()))
        add(DGL("Crash Logs", "Логи падений"), DGL("Crash, panic and jetsam logs", "Краши, паника, jetsam"),
            "xmark.octagon", DGL("Diagnostics", "Диагностика"), "crash panic ips log", destination: AnyView(CrashLogsView()))
        add(DGL("Hardware", "Железо"), DGL("Battery, thermal, memory, network", "Батарея, температура, память, сеть"),
            "cpu", DGL("Diagnostics", "Диагностика"), "battery disk network utun", destination: AnyView(HardwareView()))
        add(DGL("Airlift Guide", "Гайд по Airlift"), DGL("WireGuard route and limits", "Маршрут через WireGuard и ограничения"),
            "airplane.departure", DGL("Diagnostics", "Диагностика"), "airlift vpn wireguard pairing", destination: AnyView(AirliftGuideView()))

        add(DGL("Containers", "Контейнеры"), DGL("Apps, groups, bundles with names", "Приложения, группы, бандлы"),
            "shippingbox", DGL("Files", "Файлы"), "container bundle id inspector", destination: AnyView(ContainerInspectorView()))
        add(DGL("App Inspector", "Инспектор приложений"), DGL("Info.plist, schemes, provisioning", "Info.plist, схемы, профиль"),
            "doc.badge.gearshape", DGL("Files", "Файлы"), "ipa bundle entitlements", destination: AnyView(AppInspectorView()))
        add(DGL("SpringBoard Layout", "Раскладка SpringBoard"), DGL("Backup and restore home screen", "Бэкап и восстановление экрана"),
            "square.grid.3x3", DGL("Files", "Файлы"), "iconstate layout springboard", destination: AnyView(SpringBoardLayoutView()))
        add(DGL("Carrier Bundles", "Операторские бандлы"), DGL("Experimental carrier overlays", "Экспериментальные оверлеи"),
            "antenna.radiowaves.left.and.right", DGL("Files", "Файлы"), "carrier volte experimental", destination: AnyView(CarrierBundleView()))

        for entry in mgKeyCatalog {
            add(entry.name, entry.hash, "switch.2", DGL("MobileGestalt Keys", "Ключи MobileGestalt"),
                entry.note + " " + entry.group, destination: AnyView(KeyCatalogView()))
        }

        items = result
    }
}
