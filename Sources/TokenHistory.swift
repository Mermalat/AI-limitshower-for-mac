// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Mermalat

import Foundation
import SQLite3

enum HistoryProvider { case codex, claude, gemini, copilot }

struct TokenAmounts: Equatable {
    var input = 0.0
    var cached = 0.0
    var write5m = 0.0
    var write1h = 0.0
    var output = 0.0
    var total: Double { input + cached + write5m + write1h + output }

    static func number(_ raw: [String: Any], _ key: String) -> Double {
        guard let value = UsageParser.number(raw[key]), value >= 0, value <= 1e15 else { return 0 }
        return value
    }

    static func codex(_ raw: [String: Any]) -> TokenAmounts {
        let input = number(raw, "input_tokens")
        let cached = min(input, number(raw, "cached_input_tokens"))
        let writes = min(input - cached, number(raw, "cache_write_input_tokens"))
        // Reasoning tokens are already included in output_tokens.
        return TokenAmounts(input: input - cached - writes, cached: cached, write5m: writes,
                            output: number(raw, "output_tokens"))
    }

    static func claude(_ raw: [String: Any]) -> TokenAmounts {
        let writes = number(raw, "cache_creation_input_tokens")
        let details = raw["cache_creation"] as? [String: Any] ?? [:]
        let hour = min(writes, number(details, "ephemeral_1h_input_tokens"))
        return TokenAmounts(input: number(raw, "input_tokens"), cached: number(raw, "cache_read_input_tokens"),
                            write5m: writes - hour, write1h: hour, output: number(raw, "output_tokens"))
    }

    func delta(from previous: TokenAmounts) -> TokenAmounts {
        TokenAmounts(input: max(0, input - previous.input), cached: max(0, cached - previous.cached),
                     write5m: max(0, write5m - previous.write5m), write1h: max(0, write1h - previous.write1h),
                     output: max(0, output - previous.output))
    }

    func merging(_ other: TokenAmounts) -> TokenAmounts {
        TokenAmounts(input: max(input, other.input), cached: max(cached, other.cached),
                     write5m: max(write5m, other.write5m), write1h: max(write1h, other.write1h), output: max(output, other.output))
    }
}

struct DailyTokenUsage: Identifiable {
    let date: Date
    var tokens = 0.0
    var usd = 0.0
    var unpricedTokens = 0.0
    var id: Date { date }
    var hasPrice: Bool { tokens == 0 || unpricedTokens < tokens }
}

struct TokenHistorySummary {
    var days: [DailyTokenUsage] = []
    var tokens = 0.0
    var usd = 0.0
    var unpricedTokens = 0.0
    var incomplete = false
    var records = 0
    var latestRecordAt: Date?
    var available = true
    var hasPrice: Bool { records == 0 || unpricedTokens < tokens }
}

struct TokenPrice {
    let input: Double
    let cached: Double
    let output: Double
    var write5m: Double { input * 1.25 }
    var write1h: Double { input * 2 }

    func cost(_ amount: TokenAmounts) -> Double {
        (amount.input * input + amount.cached * cached + amount.output * output
         + amount.write5m * write5m + amount.write1h * write1h) / 1_000_000
    }

    // Standard API-equivalent rates per million tokens, updated 2026-12-17.
    // Sources and exclusions are documented in docs/TOKEN_USAGE.md.
    static func forModel(_ model: String) -> TokenPrice? {
        let rates: [(String, Double, Double, Double)] = [
            ("gpt-6.3-astra", 8, 0.4, 40), ("gpt-6.2-astra", 8, 0.4, 40),
            ("gpt-6.2-sol", 2, 0.1, 10), ("gpt-6.1-terra", 1, 0.05, 5),
            ("gemini-4-neon", 3, 0.15, 15),
            ("gpt-6.1-sol", 2, 0.1, 10), ("gpt-6-astra", 10, 1, 50),
            ("gpt-6-luna", 0.1, 0.01, 0.5), ("gpt-5.6-sol", 4, 0.4, 20),
            ("claude-opus-5-5", 4, 0.2, 20), ("claude-sonnet-5-5", 2, 0.1, 10),
            ("claude-sonnet-5", 2, 0.2, 10), ("claude-opus-5", 5, 0.5, 25),
            ("claude-opus-4-8", 5, 0.5, 25), ("claude-opus-4-7", 5, 0.5, 25),
            ("claude-opus-4-6", 5, 0.5, 25), ("claude-opus-4-5", 5, 0.5, 25),
            ("claude-sonnet-4-6", 3, 0.3, 15), ("claude-sonnet-4-5", 3, 0.3, 15),
            ("claude-haiku-4-5", 1, 0.1, 5)
        ]
        let model = ["gemini-4-neon-high", "gemini-4-neon-low"].contains(model) ? "gemini-4-neon" : model
        guard let rate = rates.first(where: { model == $0.0 || model.hasPrefix($0.0 + "-20") }) else { return nil }
        return TokenPrice(input: rate.1, cached: rate.2, output: rate.3)
    }
}

enum TokenHistory {
    static func read(_ provider: HistoryProvider, now: Date = Date(), roots: [URL]? = nil, calendar: Calendar = .current) -> TokenHistorySummary {
        let environment = ProcessInfo.processInfo.environment
        let home = NSHomeDirectory()
        let roots = roots ?? {
            switch provider {
            case .codex:
                let base = environment["CODEX_HOME"] ?? home + "/.codex"
                return ["sessions", "archived_sessions"].map { URL(fileURLWithPath: base + "/" + $0) }
            case .claude:
                return [URL(fileURLWithPath: (environment["CLAUDE_CONFIG_DIR"] ?? home + "/.claude") + "/projects")]
            case .gemini:
                return [URL(fileURLWithPath: home + "/.gemini/antigravity-cli/brain")]
            case .copilot:
                return [URL(fileURLWithPath: (environment["COPILOT_HOME"] ?? home + "/.copilot") + "/session-store.db")]
            }
        }()
        let today = calendar.startOfDay(for: now)
        let cutoff = calendar.date(byAdding: .day, value: -6, to: today)!
        var summary = TokenHistorySummary()
        summary.days = (0..<7).map {
            DailyTokenUsage(date: calendar.date(byAdding: .day, value: $0, to: cutoff)!)
        }
        summary.available = roots.contains { FileManager.default.fileExists(atPath: $0.path) }
        var records: [String: (String, TokenAmounts, Date)] = [:]
        let markers: [Data]
        switch provider {
        case .codex: markers = ["token_count", "session_meta", "turn_context"].map { Data($0.utf8) }
        case .claude: markers = [Data("\"usage\"".utf8)]
        case .gemini: markers = [Data("PLANNER_RESPONSE".utf8)]
        case .copilot: markers = []
        }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        let secondsFormatter = ISO8601DateFormatter()
        for root in roots where FileManager.default.fileExists(atPath: root.path) {
            if provider == .copilot {
                readCopilot(root, cutoff: cutoff, now: now, calendar: calendar, summary: &summary)
                continue
            }
            guard let files = FileManager.default.enumerator(at: root, includingPropertiesForKeys:
                [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey],
                options: provider == .gemini ? [] : [.skipsHiddenFiles], errorHandler: { _, _ in summary.incomplete = true; return true }) else {
                summary.incomplete = true; continue
            }
            for case let file as URL in files where file.pathExtension == "jsonl" {
                // agy also writes full transcripts and chunked replicas of these same steps.
                if provider == .gemini && !file.path.hasSuffix("/.system_generated/logs/transcript.jsonl") { continue }
                guard let values = try? file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .contentModificationDateKey]),
                      values.isRegularFile == true, values.isSymbolicLink != true else { continue }
                if let modified = values.contentModificationDate, modified < cutoff { continue }
                var model = ""
                var previous = TokenAmounts()
                var skipSession = false
                var forked = false
                do {
                    let skipped = try lines(file) { data in
                        guard markers.contains(where: { data.range(of: $0) != nil }) else { return }
                        guard let raw = try? UsageParser.object(data) else {
                            summary.incomplete = true; return
                        }
                        if provider == .gemini {
                            guard raw["type"] as? String == "PLANNER_RESPONSE",
                                  let model = raw["model"] as? String, model.hasPrefix("gemini-"),
                                  let step = raw["step_index"] as? Int,
                                  let timestamp = raw["created_at"] as? String,
                                  let date = formatter.date(from: timestamp) ?? secondsFormatter.date(from: timestamp),
                                  date >= cutoff, date <= now else { return }
                            // agy reports uncached input separately from cache reads.
                            let amount = TokenAmounts(input: TokenAmounts.number(raw, "input_tokens"),
                                                      cached: TokenAmounts.number(raw, "cache_read_tokens"),
                                                      output: TokenAmounts.number(raw, "output_tokens"))
                            guard amount.total > 0 else { return }
                            let key = file.path + "|" + String(step)
                            records[key] = (model, records[key]?.1.merging(amount) ?? amount, date)
                            return
                        }
                        if provider == .codex {
                            let payload = raw["payload"] as? [String: Any] ?? [:]
                            if raw["type"] as? String == "session_meta" {
                                forked = payload["forked_from_id"] as? String != nil
                                let source = payload["source"] as? [String: Any]
                                let subagent = source?["subagent"] as? [String: Any]
                                if subagent?["other"] as? String == "guardian" { skipSession = true }
                            }
                            if raw["type"] as? String == "turn_context" { model = payload["model"] as? String ?? "" }
                            guard !skipSession, model != "codex-auto-review", payload["type"] as? String == "token_count",
                                  let info = payload["info"] as? [String: Any],
                                  let total = info["total_token_usage"] as? [String: Any] else { return }
                            let current = TokenAmounts.codex(total)
                            // A branch can start with its parent's cumulative counter already included.
                            let amount: TokenAmounts
                            if forked && previous.total == 0 && current.total > 0 {
                                guard let last = info["last_token_usage"] as? [String: Any] else {
                                    previous = current
                                    summary.incomplete = true
                                    return
                                }
                                amount = TokenAmounts.codex(last)
                            } else if current.total < previous.total {
                                amount = TokenAmounts.codex(info["last_token_usage"] as? [String: Any] ?? total)
                            } else {
                                amount = current.delta(from: previous)
                            }
                            previous = current // Establish the baseline even outside the weekly window.
                            guard let timestamp = raw["timestamp"] as? String,
                                  let date = formatter.date(from: timestamp) ?? secondsFormatter.date(from: timestamp),
                                  date >= cutoff, date <= now, amount.total > 0 else { return }
                            // Forked histories and repeated notifications retain timestamp and cumulative usage.
                            let key = "\(timestamp)|\(model)|\(current)"
                            records[key] = (model, amount, date)
                        } else {
                            guard raw["type"] as? String == "assistant", let message = raw["message"] as? [String: Any],
                                  let usage = message["usage"] as? [String: Any],
                                  let id = message["id"] as? String ?? raw["uuid"] as? String,
                                  let timestamp = raw["timestamp"] as? String,
                                  let date = formatter.date(from: timestamp) ?? secondsFormatter.date(from: timestamp),
                                  date >= cutoff, date <= now else { return }
                            let model = message["model"] as? String ?? ""
                            guard model != "<synthetic>" else { return }
                            let amount = TokenAmounts.claude(usage)
                            let key = model + "|" + id
                            // Preserve the first timestamp when a message is streamed across midnight.
                            let firstDate = records[key].map { min($0.2, date) } ?? date
                            records[key] = (model, records[key]?.1.merging(amount) ?? amount, firstDate)
                        }
                    }
                    if skipped { summary.incomplete = true }
                } catch { summary.incomplete = true }
            }
        }
        for (model, amount, date) in records.values {
            guard amount.total > 0 else { continue }
            let day = calendar.startOfDay(for: date)
            guard let index = summary.days.firstIndex(where: { $0.date == day }) else { continue }
            summary.days[index].tokens += amount.total
            summary.records += 1
            summary.latestRecordAt = max(summary.latestRecordAt ?? date, date)
            if let price = TokenPrice.forModel(model) { summary.days[index].usd += price.cost(amount) }
            else { summary.days[index].unpricedTokens += amount.total }
        }
        summary.tokens = summary.days.reduce(0) { $0 + $1.tokens }
        summary.usd = summary.days.reduce(0) { $0 + $1.usd }
        summary.unpricedTokens = summary.days.reduce(0) { $0 + $1.unpricedTokens }
        return summary
    }

    // Read only per-call counters. The CLI includes cached and reasoning tokens in input/output.
    private static func readCopilot(_ file: URL, cutoff: Date, now: Date, calendar: Calendar,
                                    summary: inout TokenHistorySummary) {
        var db: OpaquePointer?
        defer { sqlite3_close(db) }
        guard sqlite3_open_v2(file.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK else {
            summary.incomplete = true; return
        }
        let query = """
            SELECT (julianday(created_at) - 2440587.5) * 86400, input_tokens, output_tokens, total_nano_aiu
            FROM assistant_usage_events WHERE julianday(created_at) >= julianday(?, 'unixepoch')
            """
        var stmt: OpaquePointer?
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_prepare_v2(db, query, -1, &stmt, nil) == SQLITE_OK else {
            summary.incomplete = true; return
        }
        sqlite3_bind_double(stmt, 1, cutoff.timeIntervalSince1970)
        while true {
            let result = sqlite3_step(stmt)
            if result == SQLITE_DONE { break }
            guard result == SQLITE_ROW else { summary.incomplete = true; break }
            let date = Date(timeIntervalSince1970: (sqlite3_column_double(stmt, 0) * 1000).rounded() / 1000)
            let day = calendar.startOfDay(for: date)
            guard date >= cutoff, date <= now,
                  let i = summary.days.firstIndex(where: { $0.date == day }) else { continue }
            let tokens = sqlite3_column_double(stmt, 1) + sqlite3_column_double(stmt, 2)
            guard tokens > 0 else { summary.incomplete = true; continue }
            summary.days[i].tokens += tokens
            summary.records += 1
            summary.latestRecordAt = max(summary.latestRecordAt ?? date, date)
            if sqlite3_column_type(stmt, 3) == SQLITE_NULL { summary.days[i].unpricedTokens += tokens }
            else { summary.days[i].usd += sqlite3_column_double(stmt, 3) / 100_000_000_000 }
        }
    }

    // Stream logs without retaining conversation contents or entire files in memory.
    private static func lines(_ url: URL, consume: (Data) -> Void) throws -> Bool {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var pending = Data()
        var skipping = false
        var skipped = false
        while try autoreleasepool(invoking: { () throws -> Bool in
            guard let chunk = try handle.read(upToCount: 65536), !chunk.isEmpty else { return false }
            var start = chunk.startIndex
            // Search each byte once, including when a very long line spans many chunks.
            while start < chunk.endIndex {
                let end = chunk[start...].withUnsafeBytes { $0.firstIndex(of: 10) }.map { start + $0 } ?? chunk.endIndex
                if !skipping {
                    if pending.count + end - start > 16_777_216 {
                        skipped = true
                        skipping = true
                        pending = Data()
                    } else if pending.isEmpty && end < chunk.endIndex {
                        consume(chunk[start..<end])
                    } else {
                        pending.append(chunk[start..<end])
                        if end < chunk.endIndex {
                            consume(pending)
                            pending = Data()
                        }
                    }
                }
                if end < chunk.endIndex { skipping = false }
                start = end + 1
            }
            return true
        }) {}
        // Leave an in-progress trailing line for the next refresh.
        return skipped
    }
}
