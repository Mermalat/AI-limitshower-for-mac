// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Mermalat

import Foundation
import CoreFoundation

struct UsageWindow: Identifiable, Equatable {
    let id: String
    let title: String
    let used: Double
    let reset: Date?
    var allowance: String? = nil

    var remaining: Double { max(0, min(100, 100 - used)) }
    var percentText: String { "\(Int(remaining.rounded()))%" }
}

struct UsageSnapshot {
    let windows: [UsageWindow]
    let plan: String?
    let fetchedAt: Date
    var fromClaudeDesktop = false

    var staleDesktopReading: Bool {
        fromClaudeDesktop && Date().timeIntervalSince(fetchedAt) >= 5 * 3600
    }

    // The menu bar shows the tightest general limit, excluding model-specific caps.
    var remaining: Double? {
        windows.filter { $0.id == "primary" || $0.id == "secondary" || $0.id == "five_hour" || $0.id == "seven_day" }
            .map(\.remaining).min()
    }
}

enum UsageError: LocalizedError {
    case message(String)
    case claudeSignInRequired(String)
    case formatted(String, String)
    case rateLimited(Date)
    var errorDescription: String? {
        if case .message(let text) = self { return text }
        if case .claudeSignInRequired(let text) = self { return text }
        if case .formatted(let format, let value) = self { return String(format: format, value) }
        return "Sunucu çok sık sorgulandı. Bir süre sonra otomatik tekrar denenecek."
    }
}

enum UsageParser {
    static func object(_ data: Data) throws -> [String: Any] {
        guard let value = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw UsageError.message("Sunucudan geçersiz yanıt geldi.")
        }
        return value
    }

    static func number(_ value: Any?) -> Double? {
        guard let n = value as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID(), n.doubleValue.isFinite else { return nil }
        return n.doubleValue
    }

    static func codex(_ result: [String: Any]) throws -> UsageSnapshot {
        let buckets = result["rateLimitsByLimitId"] as? [String: Any]
        let bucket = (buckets?["codex"] as? [String: Any]) ?? (result["rateLimits"] as? [String: Any])
        guard let bucket else { throw UsageError.message("Codex limit verisi yok. ChatGPT hesabıyla Codex’e giriş yap.") }
        var windows: [UsageWindow] = []
        for key in ["primary", "secondary"] {
            guard let raw = bucket[key] as? [String: Any], let used = number(raw["usedPercent"]), used >= 0 else { continue }
            let minutes = number(raw["windowDurationMins"]).flatMap { $0 >= 0 && $0 <= 525600 ? $0 : nil }
            let title: String
            if let minutes, minutes >= 10080 { title = "Haftalık" }
            else if let minutes, minutes >= 60 { title = "\(Int(minutes / 60)) saatlik" }
            else if let minutes { title = "\(Int(minutes)) dakikalık" }
            else { title = key == "primary" ? "Kısa dönem" : "Uzun dönem" }
            windows.append(UsageWindow(id: key, title: title, used: used,
                                       reset: number(raw["resetsAt"]).map { Date(timeIntervalSince1970: $0) }))
        }
        guard !windows.isEmpty else { throw UsageError.message("Codex bu hesap için limit yüzdesi döndürmedi.") }
        return UsageSnapshot(windows: windows, plan: bucket["planType"] as? String, fetchedAt: Date())
    }

    static func copilot(_ result: [String: Any]) throws -> UsageSnapshot {
        let snapshots = result["quotaSnapshots"] as? [String: Any] ?? [:]
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var windows: [UsageWindow] = []
        for key in ["premium_interactions", "chat", "completions"] {
            guard let raw = snapshots[key] as? [String: Any],
                  raw["isUnlimitedEntitlement"] as? Bool != true,
                  let remaining = number(raw["remainingPercentage"]), (0...100).contains(remaining) else { continue }
            let credits = raw["tokenBasedBilling"] as? Bool == true
            let title = key == "premium_interactions" ? (credits ? "AI kredileri" : "Premium istekler") : key.capitalized
            let reset = (raw["resetDate"] as? String).flatMap { formatter.date(from: $0) ?? ISO8601DateFormatter().date(from: $0) }
            var window = UsageWindow(id: windows.isEmpty ? "primary" : "secondary", title: title, used: 100 - remaining, reset: reset)
            if let total = number(raw["entitlementRequests"]), total > 0, let used = number(raw["usedRequests"]), used >= 0 {
                window.allowance = "\(max(0, total - used).formatted()) / \(total.formatted())"
            }
            windows.append(window)
            if key == "premium_interactions" { break }
        }
        guard !windows.isEmpty else { throw UsageError.message("Copilot sayısal kota döndürmedi.") }
        return UsageSnapshot(windows: windows, plan: nil, fetchedAt: Date())
    }

    static func gemini(_ data: Data) throws -> UsageSnapshot {
        var windows: [UsageWindow] = []
        let formatter = ISO8601DateFormatter()
        for line in String(decoding: data, as: UTF8.self).split(whereSeparator: \.isNewline) {
            let fields = line.components(separatedBy: "\t").map { $0.trimmingCharacters(in: .whitespaces) }
            // agy also reports independent Claude/GPT quotas in the same output.
            guard fields.count >= 3, fields[0] == "Gemini Models", fields[2].hasSuffix("%"),
                  let remaining = Double(fields[2].dropLast()), (0...100).contains(remaining) else { continue }
            let id: String
            let title: String
            switch fields[1] {
            case "Five Hour Limit Remaining": id = "five_hour"; title = "5 saatlik"
            case "Weekly Limit Remaining": id = "seven_day"; title = "Haftalık"
            default: continue
            }
            guard !windows.contains(where: { $0.id == id }) else { continue }
            let reset = fields.count > 3 ? formatter.date(from: fields[3]) : nil
            windows.append(UsageWindow(id: id, title: title, used: 100 - remaining,
                                       reset: reset.flatMap { $0.timeIntervalSince1970 > 0 ? $0 : nil }))
        }
        guard !windows.isEmpty else { throw UsageError.message("Gemini kotası okunamadı. agy oturumunu kontrol et.") }
        return UsageSnapshot(windows: windows.sorted { $0.id < $1.id }, plan: nil, fetchedAt: Date())
    }

    static func claude(_ data: Data, plan: String?) throws -> UsageSnapshot {
        let raw = try object(data)
        var windows: [UsageWindow] = []
        for (key, title) in [("five_hour", "5 saatlik"), ("seven_day", "Haftalık"),
                             ("seven_day_sonnet", "Sonnet · haftalık"), ("seven_day_opus", "Opus · haftalık")] {
            guard let window = raw[key] as? [String: Any], let used = number(window["utilization"]), used >= 0 else { continue }
            let reset: Date?
            if let text = window["resets_at"] as? String {
                let formatter = ISO8601DateFormatter()
                formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
                reset = formatter.date(from: text) ?? ISO8601DateFormatter().date(from: text)
            } else { reset = nil }
            // Anthropic utilization is already a percentage (0...100).
            windows.append(UsageWindow(id: key, title: title, used: used, reset: reset))
        }
        guard !windows.isEmpty else { throw UsageError.message("Claude bu hesap için limit yüzdesi döndürmedi.") }
        return UsageSnapshot(windows: windows, plan: plan, fetchedAt: Date())
    }

    static func desktopQuota(_ data: Data, now: Date = Date()) -> UsageSnapshot? {
        guard let root = try? object(data), number(root["version"]) == 2,
              let samples = root["samples"] as? [[String: Any]], !samples.isEmpty,
              let org = samples.first?["org"] as? String, !org.isEmpty,
              samples.allSatisfy({ $0["org"] as? String == org }) else { return nil }
        var latest: UsageSnapshot?
        for sample in samples {
            guard let milliseconds = number(sample["t"]), let usage = sample["u"] as? [String: Any],
                  let short = number(usage["fh"]), (0...100).contains(short),
                  let weekly = number(usage["sd"]), (0...100).contains(weekly) else { continue }
            let date = Date(timeIntervalSince1970: milliseconds / 1000)
            guard date <= now,
                  date > (latest?.fetchedAt ?? .distantPast) else { continue }
            latest = UsageSnapshot(windows: [
                UsageWindow(id: "five_hour", title: "5 saatlik", used: short, reset: nil),
                UsageWindow(id: "seven_day", title: "Haftalık", used: weekly, reset: nil)
            ], plan: nil, fetchedAt: date, fromClaudeDesktop: true)
        }
        return latest
    }

    static func claudeCredentials(_ data: Data) throws -> (token: String, plan: String?) {
        let raw = try object(data)
        guard let oauth = raw["claudeAiOauth"] as? [String: Any],
              let token = oauth["accessToken"] as? String, !token.isEmpty,
              !token.contains("\n"), !token.contains("\r") else {
            throw UsageError.claudeSignInRequired("Claude Code oturumu yok. Terminal’de claude açıp /login çalıştır.")
        }
        if let expiry = number(oauth["expiresAt"]), expiry / 1000 <= Date().timeIntervalSince1970 {
            throw UsageError.claudeSignInRequired("Claude oturumu süresi doldu. Claude Code’u açarak oturumu yenile, sonra tekrar dene.")
        }
        if let scopes = oauth["scopes"] as? [String], !scopes.contains("user:profile") {
            throw UsageError.claudeSignInRequired("Claude oturumunda kullanım okuma izni yok. Claude Code’da /login ile tekrar giriş yap.")
        }
        return (token, oauth["subscriptionType"] as? String)
    }
}
