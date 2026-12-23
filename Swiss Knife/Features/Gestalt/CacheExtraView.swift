//
//  CacheExtraView.swift
//  Digger
//
//  Full CacheExtra browser/editor. Ported from Gester's CacheExtraEditVC
//  (MIT, sasobhabha) and rewritten for SwiftUI.
//

import SwiftUI
import Combine
import CoreFoundation

private enum MGCacheType: String, CaseIterable, Identifiable {
    case string = "String"
    case integer = "Integer"
    case boolean = "Boolean"
    case data = "Data"

    var id: String { rawValue }
}

private struct MGCacheEdit: Identifiable {
    let id = UUID()
    let key: String
    let isNew: Bool
    let value: Any?
    let isCollection: Bool
}

struct CacheExtraView: View {
    @ObservedObject private var store = GestaltStore.shared

    @State private var keys: [String] = []
    @State private var query = ""
    @State private var edit: MGCacheEdit?

    private var filteredKeys: [String] {
        guard !query.isEmpty else { return keys }
        return keys.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        List {
            Section {
                ForEach(filteredKeys, id: \.self) { key in
                    Button {
                        edit = MGCacheEdit(
                            key: key,
                            isNew: false,
                            value: store.cacheExtra[key],
                            isCollection: Self.isCollection(store.cacheExtra[key])
                        )
                    } label: {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(key)
                                    .font(.system(size: 12, design: .monospaced))
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Text(Self.summary(store.cacheExtra[key]))
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                            }
                            Spacer(minLength: 4)
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .buttonStyle(.plain)
                }
                .onDelete { indexSet in
                    for index in indexSet {
                        guard index < filteredKeys.count else { continue }
                        store.cacheExtra.removeObject(forKey: filteredKeys[index])
                    }
                    store.objectWillChange.send()
                    reload()
                }
            } footer: {
                Text(MGMsg.cacheExtra)
            }
        }
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search CacheExtra keys")
        .navigationTitle("CacheExtra")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    edit = MGCacheEdit(key: "", isNew: true, value: "", isCollection: false)
                } label: {
                    Image(systemName: "plus")
                }
            }
        }
        .sheet(item: $edit) { item in
            CacheExtraEditorSheet(item: item) { key, value in
                store.cacheExtra[key] = value
                store.objectWillChange.send()
                reload()
            } onDelete: { key in
                store.cacheExtra.removeObject(forKey: key)
                store.objectWillChange.send()
                reload()
            }
        }
        .onAppear(perform: reload)
    }

    private func reload() {
        let all = store.cacheExtra.allKeys.compactMap { $0 as? String }
        keys = all.sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private static func isCollection(_ value: Any?) -> Bool {
        value is NSArray || value is NSDictionary
    }

    private static func summary(_ value: Any?) -> String {
        guard let value else { return "nil" }
        if let string = value as? String { return string }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return number.boolValue ? "true" : "false"
            }
            return number.stringValue
        }
        if let data = value as? Data { return "<\(data.count) bytes>" }
        if let array = value as? NSArray { return "Array (\(array.count) items)" }
        if let dictionary = value as? NSDictionary { return "Dictionary (\(dictionary.count) keys)" }
        return String(describing: value)
    }
}

private struct CacheExtraEditorSheet: View {
    let item: MGCacheEdit
    var onSave: (String, Any) -> Void
    var onDelete: ((String) -> Void)?

    @Environment(\.dismiss) private var dismiss
    @State private var key: String
    @State private var type: MGCacheType
    @State private var text: String
    @State private var boolValue: Bool
    @State private var isCollection: Bool

    init(item: MGCacheEdit,
         onSave: @escaping (String, Any) -> Void,
         onDelete: ((String) -> Void)? = nil) {
        self.item = item
        self.onSave = onSave
        self.onDelete = onDelete
        let initialType = Self.type(of: item.value)
        _key = State(initialValue: item.key)
        _type = State(initialValue: initialType)
        _text = State(initialValue: Self.text(for: item.value, type: initialType))
        _boolValue = State(initialValue: (item.value as? NSNumber)?.boolValue ?? false)
        _isCollection = State(initialValue: item.isCollection)
    }

    var body: some View {
        CompatNavigationStack {
            Form {
                Section("Key") {
                    TextField("CacheExtra key", text: $key)
                        .font(.system(.footnote, design: .monospaced))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(!item.isNew)
                        .foregroundStyle(item.isNew ? Color.primary : Color.secondary)
                }

                Section("Value") {
                    if isCollection {
                        Text("Collections are read-only here. Use Delete or a plist editor.")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        Picker("Type", selection: $type) {
                            ForEach(MGCacheType.allCases) { option in
                                Text(option.rawValue).tag(option)
                            }
                        }
                        .compatibleOnChange(of: type) { _, newType in
                            if newType == .boolean {
                                boolValue = Self.parseBool(text) ?? false
                            } else if newType == .data {
                                text = Data(text.utf8).base64EncodedString()
                            }
                        }

                        if type == .boolean {
                            Picker("Boolean", selection: $boolValue) {
                                Text("true").tag(true)
                                Text("false").tag(false)
                            }
                        } else {
                            TextField(placeholder, text: $text)
                                .font(.system(.footnote, design: .monospaced))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    }
                }

                if !item.isNew && !isCollection {
                    Section {
                        Button("Delete Key", role: .destructive) {
                            onDelete?(item.key)
                            dismiss()
                        }
                    }
                }
            }
            .navigationTitle(item.isNew ? "Add Field" : "Edit Field")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                }
            }
        }
        .applyDiggerSheetDetents()
    }

    private var placeholder: String {
        switch type {
        case .string: return "String value"
        case .integer: return "123 / -1 / 0x10"
        case .boolean: return "true / false"
        case .data: return "Base64 data"
        }
    }

    private func save() {
        let trimmedKey = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedKey.isEmpty else {
            Alertinator.shared.alert(title: "Invalid key", body: "Key must not be empty.")
            return
        }

        let value: Any
        switch type {
        case .string:
            value = text
        case .integer:
            guard let integer = Self.parseInteger(text) else {
                Alertinator.shared.alert(title: "Invalid integer", body: "Enter a decimal or 0x-prefixed integer.")
                return
            }
            value = NSNumber(value: integer)
        case .boolean:
            value = boolValue
        case .data:
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let data = Data(base64Encoded: trimmed) else {
                Alertinator.shared.alert(title: "Invalid base64", body: "Enter valid base64 data.")
                return
            }
            value = data
        }

        onSave(trimmedKey, value)
        dismiss()
    }

    private static func type(of value: Any?) -> MGCacheType {
        guard let value else { return .string }
        if value is String { return .string }
        if let number = value as? NSNumber {
            return CFGetTypeID(number) == CFBooleanGetTypeID() ? .boolean : .integer
        }
        if value is Data { return .data }
        return .string
    }

    private static func text(for value: Any?, type: MGCacheType) -> String {
        guard let value else { return "" }
        switch type {
        case .string:
            return value as? String ?? String(describing: value)
        case .integer:
            return (value as? NSNumber)?.stringValue ?? ""
        case .boolean:
            return ((value as? NSNumber)?.boolValue ?? false) ? "true" : "false"
        case .data:
            return (value as? Data)?.base64EncodedString() ?? ""
        }
    }

    private static func parseInteger(_ text: String) -> Int64? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("0x") {
            return Int64(trimmed.dropFirst(2), radix: 16)
        }
        if trimmed.lowercased().hasPrefix("-0x") {
            guard let magnitude = Int64(trimmed.dropFirst(3), radix: 16) else { return nil }
            return -magnitude
        }
        return Int64(trimmed)
    }

    private static func parseBool(_ text: String) -> Bool? {
        switch text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "true", "1", "yes": return true
        case "false", "0", "no": return false
        default: return nil
        }
    }
}
