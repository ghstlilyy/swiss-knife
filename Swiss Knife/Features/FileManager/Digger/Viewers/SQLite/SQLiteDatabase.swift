//
//  SQLiteDatabase.swift
//  Digger
//
//  Small, dependency-free SQLite wrapper used by the File Browser database
//  editor. It only depends on the system libsqlite3 (module SQLite3).
//

import Foundation
import SQLite3

private let sqliteTransient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

enum SQLiteValue: Equatable {
    case null
    case integer(Int64)
    case real(Double)
    case text(String)
    case blob(Data)

    var display: String {
        switch self {
        case .null:
            return "NULL"
        case .integer(let value):
            return String(value)
        case .real(let value):
            return String(value)
        case .text(let value):
            return value.replacingOccurrences(of: "\n", with: " ")
        case .blob(let data):
            return "BLOB \(data.count) B"
        }
    }

    var isNull: Bool {
        if case .null = self { return true }
        return false
    }

    var textValue: String {
        switch self {
        case .null: return ""
        case .integer(let value): return String(value)
        case .real(let value): return String(value)
        case .text(let value): return value
        case .blob(let data): return data.base64EncodedString()
        }
    }
}

enum SQLiteValueKind {
    case text, integer, real, blob
}

struct SQLiteColumn: Identifiable, Hashable {
    var id: Int { cid }

    let cid: Int
    let name: String
    let type: String
    let notNull: Bool
    let defaultValue: String?
    let pk: Int

    var kind: SQLiteValueKind {
        let upper = type.uppercased()
        if upper.contains("INT") { return .integer }
        if upper.contains("REAL") || upper.contains("FLOA") || upper.contains("DOUB") { return .real }
        if upper.contains("BLOB") { return .blob }
        return .text
    }

    /// INTEGER PRIMARY KEY is an alias for rowid, so an empty value means
    /// "let SQLite allocate one".
    var isAutoIncrementPrimaryKey: Bool {
        pk > 0 && type.uppercased().contains("INT")
    }
}

struct SQLiteTableInfo: Identifiable, Hashable {
    var id: String { name }

    let name: String
    let type: String

    var isView: Bool { type.lowercased() == "view" }
}

enum SQLiteRowKey {
    /// `column` is the hidden rowid spelling that is not shadowed by a real
    /// column (rowid, _rowid_ or oid).
    case rowid(column: String, value: Int64)
    case primaryKey([(String, SQLiteValue)])
}

struct SQLiteRow: Identifiable {
    let id = UUID()
    let key: SQLiteRowKey?
    let values: [SQLiteValue]
}

struct SQLiteRowsResult {
    var columns: [SQLiteColumn] = []
    var rows: [SQLiteRow] = []
    var error: String?
    var supportsEditing = false
    var truncated = false
}

final class SQLiteDatabase {
    private var handle: OpaquePointer?
    private(set) var lastError = ""

    let url: URL
    let isReadOnly: Bool

    init?(url: URL, readOnly: Bool) {
        self.url = url
        self.isReadOnly = readOnly

        let flags = readOnly ? SQLITE_OPEN_READONLY : SQLITE_OPEN_READWRITE
        let rc = sqlite3_open_v2(url.path, &handle, flags | SQLITE_OPEN_FULLMUTEX, nil)
        guard rc == SQLITE_OK, handle != nil else {
            lastError = handle.map { String(cString: sqlite3_errmsg($0)) } ?? "Could not open database."
            if handle != nil {
                sqlite3_close(handle)
                handle = nil
            }
            return nil
        }

        sqlite3_busy_timeout(handle, 2500)
        if readOnly {
            _ = exec("PRAGMA query_only = ON;")
        }
    }

    deinit {
        if handle != nil {
            sqlite3_close(handle)
            handle = nil
        }
    }

    var isWritable: Bool { !isReadOnly }

    // MARK: - Schema

    func tables() -> [SQLiteTableInfo] {
        let sql = "SELECT name, type FROM sqlite_master WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite_%' ORDER BY name COLLATE NOCASE"
        guard let stmt = prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }

        var result: [SQLiteTableInfo] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let namePtr = sqlite3_column_text(stmt, 0) else { continue }
            let name = String(cString: namePtr)
            let type = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? "table"
            result.append(SQLiteTableInfo(name: name, type: type))
        }
        return result
    }

    func columns(table: String) -> [SQLiteColumn] {
        let sql = "PRAGMA table_info(\(quote(table)))"
        guard let stmt = prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }

        var result: [SQLiteColumn] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let cid = Int(sqlite3_column_int(stmt, 0))
            let name = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? "column"
            let type = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            let notNull = sqlite3_column_int(stmt, 3) != 0
            let defaultValue = sqlite3_column_text(stmt, 4).map { String(cString: $0) }
            let pk = Int(sqlite3_column_int(stmt, 5))
            result.append(SQLiteColumn(cid: cid, name: name, type: type, notNull: notNull, defaultValue: defaultValue, pk: pk))
        }
        return result
    }

    // MARK: - Rows

    func fetchRows(table: String, limit: Int = 200, offset: Int = 0) -> SQLiteRowsResult {
        var result = SQLiteRowsResult()
        let cols = columns(table: table)
        result.columns = cols
        guard !cols.isEmpty else {
            result.error = lastError.isEmpty ? "This object has no columns." : lastError
            return result
        }

        let shadowed = Set(cols.map { $0.name.lowercased() })
        let rowidName = ["rowid", "_rowid_", "oid"].first { !shadowed.contains($0) }
        let selectList = cols.map { quote($0.name) }.joined(separator: ", ")

        var stmt: OpaquePointer?
        var hasRowID = false

        if let rowidName {
            let sql = "SELECT \(quote(rowidName)) AS \"__digger_rowid__\", \(selectList) FROM \(quote(table)) LIMIT ? OFFSET ?"
            if sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK {
                hasRowID = true
            } else {
                if stmt != nil { sqlite3_finalize(stmt) }
                stmt = nil
            }
        }

        if stmt == nil {
            let sql = "SELECT \(selectList) FROM \(quote(table)) LIMIT ? OFFSET ?"
            guard sqlite3_prepare_v2(handle, sql, -1, &stmt, nil) == SQLITE_OK else {
                result.error = errorMessage()
                return result
            }
        }

        guard let stmt else {
            result.error = errorMessage()
            return result
        }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_int(stmt, 1, Int32(max(1, limit + 1)))
        sqlite3_bind_int(stmt, 2, Int32(max(0, offset)))

        let pkColumns = cols.filter { $0.pk > 0 }.sorted { $0.pk < $1.pk }
        var columnIndex: [String: Int] = [:]
        for (index, column) in cols.enumerated() where columnIndex[column.name] == nil {
            columnIndex[column.name] = index
        }

        var stepResult: Int32 = SQLITE_OK
        while true {
            stepResult = sqlite3_step(stmt)
            guard stepResult == SQLITE_ROW else { break }
            if result.rows.count >= limit {
                result.truncated = true
                break
            }

            let firstDataColumn: Int32 = hasRowID ? 1 : 0
            let available = Int(sqlite3_column_count(stmt)) - Int(firstDataColumn)
            var values: [SQLiteValue] = []
            values.reserveCapacity(cols.count)

            for index in 0..<cols.count {
                if index >= available {
                    values.append(.null)
                    continue
                }
                values.append(value(from: stmt, column: firstDataColumn + Int32(index)))
            }

            var key: SQLiteRowKey?
            if hasRowID {
                key = .rowid(column: rowidName ?? "rowid", value: sqlite3_column_int64(stmt, 0))
            } else if !pkColumns.isEmpty {
                var pairs: [(String, SQLiteValue)] = []
                var complete = true
                for pk in pkColumns {
                    guard let idx = columnIndex[pk.name], idx < values.count else {
                        complete = false
                        break
                    }
                    let value = values[idx]
                    if value.isNull {
                        complete = false
                        break
                    }
                    pairs.append((pk.name, value))
                }
                if complete && !pairs.isEmpty {
                    key = .primaryKey(pairs)
                }
            }

            result.rows.append(SQLiteRow(key: key, values: values))
        }

        if stepResult != SQLITE_DONE && stepResult != SQLITE_ROW {
            result.error = errorMessage()
        }
        result.supportsEditing = result.rows.contains { $0.key != nil }
        return result
    }

    // MARK: - Editing

    @discardableResult
    func updateCell(table: String, column: String, value: SQLiteValue, key: SQLiteRowKey) -> (Bool, String) {
        guard !isReadOnly else { return (false, "Database is read-only.") }

        let whereSQL = whereClause(for: key)
        let keyValues = values(for: key)
        let sql = "UPDATE \(quote(table)) SET \(quote(column)) = ? WHERE \(whereSQL)"

        guard let stmt = prepare(sql) else { return (false, lastError) }
        defer { sqlite3_finalize(stmt) }

        bind(value, to: stmt, at: 1)
        for (index, keyValue) in keyValues.enumerated() {
            bind(keyValue, to: stmt, at: Int32(index + 2))
        }

        guard sqlite3_step(stmt) == SQLITE_DONE else {
            return (false, errorMessage())
        }
        return (true, "")
    }

    @discardableResult
    func deleteRow(table: String, key: SQLiteRowKey) -> (Bool, String) {
        guard !isReadOnly else { return (false, "Database is read-only.") }

        let sql = "DELETE FROM \(quote(table)) WHERE \(whereClause(for: key))"
        guard let stmt = prepare(sql) else { return (false, lastError) }
        defer { sqlite3_finalize(stmt) }

        for (index, value) in values(for: key).enumerated() {
            bind(value, to: stmt, at: Int32(index + 1))
        }

        guard sqlite3_step(stmt) == SQLITE_DONE else {
            return (false, errorMessage())
        }
        return (true, "")
    }

    @discardableResult
    func insertRow(table: String, values: [(String, SQLiteValue)]) -> (Bool, String) {
        guard !isReadOnly else { return (false, "Database is read-only.") }

        let sql: String
        if values.isEmpty {
            sql = "INSERT INTO \(quote(table)) DEFAULT VALUES"
        } else {
            let columns = values.map { quote($0.0) }.joined(separator: ", ")
            let placeholders = Array(repeating: "?", count: values.count).joined(separator: ", ")
            sql = "INSERT INTO \(quote(table)) (\(columns)) VALUES (\(placeholders))"
        }

        guard let stmt = prepare(sql) else { return (false, lastError) }
        defer { sqlite3_finalize(stmt) }

        for (index, item) in values.enumerated() {
            bind(item.1, to: stmt, at: Int32(index + 1))
        }

        guard sqlite3_step(stmt) == SQLITE_DONE else {
            return (false, errorMessage())
        }
        return (true, "")
    }

    // MARK: - SQL console

    /// Runs the first statement. Queries return a tab-separated preview; other
    /// statements report the number of changed rows.
    func run(_ sql: String) -> (String, Bool) {
        let trimmed = sql.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ("", true) }

        let upper = trimmed.uppercased()
        let isQuery = upper.hasPrefix("SELECT") || upper.hasPrefix("WITH")
            || upper.hasPrefix("PRAGMA") || upper.hasPrefix("EXPLAIN")

        guard isQuery else {
            return exec(sql)
        }

        guard let stmt = prepare(sql) else { return (lastError, false) }
        defer { sqlite3_finalize(stmt) }

        let columnCount = Int(sqlite3_column_count(stmt))
        guard columnCount > 0 else {
            let rc = sqlite3_step(stmt)
            return rc == SQLITE_DONE ? ("OK", true) : (errorMessage(), false)
        }

        var names: [String] = []
        for index in 0..<columnCount {
            names.append(sqlite3_column_name(stmt, Int32(index)).map { String(cString: $0) } ?? "col\(index)")
        }

        var lines = [names.joined(separator: "  |  ")]
        var rowCount = 0
        var stepResult: Int32 = SQLITE_OK
        while true {
            stepResult = sqlite3_step(stmt)
            guard stepResult == SQLITE_ROW else { break }
            if rowCount >= 200 {
                lines.append("… (showing the first 200 rows)")
                break
            }
            var row: [String] = []
            for index in 0..<columnCount {
                row.append(value(from: stmt, column: Int32(index)).display)
            }
            lines.append(row.joined(separator: "  |  "))
            rowCount += 1
        }

        if stepResult != SQLITE_DONE && stepResult != SQLITE_ROW {
            return (errorMessage(), false)
        }
        if rowCount == 0 {
            lines.append("(no rows)")
        }
        return (lines.joined(separator: "\n"), true)
    }

    @discardableResult
    func exec(_ sql: String) -> (String, Bool) {
        var errorPointer: UnsafeMutablePointer<CChar>?
        let rc = sqlite3_exec(handle, sql, nil, nil, &errorPointer)
        if let errorPointer {
            let message = String(cString: errorPointer)
            sqlite3_free(errorPointer)
            lastError = message
            return (message, false)
        }
        guard rc == SQLITE_OK else {
            return (errorMessage(), false)
        }
        let changed = sqlite3_changes(handle)
        return (changed > 0 ? "OK (\(changed) row(s) changed)" : "OK", true)
    }

    func errorMessage() -> String {
        if let handle {
            return String(cString: sqlite3_errmsg(handle))
        }
        return lastError.isEmpty ? "Unknown SQLite error." : lastError
    }

    // MARK: - C helpers

    private func prepare(_ sql: String) -> OpaquePointer? {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(handle, sql, -1, &statement, nil) == SQLITE_OK else {
            lastError = errorMessage()
            if statement != nil { sqlite3_finalize(statement) }
            return nil
        }
        return statement
    }

    private func value(from stmt: OpaquePointer, column: Int32) -> SQLiteValue {
        switch sqlite3_column_type(stmt, column) {
        case SQLITE_INTEGER:
            return .integer(sqlite3_column_int64(stmt, column))
        case SQLITE_FLOAT:
            return .real(sqlite3_column_double(stmt, column))
        case SQLITE_TEXT:
            return .text(sqlite3_column_text(stmt, column).map { String(cString: $0) } ?? "")
        case SQLITE_BLOB:
            let count = Int(sqlite3_column_bytes(stmt, column))
            if let bytes = sqlite3_column_blob(stmt, column), count > 0 {
                return .blob(Data(bytes: bytes, count: count))
            }
            return .blob(Data())
        default:
            return .null
        }
    }

    private func bind(_ value: SQLiteValue, to stmt: OpaquePointer, at index: Int32) {
        switch value {
        case .null:
            sqlite3_bind_null(stmt, index)
        case .integer(let value):
            sqlite3_bind_int64(stmt, index, value)
        case .real(let value):
            sqlite3_bind_double(stmt, index, value)
        case .text(let value):
            sqlite3_bind_text(stmt, index, (value as NSString).utf8String, -1, sqliteTransient)
        case .blob(let data):
            if data.isEmpty {
                sqlite3_bind_zeroblob(stmt, index, 0)
            } else {
                data.withUnsafeBytes { buffer in
                    _ = sqlite3_bind_blob(stmt, index, buffer.baseAddress, Int32(data.count), sqliteTransient)
                }
            }
        }
    }

    private func whereClause(for key: SQLiteRowKey) -> String {
        switch key {
        case .rowid(let column, _):
            return "\(quote(column)) IS ?"
        case .primaryKey(let pairs):
            return pairs.map { "\(quote($0.0)) IS ?" }.joined(separator: " AND ")
        }
    }

    private func values(for key: SQLiteRowKey) -> [SQLiteValue] {
        switch key {
        case .rowid(_, let value):
            return [.integer(value)]
        case .primaryKey(let pairs):
            return pairs.map { $0.1 }
        }
    }

    private func quote(_ identifier: String) -> String {
        "\"\(identifier.replacingOccurrences(of: "\"", with: "\"\""))\""
    }

    // MARK: - Schema, integrity, export (F6)

    struct SQLiteSchemaObject: Identifiable {
        var id: String { "\(type)-\(name)" }
        let type: String
        let name: String
        let sql: String
    }

    func schemaObjects() -> [SQLiteSchemaObject] {
        let sql = "SELECT type, name, COALESCE(sql, '') FROM sqlite_master ORDER BY CASE type WHEN 'table' THEN 0 WHEN 'index' THEN 1 WHEN 'view' THEN 2 ELSE 3 END, name COLLATE NOCASE"
        guard let stmt = prepare(sql) else { return [] }
        defer { sqlite3_finalize(stmt) }
        var result: [SQLiteSchemaObject] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let type = sqlite3_column_text(stmt, 0).map { String(cString: $0) } ?? "object"
            let name = sqlite3_column_text(stmt, 1).map { String(cString: $0) } ?? ""
            let ddl = sqlite3_column_text(stmt, 2).map { String(cString: $0) } ?? ""
            result.append(SQLiteSchemaObject(type: type, name: name, sql: ddl))
        }
        return result
    }

    func integrityCheck() -> (String, Bool) {
        run("PRAGMA integrity_check")
    }

    func foreignKeyCheck() -> (String, Bool) {
        run("PRAGMA foreign_key_check")
    }

    /// Exports a table as RFC 4180 CSV. BLOBs are base64 so the file stays
    /// text-only and re-importable.
    func csv(table: String, rowLimit: Int = 100_000) -> String {
        guard let stmt = prepare("SELECT * FROM \(quote(table)) LIMIT \(max(1, rowLimit))") else { return "" }
        defer { sqlite3_finalize(stmt) }
        let count = Int(sqlite3_column_count(stmt))
        guard count > 0 else { return "" }

        var lines: [String] = []
        var header: [String] = []
        for index in 0..<count {
            header.append(csvEscape(sqlite3_column_name(stmt, Int32(index)).map { String(cString: $0) } ?? "col\(index)"))
        }
        lines.append(header.joined(separator: ","))

        while sqlite3_step(stmt) == SQLITE_ROW {
            var row: [String] = []
            for index in 0..<count {
                row.append(csvEscape(value(from: stmt, column: Int32(index)).textValue))
            }
            lines.append(row.joined(separator: ","))
        }
        return lines.joined(separator: "\r\n")
    }

    /// Full dump: schema + INSERT statements for every table.
    func sqlDump() -> String {
        var out: [String] = ["PRAGMA foreign_keys=OFF;", "BEGIN TRANSACTION;"]
        for object in schemaObjects() where !object.sql.isEmpty {
            out.append(object.sql + ";")
        }
        for table in tables() where !table.isView {
            for row in dumpRows(table: table.name) {
                out.append(row)
            }
        }
        out.append("COMMIT;")
        return out.joined(separator: "\n")
    }

    private func dumpRows(table: String) -> [String] {
        guard let stmt = prepare("SELECT * FROM \(quote(table))") else { return [] }
        defer { sqlite3_finalize(stmt) }
        let count = Int(sqlite3_column_count(stmt))
        guard count > 0 else { return [] }
        var names: [String] = []
        for index in 0..<count {
            names.append(quote(sqlite3_column_name(stmt, Int32(index)).map { String(cString: $0) } ?? "col\(index)"))
        }
        var lines: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            var values: [String] = []
            for index in 0..<count {
                switch value(from: stmt, column: Int32(index)) {
                case .null: values.append("NULL")
                case .integer(let number): values.append(String(number))
                case .real(let number): values.append(String(number))
                case .text(let string): values.append("'" + string.replacingOccurrences(of: "'", with: "''") + "'")
                case .blob(let data): values.append("X'" + data.map { String(format: "%02x", $0) }.joined() + "'")
                }
            }
            lines.append("INSERT INTO \(quote(table)) VALUES (\(values.joined(separator: ",")));")
        }
        return lines
    }

    private func csvEscape(_ value: String) -> String {
        if value.contains(",") || value.contains("\"") || value.contains("\n") || value.contains("\r") {
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return value
    }
}
