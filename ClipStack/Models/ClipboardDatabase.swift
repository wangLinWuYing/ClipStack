import Foundation
import SQLite3

/// Lightweight, zero-dependency SQLite3 + FTS5 persistence engine using macOS built-in libsqlite3.
final class ClipboardDatabase {
    let databaseURL: URL
    private var db: OpaquePointer?
    private let transientDestructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

    init(url: URL) {
        self.databaseURL = url
        open()
        createSchemaIfNeeded()
    }

    deinit {
        close()
    }

    var isOpen: Bool { db != nil }

    func close() {
        guard let handle = db else { return }
        _ = exec("PRAGMA wal_checkpoint(TRUNCATE);")
        sqlite3_close_v2(handle)
        db = nil
    }

    private func open() {
        var handle: OpaquePointer?
        let flags = SQLITE_OPEN_CREATE | SQLITE_OPEN_READWRITE | SQLITE_OPEN_FULLMUTEX
        if sqlite3_open_v2(databaseURL.path, &handle, flags, nil) == SQLITE_OK {
            db = handle
            _ = exec("PRAGMA busy_timeout = 5000;")
            _ = exec("PRAGMA journal_mode = WAL;")
            _ = exec("PRAGMA synchronous = NORMAL;")
        } else {
            if let handle { sqlite3_close(handle) }
            db = nil
        }
    }

    private func createSchemaIfNeeded() {
        exec("""
        CREATE TABLE IF NOT EXISTS entries (
            id TEXT PRIMARY KEY NOT NULL,
            created_at REAL NOT NULL,
            is_favorite INTEGER NOT NULL DEFAULT 0,
            kind TEXT NOT NULL,
            duplicate_key TEXT NOT NULL,
            payload_json BLOB NOT NULL
        );
        """)
        exec("CREATE INDEX IF NOT EXISTS idx_entries_created_at ON entries(created_at DESC);")
        exec("CREATE INDEX IF NOT EXISTS idx_entries_duplicate_key ON entries(duplicate_key);")
        exec("""
        CREATE VIRTUAL TABLE IF NOT EXISTS entries_fts USING fts5(
            entry_id UNINDEXED,
            content,
            tokenize = 'unicode61'
        );
        """)
    }

    func loadAllEntries() -> [ClipboardEntry] {
        guard let db else { return [] }
        let sql = "SELECT payload_json FROM entries ORDER BY created_at DESC;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return [] }
        defer { sqlite3_finalize(stmt) }

        let decoder = JSONDecoder()
        var results: [ClipboardEntry] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let blob = sqlite3_column_blob(stmt, 0) {
                let count = Int(sqlite3_column_bytes(stmt, 0))
                let data = Data(bytes: blob, count: count)
                if let entry = try? decoder.decode(ClipboardEntry.self, from: data) {
                    results.append(entry)
                }
            }
        }
        return results
    }

    func count() -> Int {
        guard let db else { return 0 }
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, "SELECT COUNT(*) FROM entries;", -1, &stmt, nil) == SQLITE_OK else { return 0 }
        defer { sqlite3_finalize(stmt) }
        return sqlite3_step(stmt) == SQLITE_ROW ? Int(sqlite3_column_int64(stmt, 0)) : 0
    }

    func replaceAll(_ entries: [ClipboardEntry]) {
        guard db != nil, exec("BEGIN IMMEDIATE TRANSACTION;") else { return }
        guard exec("DELETE FROM entries;"), exec("DELETE FROM entries_fts;") else {
            _ = exec("ROLLBACK;")
            return
        }
        for entry in entries {
            insertRow(entry)
        }
        if !exec("COMMIT;") {
            _ = exec("ROLLBACK;")
        }
    }

    func upsert(_ entry: ClipboardEntry) {
        guard db != nil, let payload = try? JSONEncoder().encode(entry) else { return }
        guard exec("BEGIN IMMEDIATE TRANSACTION;") else { return }
        deleteRow(id: entry.id)
        insertRow(entry, preencodedPayload: payload)
        if !exec("COMMIT;") {
            _ = exec("ROLLBACK;")
        }
    }

    func delete(id: UUID) {
        delete(ids: [id])
    }

    func delete(ids: [UUID]) {
        guard db != nil, !ids.isEmpty, exec("BEGIN IMMEDIATE TRANSACTION;") else { return }
        for id in ids {
            deleteRow(id: id)
        }
        if !exec("COMMIT;") {
            _ = exec("ROLLBACK;")
        }
    }

    func vacuum() {
        guard db != nil else { return }
        exec("PRAGMA wal_checkpoint(TRUNCATE);")
        exec("VACUUM;")
    }

    /// Queries the FTS5 full-text index for matching entry UUIDs.
    func ftsSearchIDs(query: String) -> Set<UUID>? {
        guard let db else { return nil }
        let tokens = query
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }

        let matchExpr = tokens.map { "\"\($0.replacingOccurrences(of: "\"", with: ""))\"*" }.joined(separator: " AND ")
        let sql = "SELECT entry_id FROM entries_fts WHERE entries_fts MATCH ?;"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { return nil }
        defer { sqlite3_finalize(stmt) }

        sqlite3_bind_text(stmt, 1, matchExpr, -1, transientDestructor)
        var ids = Set<UUID>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let cStr = sqlite3_column_text(stmt, 0),
               let uuid = UUID(uuidString: String(cString: cStr)) {
                ids.insert(uuid)
            }
        }
        return ids
    }

    private func insertRow(_ entry: ClipboardEntry, preencodedPayload: Data? = nil) {
        guard let db, let payload = preencodedPayload ?? (try? JSONEncoder().encode(entry)) else { return }
        let insertSQL = """
        INSERT OR REPLACE INTO entries (id, created_at, is_favorite, kind, duplicate_key, payload_json)
        VALUES (?, ?, ?, ?, ?, ?);
        """
        var stmt: OpaquePointer?
        if sqlite3_prepare_v2(db, insertSQL, -1, &stmt, nil) == SQLITE_OK {
            sqlite3_bind_text(stmt, 1, entry.id.uuidString, -1, transientDestructor)
            sqlite3_bind_double(stmt, 2, entry.createdAt.timeIntervalSince1970)
            sqlite3_bind_int(stmt, 3, entry.isFavorite ? 1 : 0)
            sqlite3_bind_text(stmt, 4, entry.kind.rawValue, -1, transientDestructor)
            sqlite3_bind_text(stmt, 5, entry.duplicateKey, -1, transientDestructor)
            _ = payload.withUnsafeBytes { rawBuffer in
                sqlite3_bind_blob(stmt, 6, rawBuffer.baseAddress, Int32(payload.count), transientDestructor)
            }
            sqlite3_step(stmt)
        }
        sqlite3_finalize(stmt)

        let ftsSQL = "INSERT INTO entries_fts (entry_id, content) VALUES (?, ?);"
        var ftsStmt: OpaquePointer?
        if sqlite3_prepare_v2(db, ftsSQL, -1, &ftsStmt, nil) == SQLITE_OK {
            sqlite3_bind_text(ftsStmt, 1, entry.id.uuidString, -1, transientDestructor)
            sqlite3_bind_text(ftsStmt, 2, entry.searchableText, -1, transientDestructor)
            sqlite3_step(ftsStmt)
        }
        sqlite3_finalize(ftsStmt)
    }

    private func deleteRow(id: UUID) {
        guard let db else { return }
        let idStr = id.uuidString
        for sql in ["DELETE FROM entries WHERE id = ?;", "DELETE FROM entries_fts WHERE entry_id = ?;"] {
            var stmt: OpaquePointer?
            if sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK {
                sqlite3_bind_text(stmt, 1, idStr, -1, transientDestructor)
                sqlite3_step(stmt)
            }
            sqlite3_finalize(stmt)
        }
    }

    @discardableResult
    private func exec(_ sql: String) -> Bool {
        guard let db else { return false }
        return sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }
}
