import Foundation
import SQLite3

/// A thin layer over the SQLite that comes with iPadOS and macOS, so the app needs no outside package.
/// Used from one actor only.
final class Database {
    enum Value: Sendable, Equatable {
        case null, int(Int64), real(Double), text(String)
        var double: Double? { switch self { case .real(let x): x; case .int(let i): Double(i); default: nil } }
        var int: Int64? { switch self { case .int(let i): i; case .real(let x): Int64(x); default: nil } }
        var string: String? { if case .text(let s) = self { s } else { nil } }
        init(_ x: Double?) { self = x.map { .real($0) } ?? .null }
    }

    struct Failure: Error, CustomStringConvertible { let description: String }

    private var handle: OpaquePointer?
    /// Prepared once and reused: the recorder runs the same few statements every second.
    private var prepared: [String: OpaquePointer] = [:]

    init(_ path: String) throws {
        guard sqlite3_open_v2(path, &handle, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE | SQLITE_OPEN_FULLMUTEX, nil) == SQLITE_OK else { throw failure() }
        // Write-ahead log: what was committed survives a crash of the app, and reading doesn't wait for writing.
        try run("PRAGMA journal_mode=WAL")
        try run("PRAGMA synchronous=NORMAL")
        try run("PRAGMA foreign_keys=ON")
    }

    deinit {
        for s in prepared.values { sqlite3_finalize(s) }
        sqlite3_close_v2(handle)
    }

    private func failure() -> Failure { Failure(description: handle.map { String(cString: sqlite3_errmsg($0)) } ?? "no database") }

    @discardableResult
    func run(_ sql: String, _ values: [Value] = []) throws -> [[Value]] {
        let s = try prepared[sql] ?? {
            var s: OpaquePointer?
            guard sqlite3_prepare_v2(handle, sql, -1, &s, nil) == SQLITE_OK, let s else { throw failure() }
            prepared[sql] = s
            return s
        }()
        defer { sqlite3_reset(s); sqlite3_clear_bindings(s) }
        for (i, v) in values.enumerated() {
            let n = Int32(i + 1)
            switch v {
            case .null: sqlite3_bind_null(s, n)
            case .int(let x): sqlite3_bind_int64(s, n, x)
            case .real(let x): sqlite3_bind_double(s, n, x)
            // The marker tells SQLite to keep its own copy of the text.
            case .text(let x): sqlite3_bind_text(s, n, x, -1, unsafeBitCast(-1, to: sqlite3_destructor_type.self))
            }
        }
        var rows: [[Value]] = []
        while true {
            switch sqlite3_step(s) {
            case SQLITE_DONE: return rows
            case SQLITE_ROW:
                rows.append((0..<sqlite3_column_count(s)).map { c in
                    switch sqlite3_column_type(s, c) {
                    case SQLITE_INTEGER: .int(sqlite3_column_int64(s, c))
                    case SQLITE_FLOAT: .real(sqlite3_column_double(s, c))
                    case SQLITE_TEXT: .text(String(cString: sqlite3_column_text(s, c)))
                    default: .null
                    }
                })
            default: throw failure()
            }
        }
    }

    /// All or nothing.
    func transaction(_ work: () throws -> Void) throws {
        try run("BEGIN IMMEDIATE")
        do { try work(); try run("COMMIT") } catch { _ = try? run("ROLLBACK"); throw error }
    }

    var lastID: Int64 { sqlite3_last_insert_rowid(handle) }
}
