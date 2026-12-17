// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Mermalat

import Foundation
import Darwin

// One short-lived process per refresh; no inference or conversation is started.
final class PipeProcess {
    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()
    private var buffer = Data()
    private let deadline: Date
    private var eof = false

    init(path: String, arguments: [String], timeout: TimeInterval = 25) throws {
        deadline = Date().addingTimeInterval(timeout)
        process.executableURL = URL(fileURLWithPath: path)
        process.arguments = arguments
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin"
        process.environment = environment
        do { try process.run() }
        catch { throw UsageError.formatted("%@ başlatılamadı.", URL(fileURLWithPath: path).lastPathComponent) }
        // Close the parent's write end so a child exit produces EOF on stdout.
        output.fileHandleForWriting.closeFile()
        input.fileHandleForReading.closeFile()
    }

    deinit {
        if process.isRunning { kill(process.processIdentifier, SIGKILL) }
        input.fileHandleForWriting.closeFile()
        output.fileHandleForReading.closeFile()
    }

    func send(_ message: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: message)
        data.append(10)
        try input.fileHandleForWriting.write(contentsOf: data)
    }

    private func readChunk() throws -> Data {
        while !eof {
            let remaining = deadline.timeIntervalSinceNow
            guard remaining > 0 else { throw UsageError.message("Bağlantı zaman aşımına uğradı. Tekrar dene.") }
            var descriptor = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&descriptor, 1, Int32(min(remaining * 1000, 1000)))
            if ready < 0 {
                if errno == EINTR { continue }
                throw UsageError.message("Yerel uygulamayla bağlantı kurulamadı.")
            }
            if ready == 0 { continue }
            var bytes = [UInt8](repeating: 0, count: 8192)
            let count = Darwin.read(descriptor.fd, &bytes, bytes.count)
            if count > 0 { return Data(bytes.prefix(count)) }
            if count < 0 && errno == EINTR { continue }
            eof = true
        }
        return Data()
    }

    // Copilot SDK uses Content-Length framed JSON-RPC instead of newline-delimited JSON.
    func copilotQuota() throws -> [String: Any] {
        let request = try JSONSerialization.data(withJSONObject: [
            "jsonrpc": "2.0", "id": 1, "method": "account.getQuota", "params": [:] as [String: String]
        ])
        try input.fileHandleForWriting.write(contentsOf: Data("Content-Length: \(request.count)\r\n\r\n".utf8) + request)
        let separator = Data("\r\n\r\n".utf8)
        let failure = UsageError.message("Copilot kotası okunamadı. copilot login ile oturumunu kontrol et.")
        while true {
            if let boundary = buffer.range(of: separator) {
                let header = String(decoding: buffer[..<boundary.lowerBound], as: UTF8.self)
                guard let line = header.split(whereSeparator: \.isNewline).first(where: { $0.lowercased().hasPrefix("content-length:") }),
                      let size = Int(line.dropFirst(15).trimmingCharacters(in: .whitespaces)), (1...1_048_576).contains(size) else { throw failure }
                let body = buffer[boundary.upperBound...]
                if body.count >= size {
                    let reply = try UsageParser.object(body.prefix(size))
                    buffer = Data(body.dropFirst(size))
                    guard reply["id"] as? Int == 1 else { continue }
                    guard let result = reply["result"] as? [String: Any] else { throw failure }
                    return result
                }
            }
            let chunk = try readChunk()
            guard !chunk.isEmpty, buffer.count < 1_048_576 else { throw failure }
            buffer.append(chunk)
        }
    }

    func response(id: Int) throws -> [String: Any] {
        while true {
            while let newline = buffer.firstIndex(of: 10) {
                let line = Data(buffer[..<newline])
                buffer.removeSubrange(...newline)
                let response = try UsageParser.object(line)
                guard (response["id"] as? Int) == id else { continue }
                guard let result = response["result"] as? [String: Any] else {
                    throw UsageError.message("Codex limitleri okunamadı. Terminal’de codex login ile oturumunu kontrol et.")
                }
                return result
            }
            let chunk = try readChunk()
            guard !chunk.isEmpty else { throw UsageError.message("Codex bağlantısı kapandı. Codex kurulumunu ve oturumunu kontrol et.") }
            buffer.append(chunk)
            guard buffer.count < 1_048_576 else { throw UsageError.message("Yerel uygulamadan beklenmeyen yanıt geldi.") }
        }
    }

    func waitForSuccessfulExit(failure: String) throws {
        while process.isRunning {
            guard deadline.timeIntervalSinceNow > 0 else {
                throw UsageError.message("Bağlantı zaman aşımına uğradı. Tekrar dene.")
            }
            usleep(10_000)
        }
        guard process.terminationStatus == 0 else {
            throw UsageError.message(failure)
        }
    }

    func readAll() throws -> Data {
        var data = Data()
        while true {
            let chunk = try readChunk()
            if chunk.isEmpty { break }
            data.append(chunk)
            guard data.count < 1_048_576 else { throw UsageError.message("Yerel uygulamadan beklenmeyen yanıt geldi.") }
        }
        return data
    }
}

enum Providers {
    static func codexPath() -> String? {
        let candidates = ["/opt/homebrew/bin/codex", "/usr/local/bin/codex",
                          NSHomeDirectory() + "/.local/bin/codex", "/Applications/Codex.app/Contents/Resources/codex",
                          "/Applications/ChatGPT.app/Contents/Resources/codex"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func codex() throws -> UsageSnapshot {
        guard let path = codexPath() else { throw UsageError.message("Codex bulunamadı. Önce Codex CLI kurup ChatGPT hesabınla giriş yap.") }
        let rpc = try PipeProcess(path: path, arguments: ["app-server", "-c", "analytics.enabled=false"])
        try rpc.send(["id": 1, "method": "initialize", "params": ["clientInfo": ["name": "topbar_claude_codex_limits", "version": "1.0.0"]]])
        _ = try rpc.response(id: 1)
        try rpc.send(["method": "initialized"])
        try rpc.send(["id": 2, "method": "account/rateLimits/read"])
        return try UsageParser.codex(rpc.response(id: 2))
    }

    static func copilotPath() -> String? {
        ["/opt/homebrew/bin/copilot", "/usr/local/bin/copilot", NSHomeDirectory() + "/.local/bin/copilot"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func copilot() throws -> UsageSnapshot {
        guard let path = copilotPath() else { throw UsageError.message("GitHub Copilot CLI bulunamadı.") }
        let rpc = try PipeProcess(path: path, arguments: ["--headless", "--stdio", "--no-auto-update", "--disable-builtin-mcps"])
        return try UsageParser.copilot(rpc.copilotQuota())
    }

    static func agyPath() -> String? {
        ["/opt/homebrew/bin/agy", "/usr/local/bin/agy", NSHomeDirectory() + "/.local/bin/agy"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    static func gemini() throws -> UsageSnapshot {
        guard let path = agyPath() else { throw UsageError.message("Antigravity CLI (agy) bulunamadı.") }
        let cli = try PipeProcess(path: path, arguments: ["-p", "/usage"])
        let data = try cli.readAll()
        try cli.waitForSuccessfulExit(failure: "Gemini kotası okunamadı. agy oturumunu kontrol et.")
        return try UsageParser.gemini(data)
    }

    static func claudePath() -> String? {
        let candidates = ["/opt/homebrew/bin/claude", "/usr/local/bin/claude", NSHomeDirectory() + "/.local/bin/claude"]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    // User-initiated: the official CLI owns browser login and credential storage.
    static func signInClaude(path: String? = claudePath()) throws {
        guard let path else { throw UsageError.message("Claude Code bulunamadı. Önce Claude Code’u kur.") }
        let login = try PipeProcess(path: path, arguments: ["auth", "login", "--claudeai"], timeout: 180)
        _ = try login.readAll()
        try login.waitForSuccessfulExit(failure: "Claude girişi tamamlanamadı. Tekrar dene.")
    }

    private static func claudeCredentials() throws -> (token: String, plan: String?) {
        let config = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"] ?? NSHomeDirectory() + "/.claude"
        let file = URL(fileURLWithPath: config).appendingPathComponent(".credentials.json")
        if FileManager.default.fileExists(atPath: file.path) {
            return try UsageParser.claudeCredentials(Data(contentsOf: file))
        }
        let keychain = try PipeProcess(path: "/usr/bin/security", arguments: ["find-generic-password", "-s", "Claude Code-credentials", "-w"], timeout: 15)
        let data = try keychain.readAll()
        guard !data.isEmpty else {
            throw UsageError.claudeSignInRequired("Claude Code oturumu okunamadı. Anahtar Zinciri erişimini ve Claude Code’da /login oturumunu kontrol et.")
        }
        return try UsageParser.claudeCredentials(data)
    }

    static func desktopQuota() -> UsageSnapshot? {
        let file = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Claude/plan-usage-history.json")
        guard let handle = try? FileHandle(forReadingFrom: file) else { return nil }
        defer { try? handle.close() }
        let limit = 2 * 1024 * 1024
        guard let data = try? handle.read(upToCount: limit + 1), data.count <= limit else { return nil }
        return UsageParser.desktopQuota(data)
    }

    static func retryDate(_ value: String?, now: Date = Date()) -> Date {
        guard let value else { return now }
        if let seconds = Double(value), seconds.isFinite, seconds >= 0 {
            return now.addingTimeInterval(seconds)
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        return formatter.date(from: value) ?? now
    }

    // Called only after the user explicitly enables the Claude connection.
    static func claude() async throws -> UsageSnapshot {
        let credentials = try claudeCredentials()
        var request = URLRequest(url: URL(string: "https://api.anthropic.com/api/oauth/usage")!)
        request.setValue("Bearer " + credentials.token, forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("TopBarClaudeCodexLimits/1.0", forHTTPHeaderField: "User-Agent")
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 25
        config.httpCookieStorage = nil
        config.urlCache = nil
        let session = URLSession(configuration: config, delegate: NoRedirect(), delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        let data: Data
        let response: URLResponse
        do { (data, response) = try await session.data(for: request) }
        catch { throw UsageError.message("Claude’a ulaşılamadı. İnternet bağlantını kontrol et.") }
        guard let http = response as? HTTPURLResponse else { throw UsageError.message("Claude’dan geçersiz yanıt geldi.") }
        switch http.statusCode {
        case 200: return try UsageParser.claude(data, plan: credentials.plan)
        case 401, 403: throw UsageError.claudeSignInRequired("Claude oturumu kabul edilmedi. Claude Code’da /login ile oturumunu yenile.")
        case 429:
            throw UsageError.rateLimited(retryDate(http.value(forHTTPHeaderField: "Retry-After")))
        default: throw UsageError.formatted("Claude geçici olarak kullanılamıyor (HTTP %@).", String(http.statusCode))
        }
    }
}

private final class NoRedirect: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)
    }
}
