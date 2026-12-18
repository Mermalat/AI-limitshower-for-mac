// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import SQLite3

enum DesktopActivity {
    static let claudeCache = URL(fileURLWithPath: NSHomeDirectory() +
        "/Library/Application Support/Claude/IndexedDB/https_claude.ai_0.indexeddb.blob")

    static let geminiHomes = ["antigravity", "antigravity-cli", "antigravity-ide"].map {
        URL(fileURLWithPath: NSHomeDirectory() + "/.gemini/" + $0)
    }

    // The first conversation summary contains live_status and last_settled_at.
    // Read a bounded prefix only. Do not load message bodies or open the live LevelDB.
    static func claude(_ data: Data) -> SessionActivity? {
        let bytes = prefix(data)
        guard bytes.prefix(512).range(of: Data("conversations".utf8)) != nil else { return nil }
        func value(_ key: String) -> Data? {
            let marker = Data([34, UInt8(key.utf8.count)]) + Data(key.utf8)
            guard let match = bytes.range(of: marker) else { return nil }
            return bytes[match.upperBound...].prefix(40)
        }
        func timestamp(_ key: String) -> Date? {
            guard let field = value(key), field.first == 34,
                  let length = field.dropFirst().first, (20...36).contains(length) else { return nil }
            let text = String(decoding: field.dropFirst(2).prefix(Int(length)), as: UTF8.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            return formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
        }
        guard let live = value("live_status")?.first else { return nil }
        if value("needs_input")?.first == 84, let date = timestamp("updated_at") {
            return SessionActivity(state: .waiting, time: date, turnStartedAt: timestamp("live_status_started_at"))
        }
        if live == 34, let date = timestamp("live_status_started_at") ?? timestamp("updated_at") {
            return SessionActivity(state: .working, time: date)
        }
        guard live == 48, let date = timestamp("last_settled_at") else { return nil }
        return SessionActivity(state: .finished, time: date)
    }

    // Chromium's FF 11 02 wrapper contains a raw Snappy block. Stop after the first 8 KiB.
    private static func prefix(_ data: Data) -> Data {
        let limit = 8192
        guard data.starts(with: [255, 17, 2]) else { return Data(data.prefix(limit)) }
        var input = data.dropFirst(3)
        var output = Data()
        var declared = 0
        for shift in stride(from: 0, through: 28, by: 7) {
            guard let byte = input.popFirst() else { return Data() }
            declared |= Int(byte & 127) << shift
            if byte < 128 { break }
            if shift == 28 { return Data() }
        }
        func read(_ count: Int) -> Int? {
            var result = 0
            for i in 0..<count {
                guard let byte = input.popFirst() else { return nil }
                result |= Int(byte) << (i * 8)
            }
            return result
        }
        while output.count < min(limit, declared), let byte = input.popFirst() {
            let kind = Int(byte & 3)
            let n = Int(byte >> 2)
            let space = min(limit, declared) - output.count
            if kind == 0 {
                guard let literal = n < 60 ? n : read(n - 59) else { return Data() }
                let count = min(space, literal + 1)
                guard input.count >= count else { return Data() }
                output.append(input.prefix(count))
                input = input.dropFirst(count)
            } else {
                guard var offset = read(1 << (kind - 1)) else { return Data() }
                if kind == 1 { offset += Int(byte & 224) << 3 }
                guard offset > 0, offset <= output.count else { return Data() }
                let count = kind == 1 ? (n & 7) + 4 : n + 1
                for _ in 0..<min(count, space) { output.append(output[output.count - offset]) }
            }
        }
        return output
    }

    // Desktop and terminal share the local turn index. Never query message content.
    static func codex(home: URL, now: Date) -> [String: SessionActivity]? {
        let state = home.appendingPathComponent("state_5.sqlite")
        let history = home.appendingPathComponent("thread_history_1.sqlite")
        guard FileManager.default.fileExists(atPath: state.path),
              FileManager.default.fileExists(atPath: history.path) else { return nil }
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(history.path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { return nil }
        var attach: OpaquePointer?
        defer { sqlite3_finalize(attach) }
        guard sqlite3_prepare_v2(db, "ATTACH DATABASE ? AS metadata", -1, &attach, nil) == SQLITE_OK else { return nil }
        let attached = (state.absoluteString + "?mode=ro").withCString { path in
            sqlite3_bind_text(attach, 1, path, -1, nil)
            let result = sqlite3_step(attach)
            sqlite3_clear_bindings(attach)
            return result
        }
        guard attached == SQLITE_DONE else { return nil }
        let query = """
            SELECT s.rollout_path, t.status, t.rollout_byte_offset, t.completed_at, s.updated_at, t.started_at
            FROM thread_turns t JOIN metadata.threads s ON t.thread_id = s.id
            WHERE s.archived = 0 AND s.source IN ('vscode','cli','exec')
              AND (t.completed_at >= ? OR (t.status = 'inProgress' AND (t.started_at >= ?2 OR s.updated_at >= ?2)))
            ORDER BY t.started_at, t.rowid
            """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return nil }
        // Keep terminal records as long as a stale prompt can survive in a log.
        sqlite3_bind_double(stmt, 1, now.timeIntervalSince1970 - Activity.waiting.lifetime)
        sqlite3_bind_double(stmt, 2, now.timeIntervalSince1970 - Activity.working.lifetime)
        var turns: [String: SessionActivity] = [:]
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { return turns }
            guard step == SQLITE_ROW else { return nil }
            guard let path = sqlite3_column_text(stmt, 0), let raw = sqlite3_column_text(stmt, 1) else { continue }
            let status = String(cString: raw)
            let running = status == "inProgress"
            // A resumed thread can keep its previous update time until the first reply.
            let started = sqlite3_column_double(stmt, 5)
            let seconds = running ? max(started, sqlite3_column_double(stmt, 4)) : sqlite3_column_double(stmt, 3)
            let activity: Activity = running ? .working : status == "completed" ? .finished : .idle
            let key = URL(fileURLWithPath: String(cString: path)).standardizedFileURL.path
            turns[key] = SessionActivity(state: activity, time: Date(timeIntervalSince1970: seconds),
                                         offset: UInt64(max(0, sqlite3_column_int64(stmt, 2))),
                                         turnStartedAt: Date(timeIntervalSince1970: started))
        }
    }

    // Antigravity exposes live state before it flushes the final transcript.
    static func gemini(_ url: URL, now: Date) -> SessionActivity? {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else { return nil }
        let query = """
            SELECT status, not_fully_idle, (julianday(last_modified_time)-2440587.5)*86400,
                   (julianday(last_user_input_time)-2440587.5)*86400
            FROM conversation_summaries WHERE killed = 0 AND step_count > 0
             AND julianday(last_user_input_time) >= julianday(?, 'unixepoch')
            ORDER BY last_modified_time DESC
            """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_double(stmt, 1, now.timeIntervalSince1970 - Activity.sleepDelay)
        var best = SessionActivity()
        while sqlite3_step(stmt) == SQLITE_ROW {
            guard let text = sqlite3_column_text(stmt, 0) else { continue }
            let status = String(cString: text)
            let date = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 2))
            let state: Activity
            if status.contains("WAITING_FOR_USER") || status.contains("PENDING_APPROVAL") { state = .waiting }
            else if status.hasSuffix("_RUNNING") || sqlite3_column_int(stmt, 1) != 0 { state = .working }
            else { state = .idle }
            // Background metadata changes are not user activity.
            let input = Date(timeIntervalSince1970: sqlite3_column_double(stmt, 3))
            let event = SessionActivity(state: state, time: state == .idle ? input : date, turnStartedAt: input)
            let priority = event.current(at: now).rawValue
            let previous = best.current(at: now).rawValue
            if priority > previous || (priority == previous && event.time > best.time) { best = event }
        }
        return best
    }
}
