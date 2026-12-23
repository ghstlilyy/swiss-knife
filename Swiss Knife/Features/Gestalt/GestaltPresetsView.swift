//
//  GestaltPresetsView.swift
//  Digger
//
//  Shareable MobileGestalt "recipes": a named set of CacheExtra values that
//  can be exported as JSON, shown as a QR code, imported from a file, loaded
//  into the editor, or applied in one tap.
//

import SwiftUI
import Combine
import CoreImage.CIFilterBuiltins
import UniformTypeIdentifiers

enum RecipeValue: Codable, Hashable {
    case string(String)
    case integer(Int)
    case flag(Bool)
    case real(Double)
    case data(Data)

    init(any: Any) {
        switch any {
        case let value as String: self = .string(value)
        case let value as Bool: self = .flag(value)
        case let value as Int: self = .integer(value)
        case let value as Double: self = .real(value)
        case let value as Data: self = .data(value)
        case let value as NSNumber:
            if CFGetTypeID(value) == CFBooleanGetTypeID() {
                self = .flag(value.boolValue)
            } else if value.doubleValue == value.doubleValue.rounded() {
                self = .integer(value.intValue)
            } else {
                self = .real(value.doubleValue)
            }
        default:
            self = .string(String(describing: any))
        }
    }

    var any: Any {
        switch self {
        case .string(let value): return value
        case .integer(let value): return value
        case .flag(let value): return value
        case .real(let value): return value
        case .data(let value): return value
        }
    }

    var display: String {
        switch self {
        case .string(let value): return value
        case .integer(let value): return String(value)
        case .flag(let value): return value ? "true" : "false"
        case .real(let value): return String(value)
        case .data(let value): return "<\(value.count) bytes>"
        }
    }
}

struct GestaltRecipe: Codable, Identifiable, Hashable {
    var id: UUID = UUID()
    var name: String
    var note: String = ""
    var author: String = "Swiss Knife"
    var createdAt: Date = Date()
    var values: [String: RecipeValue]

    var isSafe: Bool { !values.keys.contains(where: MGDanger.isCritical) }

    func encoded() -> Data? {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return try? encoder.encode(self)
    }

    static func decode(_ data: Data) -> GestaltRecipe? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try? decoder.decode(GestaltRecipe.self, from: data)
    }

    func qrImage() -> UIImage? {
        guard let data = encoded(),
              let string = String(data: data, encoding: .utf8) else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "L"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        let context = CIContext()
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

enum RecipeCatalog {
    static var curated: [GestaltRecipe] {
        [
            GestaltRecipe(name: "Dynamic Island + AOD", note: "Cosmetic. Safe starter preset.", values: [
                MGKey.island: .integer(1),
                MGKey.AOD: .integer(1),
                MGKey.AOTime: .integer(1)
            ]),
            GestaltRecipe(name: "AOD Vibrancy", note: "Adds AOD vibrancy alongside always-on display.", values: [
                MGKey.AOD: .integer(1),
                MGKey.AOTime: .integer(1),
                MGKey.AODVibrancy: .integer(1)
            ]),
            GestaltRecipe(name: "Charge Limit + Boot Chime", note: "Hardware feature flags.", values: [
                MGKey.chargeLim: .integer(1),
                MGKey.bootChime: .integer(1)
            ]),
            GestaltRecipe(name: "Parallax off", note: "Cosmetic. Writes the literal UIParallaxCapability key.", values: [
                MGKey.parallax: .flag(false)
            ]),
            GestaltRecipe(name: "Internal build", note: "Apple internal flags. Can affect App Store installs.", values: [
                MGKey.intInstall: .integer(1),
                MGKey.intStorage: .integer(1)
            ]),
            GestaltRecipe(name: "US Siri region", note: "Region pair only. Pair with an AI device spoof.", values: [
                MGKey.regionCode: .string("LL"),
                MGKey.regionSysconfig: .string("LL/A")
            ]),
            GestaltRecipe(name: "iPadOS multitasking", note: "Stage Manager flags. High risk on iPhone.", values: [
                MGKey.stageMgr: .integer(1),
                MGKey.ipadosCacheEx[1]: .integer(1),
                MGKey.ipadosCacheEx[2]: .integer(1),
                MGKey.ipadosCacheEx[3]: .integer(1),
                MGKey.ipadosCacheEx[4]: .integer(1),
                MGKey.ipadosCacheEx[5]: .integer(1)
            ]),
            GestaltRecipe(name: "Store Demo Mode", note: "Retail demo behaviour. Experimental, high risk.", values: [
                MGKey.storeDemo: .integer(1)
            ])
        ]
    }

   /// Applies a recipe to MobileGestalt with an automatic snapshot first.
    @discardableResult
    static func apply(_ recipe: GestaltRecipe) -> (Bool, String) {
        _ = SnapshotStore.shared.captureCurrent(named: "Before \(recipe.name)", note: "Automatic before recipe", automatic: true)
        let extra = GestaltStore.shared.cacheExtra
        for (key, value) in recipe.values {
            extra[key] = value.any
        }
        guard let data = try? PropertyListSerialization.data(fromPropertyList: GestaltStore.shared.mgCurrentDict, format: .binary, options: 0) else {
            return (false, "Could not serialize MobileGestalt.")
        }
        guard mgWrite(data) else {
            return (false, "MobileGestalt write failed. Check access in Diagnostics.")
        }
        GestaltStore.shared.objectWillChange.send()
        return (true, "Applied \(recipe.name).")
    }

    /// Merges a recipe into the in-memory editor without writing.
    static func load(_ recipe: GestaltRecipe) {
        let extra = GestaltStore.shared.cacheExtra
        for (key, value) in recipe.values {
            extra[key] = value.any
        }
        GestaltStore.shared.objectWillChange.send()
    }
}

struct GestaltPresetsView: View {
    @State private var imported: [GestaltRecipe] = []
    @State private var showImporter = false
    @State private var showPaste = false
    @State private var pasteText = ""
    @State private var preview: GestaltRecipe?
    @State private var pendingApply: GestaltRecipe?
    @State private var pendingLoad: GestaltRecipe?

    private var allRecipes: [GestaltRecipe] { imported + RecipeCatalog.curated }

    var body: some View {
        List {
            Section {
                ForEach(RecipeCatalog.curated) { recipe in
                    recipeRow(recipe, imported: false)
                }
            } header: {
                HeaderLabel(DGL("Curated", "Готовые"), symbol: "sparkles")
            } footer: {
                Text(DGL("Curated recipes use only keys Swiss Knife already ships. They still write MobileGestalt: keep a snapshot.",
                       "Готовые рецепты используют только ключи, которые уже есть в Swiss Knife. Они всё равно пишут MobileGestalt — держите снапшот под рукой."))
            }

            if !imported.isEmpty {
                Section {
                    ForEach(imported) { recipe in
                        recipeRow(recipe, imported: true)
                    }
                    .onDelete { indexSet in
                        imported.remove(atOffsets: indexSet)
                    }
                } header: {
                    HeaderLabel(DGL("Imported", "Импортированные"), symbol: "square.and.arrow.down")
                }
            }

            Section {
                Button {
                    showImporter = true
                } label: {
                    Label(DGL("Import JSON File", "Импортировать JSON-файл"), systemImage: "doc.badge.plus")
                }
                Button {
                    pasteText = ""
                    showPaste = true
                } label: {
                    Label(DGL("Paste JSON or QR Payload", "Вставить JSON или QR-данные"), systemImage: "doc.on.clipboard")
                }
                Button {
                    if let data = RecipeCatalog.curated.first?.encoded() {
                        let url = swissTemporaryDirectory.appendingPathComponent("SwissKnife-Recipe.json")
                        try? data.write(to: url)
                        presentShareSheet(with: url)
                    }
                } label: {
                    Label(DGL("Export Example", "Экспортировать пример"), systemImage: "square.and.arrow.up")
                }
            } header: {
                HeaderLabel(DGL("Share", "Обмен"), symbol: "qrcode")
            } footer: {
                Text(DGL("A recipe is plain JSON: name, note and a values map of MobileGestalt keys. Share it as a file or a QR code.",
                       "Рецепт — это обычный JSON: название, заметка и карта значений ключей MobileGestalt. Делитесь файлом или QR-кодом."))
            }
        }
        .navigationTitle(DGL("Gestalt Recipes", "Рецепты Gestalt"))
        .navigationBarTitleDisplayMode(.inline)
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json, .data]) { result in
            handleImport(result)
        }
        .alert(DGL("Paste JSON", "Вставить JSON"), isPresented: $showPaste) {
            CompatMultilineTextField("JSON", text: $pasteText)
            Button(DGL("Cancel", "Отмена"), role: .cancel) {}
            Button(DGL("Import", "Импортировать")) {
                if let data = pasteText.data(using: .utf8), let recipe = GestaltRecipe.decode(data) {
                    imported.insert(recipe, at: 0)
                } else {
                    Alertinator.shared.alert(title: DGL("Invalid recipe", "Некорректный рецепт"), body: DGL("The JSON could not be parsed.", "Не удалось разобрать JSON."))
                }
            }
        }
        .alert(DGL("Apply recipe?", "Применить рецепт?"), isPresented: Binding(
            get: { pendingApply != nil },
            set: { if !$0 { pendingApply = nil } }
        )) {
            Button(DGL("Cancel", "Отмена"), role: .cancel) { pendingApply = nil }
            Button(DGL("Apply", "Применить")) {
                guard let recipe = pendingApply else { return }
                pendingApply = nil
                let res = RecipeCatalog.apply(recipe)
                if res.0 {
                    Haptic.shared.play(.soft)
                    Alertinator.shared.alert(title: DGL("Recipe applied", "Рецепт применён"), body: res.1 + "\n\n" + AppMsg.applied,
                                             actionLabel: DGL("Respring", "Респринг"),
                                             action: { DiggerManager.shared.shouldRespring = true })
                } else {
                    Alertinator.shared.alert(title: DGL("Apply failed", "Ошибка применения"), body: res.1)
                }
            }
        } message: {
            if let recipe = pendingApply {
                let critical = recipe.values.keys.filter(MGDanger.isCritical)
                Text(critical.isEmpty
                     ? DGL("\(recipe.values.count) keys will be written.", "Будет записано ключей: \(recipe.values.count).")
                     : DGL("High-risk keys: \(critical.joined(separator: ", ")).", "Ключи высокого риска: \(critical.joined(separator: ", "))."))
            }
        }
        .sheet(item: $preview) { recipe in
            RecipePreviewSheet(recipe: recipe)
        }
    }

    private func recipeRow(_ recipe: GestaltRecipe, imported: Bool) -> some View {
        Button {
            preview = recipe
        } label: {
            HStack(spacing: 10) {
                Image(systemName: recipe.isSafe ? "checkmark.seal" : "exclamationmark.triangle.fill")
                    .foregroundStyle(recipe.isSafe ? .green : .orange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(recipe.name).foregroundStyle(.primary)
                    Text("\(recipe.values.count) " + DGL("keys", "ключа") + (recipe.note.isEmpty ? "" : " · \(recipe.note)"))
                        .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
            }
        }
        .swipeActions(edge: .leading) {
            Button {
                pendingLoad = recipe
            } label: { Label(DGL("Load", "Загрузить"), systemImage: "square.and.arrow.down") }
            .tint(.blue)
        }
        .swipeActions(edge: .trailing) {
            Button {
                pendingApply = recipe
            } label: { Label(DGL("Apply", "Применить"), systemImage: "checkmark.circle") }
            .tint(.green)
        }
        .confirmationDialog(DGL("Load into editor?", "Загрузить в редактор?"), isPresented: Binding(
            get: { pendingLoad?.id == recipe.id },
            set: { if !$0 { pendingLoad = nil } }
        )) {
            Button(DGL("Load", "Загрузить")) {
                RecipeCatalog.load(recipe)
                pendingLoad = nil
                Alertinator.shared.alert(title: DGL("Recipe loaded", "Рецепт загружен"),
                                         body: DGL("Open MobileGestalt and tap Apply to write it.", "Откройте MobileGestalt и нажмите Apply, чтобы записать."))
            }
            Button(DGL("Cancel", "Отмена"), role: .cancel) { pendingLoad = nil }
        }
    }

    private func handleImport(_ result: Result<URL, Error>) {
        guard case .success(let url) = result else { return }
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url), let recipe = GestaltRecipe.decode(data) else {
            Alertinator.shared.alert(title: DGL("Invalid recipe", "Некорректный рецепт"), body: DGL("The file is not a Swiss Knife recipe.", "Файл не является рецептом Swiss Knife."))
            return
        }
        imported.insert(recipe, at: 0)
    }
}

struct RecipePreviewSheet: View {
    let recipe: GestaltRecipe
    @Environment(\.dismiss) private var dismiss
    @State private var showQR = false

    var body: some View {
        CompatNavigationStack {
            List {
                Section {
                    CompatLabeledContent(DGL("Name", "Название"), value: recipe.name)
                    if !recipe.note.isEmpty {
                        CompatLabeledContent(DGL("Note", "Заметка"), value: recipe.note)
                    }
                    CompatLabeledContent(DGL("Author", "Автор"), value: recipe.author)
                }
                Section {
                    ForEach(recipe.values.keys.sorted(), id: \.self) { key in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                Text(key).font(.caption.monospaced()).lineLimit(1).truncationMode(.middle)
                                if MGDanger.isCritical(key) {
                                    Image(systemName: "exclamationmark.triangle.fill").font(.caption2).foregroundStyle(.orange)
                                }
                            }
                            Text(recipe.values[key]?.display ?? "")
                                .font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                } header: {
                    HeaderLabel(DGL("Values", "Значения"), symbol: "list.bullet.rectangle")
                }
                Section {
                    Button {
                        if let data = recipe.encoded() {
                            let url = swissTemporaryDirectory.appendingPathComponent("SwissKnife-\(recipe.name.replacingOccurrences(of: " ", with: "-")).json")
                            try? data.write(to: url)
                            presentShareSheet(with: url)
                        }
                    } label: {
                        Label(DGL("Share JSON", "Поделиться JSON"), systemImage: "square.and.arrow.up")
                    }
                    Button {
                        showQR = true
                    } label: {
                        Label(DGL("Show QR Code", "Показать QR-код"), systemImage: "qrcode")
                    }
                }
            }
            .navigationTitle(recipe.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(DGL("Close", "Закрыть")) { dismiss() }
                }
            }
            .sheet(isPresented: $showQR) {
                VStack(spacing: 16) {
                    if let image = recipe.qrImage() {
                        Image(uiImage: image)
                            .interpolation(.none)
                            .resizable()
                            .scaledToFit()
                            .padding()
                    } else {
                        Text(DGL("Recipe is too large for a QR code.", "Рецепт слишком большой для QR-кода."))
                    }
                    Text(DGL("Scan to import in Swiss Knife.", "Отсканируйте, чтобы импортировать в Swiss Knife."))
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(DGL("Close", "Закрыть")) { showQR = false }
                }
                .padding()
                .applyDiggerSheetDetents()
            }
        }
    }
}
