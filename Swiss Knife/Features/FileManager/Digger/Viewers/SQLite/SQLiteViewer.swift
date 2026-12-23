//
//  SQLiteViewer.swift
//  Digger
//
//  Table browser and editor for SQLite databases (.db, .sqlite, .sqlite3, ...)
//  opened from the File Browser. Works with ordinary rowid tables, WITHOUT
//  ROWID tables (via their primary key) and read-only views.
//

import SwiftUI

// MARK: - Database browser

struct SQLiteViewer: View {
    @Environment(\.dismiss) var dismiss

    let fileURL: URL

    @State private var database: SQLiteDatabase?
    @State private var tables: [SQLiteTableInfo] = []
    @State private var isLoading = true
    @State private var loadError: String?
    @State private var showConsole = false
    @State private var didLoad = false

    init(_ fileURL: URL) {
        self.fileURL = fileURL
    }

    var body: some View {
        CompatNavigationStack {
            Group {
                if isLoading {
                    VStack(spacing: 10) {
                        ProgressView()
                        Text("Opening database...")
                            .foregroundStyle(.secondary)
                    }
                } else if let loadError {
                    CompatContentUnavailableView("Could Not Open Database", systemImage: "cylinder.split.1x2", description: Text(loadError))
                } else if tables.isEmpty {
                    CompatContentUnavailableView("No Tables", systemImage: "tablecells", description: Text("This database does not contain any user tables or views."))
                } else {
                    List {
                        Section {
                            ForEach(tables) { table in
                                NavigationLink {
                                    SQLiteTablePage(database: database!, table: table.name)
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: table.isView ? "eye" : "tablecells")
                                            .frame(width: 22)
                                            .foregroundStyle(.secondary)
                                        Text(table.name)
                                            .lineLimit(1)
                                        Spacer()
                                        Text(table.isView ? "View" : "Table")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                            }
                        } header: {
                            HeaderLabel("Tables & Views", symbol: "tablecells")
                        }

                        Section {
                            NavigationLink {
                                SQLiteSchemaPage(database: database!)
                            } label: {
                                Label("Schema & Structure", systemImage: "list.bullet.rectangle")
                            }
                            Button {
                                let url = fileURL
                                DispatchQueue.global(qos: .userInitiated).async {
                                    let db = SQLiteDatabase(url: url, readOnly: true)
                                    let text = db?.sqlDump() ?? ""
                                    DispatchQueue.main.async {
                                        shareText(text, name: url.deletingPathExtension().lastPathComponent + ".sql")
                                    }
                                }
                            } label: {
                                Label("Export SQL Dump", systemImage: "doc.badge.arrow.up")
                            }
                            Button {
                                let url = fileURL
                                DispatchQueue.global(qos: .userInitiated).async {
                                    let db = SQLiteDatabase(url: url, readOnly: true)
                                    let result = db?.integrityCheck() ?? ("Not available", false)
                                    DispatchQueue.main.async {
                                        Alertinator.shared.alert(
                                            title: result.1 ? "Integrity OK" : "Integrity problems",
                                            body: result.0.isEmpty ? "No output." : result.0
                                        )
                                    }
                                }
                            } label: {
                                Label("Run integrity_check", systemImage: "checkmark.shield")
                            }
                        } header: {
                            HeaderLabel("Tools", symbol: "wrench.and.screwdriver")
                        } footer: {
                            Text("The SQL dump contains the schema and INSERT statements for every table. It can be re-imported with the console.")
                        }
                    }
                }
            }
            .navigationTitle(fileURL.lastPathComponent)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Menu {
                        Button {
                            if let url = makeTemp(fileURL) {
                                presentShareSheet(with: url)
                            }
                        } label: {
                            Label("Share", systemImage: "square.and.arrow.up")
                        }
                        Button {
                            showConsole = true
                        } label: {
                            Label("SQL Console", systemImage: "terminal")
                        }
                        .disabled(database == nil)
                    } label: {
                        Label("Menu", systemImage: "ellipsis")
                            .labelStyle(.iconOnly)
                    }
                }

                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        ToolbarLabel("Close", symbol: "xmark")
                    }
                }
            }
            .sheet(isPresented: $showConsole) {
                if let database {
                    SQLiteConsoleView(database: database) {
                        load(force: true)
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .task {
            load()
        }
    }

    private func load(force: Bool = false) {
        guard !didLoad || force else { return }
        didLoad = true

        if !force {
            isLoading = true
        }
        loadError = nil

        DispatchQueue.global(qos: .userInitiated).async {
            if !fm.isReadableFile(atPath: fileURL.path) {
                _ = Hotd0g.shared.ensureAccess(to: fileURL.path)
                if !fm.isReadableFile(atPath: fileURL.path) {
                    _ = wq.grantAccess(path: fileURL.path)
                }
            }

            let writable = fm.isWritableFile(atPath: fileURL.path)
            let opened = SQLiteDatabase(url: fileURL, readOnly: !writable)
            let list = opened?.tables() ?? []

            DispatchQueue.main.async {
                if let opened {
                    database = opened
                    tables = list
                } else {
                    loadError = "The file is not a valid SQLite database, or Swiss Knife does not have permission to read it."
                }
                isLoading = false
            }
        }
    }
}

// MARK: - Table page

struct SQLiteTablePage: View {
    let database: SQLiteDatabase
    let table: String

    @State private var result = SQLiteRowsResult()
    @State private var isLoading = true
    @State private var selection: SQLiteCellSelection?
    @State private var showAddRow = false
    @State private var showConsole = false

    private let cellWidth: CGFloat = 180

    var body: some View {
        Group {
            if isLoading {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("Loading rows...")
                        .foregroundStyle(.secondary)
                }
            } else if let error = result.error {
                ScrollView {
                    Text(error)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
            } else {
                grid
            }
        }
        .navigationTitle(table)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Menu {
                    Button {
                        load()
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }

                    if database.isWritable {
                        Button {
                            showAddRow = true
                        } label: {
                            Label("Add Row", systemImage: "plus")
                        }
                    }

                    Button {
                        showConsole = true
                    } label: {
                        Label("SQL Console", systemImage: "terminal")
                    }

                    Button {
                        let name = table
                        DispatchQueue.global(qos: .userInitiated).async {
                            let csv = database.csv(table: name)
                            DispatchQueue.main.async {
                                shareText(csv, name: name + ".csv")
                            }
                        }
                    } label: {
                        Label("Export Table as CSV", systemImage: "tablecells.badge.ellipsis")
                    }
                } label: {
                    Label("Actions", systemImage: "ellipsis")
                }
            }
        }
        .task {
            load()
        }
        .sheet(item: $selection) { selection in
            SQLiteCellEditor(
                database: database,
                table: table,
                column: selection.column,
                value: selection.value,
                key: selection.key
            ) {
                load()
            }
        }
        .sheet(isPresented: $showAddRow) {
            SQLiteAddRowView(database: database, table: table, columns: result.columns) {
                load()
            }
        }
        .sheet(isPresented: $showConsole) {
            SQLiteConsoleView(database: database) {
                load()
            }
        }
    }

    private var grid: some View {
        ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    ForEach(Array(result.rows.enumerated()), id: \.element.id) { index, row in
                        HStack(spacing: 0) {
                            Text(rowNumber(for: row, index: index))
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(.tertiary)
                                .lineLimit(1)
                                .frame(width: 56, height: 40, alignment: .trailing)
                                .padding(.trailing, 6)
                                .background(Color.primary.opacity(0.02))

                            ForEach(result.columns.indices, id: \.self) { columnIndex in
                                let value: SQLiteValue = columnIndex < row.values.count ? row.values[columnIndex] : .null
                                cell(value: value, column: result.columns[columnIndex], row: row)
                            }
                        }
                        .background(index.isMultiple(of: 2) ? Color.clear : Color.primary.opacity(0.028))
                        .contextMenu {
                            if database.isWritable, let key = row.key {
                                Button(role: .destructive) {
                                    confirmDelete(key: key)
                                } label: {
                                    Label("Delete Row", systemImage: "trash")
                                }
                            }
                        }
                    }
                } header: {
                    HStack(spacing: 0) {
                        Text("#")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 56, height: 44, alignment: .trailing)
                            .padding(.trailing, 6)
                            .background(Color(.secondarySystemGroupedBackground))

                        ForEach(result.columns) { column in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(column.name)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Text(column.type.isEmpty ? "ANY" : column.type)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                            }
                            .frame(width: cellWidth, height: 44, alignment: .leading)
                            .padding(.horizontal, 8)
                            .background(Color(.secondarySystemGroupedBackground))
                            .overlay(alignment: .trailing) {
                                Divider()
                            }
                        }
                    }
                    .background(Color(.secondarySystemGroupedBackground))
                }
            }
        }
        .background(Color(.systemBackground))
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 6) {
                Text("\(result.rows.count)\(result.truncated ? "+" : "") row\(result.rows.count == 1 ? "" : "s")")
                if database.isWritable && result.supportsEditing {
                    Text("· tap a cell to edit")
                }
                if result.truncated {
                    Text("· first page")
                }
            }
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity)
            .background(.bar)
        }
    }

    private func rowNumber(for row: SQLiteRow, index: Int) -> String {
        if case .rowid(_, let value) = row.key {
            return String(value)
        }
        return String(index + 1)
    }

    private func cell(value: SQLiteValue, column: SQLiteColumn, row: SQLiteRow) -> some View {
        Button {
            if database.isWritable, let key = row.key {
                selection = SQLiteCellSelection(column: column, value: value, key: key)
            }
        } label: {
            Text(value.display)
                .font(.system(size: 12, design: .monospaced))
                .foregroundStyle(value.isNull ? .secondary : .primary)
                .lineLimit(1)
                .frame(width: cellWidth, height: 40, alignment: .leading)
                .padding(.horizontal, 8)
                .contentShape(Rectangle())
                .overlay(alignment: .trailing) {
                    Divider()
                }
        }
        .buttonStyle(.plain)
    }

    private func load() {
        isLoading = true
        let database = database
        let table = table

        DispatchQueue.global(qos: .userInitiated).async {
            let next = database.fetchRows(table: table)
            DispatchQueue.main.async {
                result = next
                isLoading = false
            }
        }
    }

    private func confirmDelete(key: SQLiteRowKey) {
        Alertinator.shared.alert(
            title: "Delete row?",
            body: "This removes the row from \(table). This cannot be undone.",
            actionLabel: "Delete"
        ) {
            let res = database.deleteRow(table: table, key: key)
            if res.0 {
                Haptic.shared.play(.soft)
                load()
            } else {
                Alertinator.shared.alert(title: "Failed to delete row!", body: res.1)
            }
        }
    }
}

private struct SQLiteCellSelection: Identifiable {
    let id = UUID()
    let column: SQLiteColumn
    let value: SQLiteValue
    let key: SQLiteRowKey
}

// MARK: - Cell editor

struct SQLiteCellEditor: View {
    @Environment(\.dismiss) var dismiss

    let database: SQLiteDatabase
    let table: String
    let column: SQLiteColumn
    let value: SQLiteValue
    let key: SQLiteRowKey

    var onSaved: () -> Void

    @State private var text = ""
    @State private var isNull = false
    @State private var error: String?
    @State private var didInit = false

    var body: some View {
        CompatNavigationStack {
            Form {
                Section {
                    Text(column.name)
                        .font(.headline)
                    Text("\(column.type.isEmpty ? "ANY" : column.type)\(column.notNull ? " · NOT NULL" : "")")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Toggle("NULL", isOn: $isNull)
                } header: {
                    HeaderLabel("Column", symbol: "tablecells")
                }

                if !isNull {
                    Section {
                        if column.kind == .text {
                            TextEditor(text: $text)
                                .font(.system(.body, design: .monospaced))
                                .frame(minHeight: 120)
                        } else if column.kind == .blob {
                            TextEditor(text: $text)
                                .font(.system(.body, design: .monospaced))
                                .frame(minHeight: 120)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        } else {
                            TextField(valuePlaceholder, text: $text)
                                .font(.system(.body, design: .monospaced))
                                .keyboardType(.numbersAndPunctuation)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                    } header: {
                        HeaderLabel(column.kind == .blob ? "Base64 Value" : "Value", symbol: "character.cursor.ibeam")
                    }
                }

                if let error {
                    Section {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Edit Cell")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        ToolbarLabel("Cancel", symbol: "xmark")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(role: .adaptiveConfirm) {
                        save()
                    } label: {
                        ToolbarLabel("Save", symbol: "checkmark")
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear {
            guard !didInit else { return }
            didInit = true
            isNull = value.isNull
            text = value.textValue
        }
    }

    private var valuePlaceholder: String {
        switch column.kind {
        case .integer: return "0"
        case .real: return "0.0"
        case .blob: return "Base64"
        case .text: return "Value"
        }
    }

    private func save() {
        let newValue: SQLiteValue
        if isNull {
            newValue = .null
        } else {
            switch column.kind {
            case .integer:
                guard let number = Int64(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                    error = "Enter a whole number."
                    return
                }
                newValue = .integer(number)
            case .real:
                guard let number = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                    error = "Enter a number."
                    return
                }
                newValue = .real(number)
            case .blob:
                guard let data = Data(base64Encoded: text, options: [.ignoreUnknownCharacters]) else {
                    error = "The value is not valid Base64."
                    return
                }
                newValue = .blob(data)
            case .text:
                newValue = .text(text)
            }
        }

        let res = database.updateCell(table: table, column: column.name, value: newValue, key: key)
        if res.0 {
            Haptic.shared.play(.soft)
            onSaved()
            dismiss()
        } else {
            error = res.1
        }
    }
}

// MARK: - Add row

struct SQLiteAddRowView: View {
    @Environment(\.dismiss) var dismiss

    let database: SQLiteDatabase
    let table: String
    let columns: [SQLiteColumn]

    var onSaved: () -> Void

    @State private var texts: [Int: String] = [:]
    @State private var nulls: [Int: Bool] = [:]
    @State private var error: String?

    var body: some View {
        CompatNavigationStack {
            Form {
                ForEach(Array(columns.enumerated()), id: \.offset) { index, column in
                    Section {
                        HStack {
                            Text(column.name)
                                .fontWeight(.semibold)
                            Spacer()
                            if column.notNull {
                                Text("NOT NULL")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                        }

                        Toggle("NULL", isOn: nullBinding(index))

                        if !(nulls[index] ?? true) {
                            if column.kind == .blob {
                                TextEditor(text: textBinding(index))
                                    .font(.system(.body, design: .monospaced))
                                    .frame(minHeight: 80)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            } else {
                                TextField(column.type.isEmpty ? "Value" : column.type, text: textBinding(index))
                                    .font(.system(.body, design: .monospaced))
                                    .keyboardType(column.kind == .text ? .default : .numbersAndPunctuation)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                            }
                        }
                    } header: {
                        Text(column.type.isEmpty ? "Column" : column.type)
                    }
                }

                if let error {
                    Section {
                        Text(error)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }
                }
            }
            .navigationTitle("Add Row")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        dismiss()
                    } label: {
                        ToolbarLabel("Cancel", symbol: "xmark")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button(role: .adaptiveConfirm) {
                        save()
                    } label: {
                        ToolbarLabel("Add", symbol: "checkmark")
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
        .onAppear {
            if nulls.isEmpty {
                for index in columns.indices {
                    nulls[index] = true
                }
            }
        }
    }

    private func nullBinding(_ index: Int) -> Binding<Bool> {
        Binding(
            get: { nulls[index] ?? true },
            set: { nulls[index] = $0 }
        )
    }

    private func textBinding(_ index: Int) -> Binding<String> {
        Binding(
            get: { texts[index] ?? "" },
            set: { texts[index] = $0 }
        )
    }

    private func save() {
        var values: [(String, SQLiteValue)] = []

        for (index, column) in columns.enumerated() {
            let isNull = nulls[index] ?? true
            let text = texts[index] ?? ""

            if column.isAutoIncrementPrimaryKey && isNull && text.isEmpty {
                continue
            }

            if isNull {
                if column.defaultValue != nil {
                    // Let SQLite apply the column default instead of forcing NULL.
                    continue
                }
                values.append((column.name, .null))
                continue
            }

            switch column.kind {
            case .integer:
                guard let number = Int64(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                    error = "\(column.name): enter a whole number."
                    return
                }
                values.append((column.name, .integer(number)))
            case .real:
                guard let number = Double(text.trimmingCharacters(in: .whitespacesAndNewlines)) else {
                    error = "\(column.name): enter a number."
                    return
                }
                values.append((column.name, .real(number)))
            case .blob:
                guard let data = Data(base64Encoded: text, options: [.ignoreUnknownCharacters]) else {
                    error = "\(column.name): the value is not valid Base64."
                    return
                }
                values.append((column.name, .blob(data)))
            case .text:
                values.append((column.name, .text(text)))
            }
        }

        let res = database.insertRow(table: table, values: values)
        if res.0 {
            Haptic.shared.play(.soft)
            onSaved()
            dismiss()
        } else {
            error = res.1
        }
    }
}

// MARK: - SQL console

struct SQLiteConsoleView: View {
    @Environment(\.dismiss) var dismiss

    let database: SQLiteDatabase
    var onChanged: () -> Void

    @State private var sql = ""
    @State private var output = ""
    @State private var isError = false

    var body: some View {
        CompatNavigationStack {
            VStack(spacing: 0) {
                TextEditor(text: $sql)
                    .font(.system(.body, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .frame(minHeight: 140, maxHeight: 220)
                    .padding(8)
                    .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 12))
                    .padding([.horizontal, .top])

                HStack {
                    Text(database.isReadOnly ? "Read-only database" : "Writes are enabled")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button {
                        run()
                    } label: {
                        Label("Run", systemImage: "play.fill")
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(sql.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                .padding(12)

                Divider()

                ScrollView {
                    Text(output.isEmpty ? "Output appears here." : output)
                        .font(.system(size: 11, design: .monospaced))
                        .foregroundStyle(isError ? .red : .primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(12)
                }
            }
            .navigationTitle("SQL Console")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button {
                        sql = ""
                        output = ""
                    } label: {
                        ToolbarLabel("Clear", symbol: "trash")
                    }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button {
                        dismiss()
                    } label: {
                        ToolbarLabel("Close", symbol: "xmark")
                    }
                }
            }
        }
        .navigationViewStyle(.stack)
    }

    private func run() {
        let res = database.run(sql)
        output = res.1 ? res.0 : "Error: \(res.0)"
        isError = !res.1
        if res.1 {
            onChanged()
        }
    }
}

// MARK: - Schema page (F6)

struct SQLiteSchemaPage: View {
    let database: SQLiteDatabase

    @State private var objects: [SQLiteDatabase.SQLiteSchemaObject] = []
    @State private var search = ""
    @State private var selected: SQLiteDatabase.SQLiteSchemaObject?

    private var filtered: [SQLiteDatabase.SQLiteSchemaObject] {
        guard !search.isEmpty else { return objects }
        return objects.filter {
            $0.name.localizedCaseInsensitiveContains(search) || $0.type.localizedCaseInsensitiveContains(search)
        }
    }

    var body: some View {
        List {
            if filtered.isEmpty {
                CompatContentUnavailableView("No schema objects", systemImage: "list.bullet.rectangle")
                    .listRowBackground(Color.clear)
            }
            ForEach(filtered) { object in
                Button {
                    selected = object
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: symbol(for: object.type))
                            .foregroundStyle(color(for: object.type))
                            .frame(width: 22)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(object.name).foregroundStyle(.primary).lineLimit(1)
                            Text(object.type.uppercased())
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if !object.sql.isEmpty {
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
        .searchable(text: $search, prompt: "Filter schema")
        .navigationTitle("Schema")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            objects = database.schemaObjects()
        }
        .sheet(item: $selected) { object in
            CompatNavigationStack {
                ScrollView {
                    Text(object.sql.isEmpty ? "(no DDL)" : object.sql)
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                }
                .navigationTitle(object.name)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .navigationBarLeading) {
                        Button {
                            UIPasteboard.general.string = object.sql
                        } label: {
                            Image(systemName: "doc.on.doc")
                        }
                    }
                    ToolbarItem(placement: .navigationBarTrailing) {
                        Button {
                            shareText(object.sql, name: object.name + ".sql")
                        } label: {
                            Image(systemName: "square.and.arrow.up")
                        }
                    }
                }
            }
        }
    }

    private func symbol(for type: String) -> String {
        switch type {
        case "table": return "tablecells"
        case "view": return "eye"
        case "index": return "list.number"
        case "trigger": return "bolt"
        default: return "square.dashed"
        }
    }

    private func color(for type: String) -> Color {
        switch type {
        case "table": return .accentColor
        case "view": return .purple
        case "index": return .orange
        case "trigger": return .pink
        default: return .secondary
        }
    }
}
