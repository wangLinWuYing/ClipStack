import Foundation
import SQLite3

/// Lightweight, zero-dependency SQLite3 + FTS5 persistence engine using macOS built-in libsqlite3.
final class ClipboardDatabase {
    let databaseURL: URL
    private var db: OpaquePointer?
    private let transientDestructor = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
    private let encoder = JSONEncoder()

    // Cached prepared statements (finalized before closing DB).
    private var insertEntryStmt: OpaquePointer?
    private var insertFtsStmt: OpaquePointer?
    private var selectRowidStmt: OpaquePointer?
    private var deleteEntryStmt: OpaquePointer?
    private var deleteFtsByRowidStmt: OpaquePointer?
    private var deleteFtsByEntryIDStmt: OpaquePointer?
    private var ftsSearchStmt: OpaquePointer?

    init(url: URL) {
        self.databaseURL = url
        open()
        createSchemaIfNeeded()
        prepareStatements()
    }

    deinit {
        close()
    }

    var isOpen: Bool { db != nil }

    func close() {
        finalizeStatements()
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
            _ = exec("PRAGMA temp_store = MEMORY;")
            _ = exec("PRAGMA cache_size = -16000;")
            _ = exec("PRAGMA mmap_size = 67108864;")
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

    private func prepareStatements() {
        guard let db else { return }
        sqlite3_prepare_v2(
            db,
            """
            INSERT OR REPLACE INTO entries (id, created_at, is_favorite, kind, duplicate_key, payload_json)
            VALUES (?, ?, ?, ?, ?, ?);
            """,
            -1,
            &insertEntryStmt,
            nil
        )
        sqlite3_prepare_v2(
            db,
            "INSERT INTO entries_fts (rowid, entry_id, content) VALUES (?, ?, ?);",
            -1,
            &insertFtsStmt,
            nil
        )
        sqlite3_prepare_v2(db, "SELECT rowid FROM entries WHERE id = ?;", -1, &selectRowidStmt, nil)
        sqlite3_prepare_v2(db, "DELETE FROM entries WHERE id = ?;", -1, &deleteEntryStmt, nil)
        sqlite3_prepare_v2(db, "DELETE FROM entries_fts WHERE rowid = ?;", -1, &deleteFtsByRowidStmt, nil)
        sqlite3_prepare_v2(db, "DELETE FROM entries_fts WHERE entry_id = ?;", -1, &deleteFtsByEntryIDStmt, nil)
        sqlite3_prepare_v2(db, "SELECT entry_id FROM entries_fts WHERE entries_fts MATCH ?;", -1, &ftsSearchStmt, nil)
    }

    private func finalizeStatements() {
        for ptr in [insertEntryStmt, insertFtsStmt, selectRowidStmt, deleteEntryStmt, deleteFtsByRowidStmt, deleteFtsByEntryIDStmt, ftsSearchStmt] {
            if let ptr { sqlite3_finalize(ptr) }
        }
        insertEntryStmt = nil
        insertFtsStmt = nil
        selectRowidStmt = nil
        deleteEntryStmt = nil
        deleteFtsByRowidStmt = nil
        deleteFtsByEntryIDStmt = nil
        ftsSearchStmt = nil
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
                let data = Data(bytesNoCopy: UnsafeMutableRawPointer(mutating: blob), count: count, deallocator: .none)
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

    func upsert(_ entry: ClipboardEntry, searchableText: String? = nil) {
        commit(upsert: entry, searchableText: searchableText, deleteIDs: [])
    }

    /// Combines deleting evicted/duplicate rows and upserting a new/updated row in a single WAL transaction.
    func commit(upsert entry: ClipboardEntry?, searchableText: String? = nil, deleteIDs: [UUID]) {
        guard db != nil else { return }
        let payload: Data?
        if let entry {
            guard let encoded = try? encoder.encode(entry) else { return }
            payload = encoded
        } else {
            payload = nil
        }
        guard entry != nil || !deleteIDs.isEmpty else { return }
        guard exec("BEGIN IMMEDIATE TRANSACTION;") else { return }
        for id in deleteIDs {
            deleteRow(id: id)
        }
        if let entry {
            deleteRow(id: entry.id)
            insertRow(entry, preencodedPayload: payload, searchableText: searchableText)
        }
        if !exec("COMMIT;") {
            _ = exec("ROLLBACK;")
        }
    }

    func delete(id: UUID) {
        delete(ids: [id])
    }

    func delete(ids: [UUID]) {
        commit(upsert: nil, deleteIDs: ids)
    }

    func vacuum() {
        guard db != nil else { return }
        exec("PRAGMA wal_checkpoint(TRUNCATE);")
        exec("VACUUM;")
    }

    /// Queries the FTS5 full-text index for matching entry UUIDs.
    func ftsSearchIDs(query: String) -> Set<UUID>? {
        guard let stmt = ftsSearchStmt else { return nil }
        let tokens = query
            .folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: .current)
            .lowercased()
            .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
            .map(String.init)
            .filter { !$0.isEmpty }
        guard !tokens.isEmpty else { return nil }

        let matchExpr = tokens.map { "\"\($0.replacingOccurrences(of: "\"", with: ""))\"*" }.joined(separator: " AND ")
        sqlite3_reset(stmt)
        sqlite3_clear_bindings(stmt)
        sqlite3_bind_text(stmt, 1, matchExpr, -1, transientDestructor)
        var ids = Set<UUID>()
        while sqlite3_step(stmt) == SQLITE_ROW {
            if let cStr = sqlite3_column_text(stmt, 0),
               let uuid = UUID(uuidString: String(cString: cStr)) {
                ids.insert(uuid)
            }
        }
        sqlite3_reset(stmt)
        return ids
    }

    private func insertRow(_ entry: ClipboardEntry, preencodedPayload: Data? = nil, searchableText: String? = nil) {
        guard let db,
              let insertStmt = insertEntryStmt,
              let ftsStmt = insertFtsStmt,
              let payload = preencodedPayload ?? (try? encoder.encode(entry)) else { return }

        let idStr = entry.id.uuidString
        sqlite3_reset(insertStmt)
        sqlite3_clear_bindings(insertStmt)
        sqlite3_bind_text(insertStmt, 1, idStr, -1, transientDestructor)
        sqlite3_bind_double(insertStmt, 2, entry.createdAt.timeIntervalSince1970)
        sqlite3_bind_int(insertStmt, 3, entry.isFavorite ? 1 : 0)
        sqlite3_bind_text(insertStmt, 4, entry.kind.rawValue, -1, transientDestructor)
        sqlite3_bind_text(insertStmt, 5, entry.duplicateKey, -1, transientDestructor)
        _ = payload.withUnsafeBytes { rawBuffer in
            sqlite3_bind_blob(insertStmt, 6, rawBuffer.baseAddress, Int32(payload.count), transientDestructor)
        }
        sqlite3_step(insertStmt)
        let rowid = sqlite3_last_insert_rowid(db)
        sqlite3_reset(insertStmt)

        sqlite3_reset(ftsStmt)
        sqlite3_clear_bindings(ftsStmt)
        sqlite3_bind_int64(ftsStmt, 1, rowid)
        sqlite3_bind_text(ftsStmt, 2, idStr, -1, transientDestructor)
        sqlite3_bind_text(ftsStmt, 3, searchableText ?? entry.searchableText, -1, transientDestructor)
        sqlite3_step(ftsStmt)
        sqlite3_reset(ftsStmt)
    }

    private func deleteRow(id: UUID) {
        guard let db,
              let selectStmt = selectRowidStmt,
              let delEntryStmt = deleteEntryStmt,
              let delFtsRowidStmt = deleteFtsByRowidStmt else { return }

        let idStr = id.uuidString

        // 1. O(log N) lookup of entries.rowid via PRIMARY KEY index on id.
        sqlite3_reset(selectStmt)
        sqlite3_clear_bindings(selectStmt)
        sqlite3_bind_text(selectStmt, 1, idStr, -1, transientDestructor)
        let hasRow = sqlite3_step(selectStmt) == SQLITE_ROW
        let rowid: Int64 = hasRow ? sqlite3_column_int64(selectStmt, 0) : -1
        sqlite3_reset(selectStmt)

        guard hasRow else { return }

        // 2. Delete from main entries table.
        sqlite3_reset(delEntryStmt)
        sqlite3_clear_bindings(delEntryStmt)
        sqlite3_bind_text(delEntryStmt, 1, idStr, -1, transientDestructor)
        sqlite3_step(delEntryStmt)
        sqlite3_reset(delEntryStmt)

        // 3. O(log N) FTS5 delete by rowid (falls back to entry_id scan only for pre-existing legacy rows).
        sqlite3_reset(delFtsRowidStmt)
        sqlite3_clear_bindings(delFtsRowidStmt)
        sqlite3_bind_int64(delFtsRowidStmt, 1, rowid)
        sqlite3_step(delFtsRowidStmt)
        let ftsDeleted = sqlite3_changes(db)
        sqlite3_reset(delFtsRowidStmt)

        if ftsDeleted == 0, let legacyStmt = deleteFtsByEntryIDStmt {
            sqlite3_reset(legacyStmt)
            sqlite3_clear_bindings(legacyStmt)
            sqlite3_bind_text(legacyStmt, 1, idStr, -1, transientDestructor)
            sqlite3_step(legacyStmt)
            sqlite3_reset(legacyStmt)
        }
    }

    @discardableResult
    private func exec(_ sql: String) -> Bool {
        guard let db else { return false }
        return sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK
    }
}
