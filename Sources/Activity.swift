// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import CoreServices

enum Agent: String, CaseIterable {
    // Also the row order in Mascots.png and the menu bar.
    case codex = "Codex", claude = "Claude", gemini = "Gemini", copilot = "Copilot"

    var directories: [URL] {
        let home = NSHomeDirectory()
        let env = ProcessInfo.processInfo.environment
        switch self {
        case .codex: return [URL(fileURLWithPath: (env["CODEX_HOME"] ?? home + "/.codex") + "/sessions")]
        case .claude: return [URL(fileURLWithPath: (env["CLAUDE_CONFIG_DIR"] ?? home + "/.claude") + "/projects"), DesktopActivity.claudeCache]
        case .gemini: return DesktopActivity.geminiHomes.map { $0.appendingPathComponent("brain") }
        case .copilot: return [URL(fileURLWithPath: (env["COPILOT_HOME"] ?? home + "/.copilot") + "/session-state")]
        }
    }

    func accepts(_ url: URL) -> Bool {
        switch self {
        case .codex: return url.lastPathComponent.hasPrefix("rollout-") && url.pathExtension == "jsonl"
        case .claude: return url.pathExtension == "jsonl" && !url.path.contains("/subagents/")
        case .gemini: return url.path.hasSuffix("/.system_generated/logs/transcript.jsonl")
        case .copilot: return url.lastPathComponent == "events.jsonl"
        }
    }
}

enum Activity: Int {
    case sleeping, idle, finished, working, workingAndFinished, waiting
    static let sleepDelay: TimeInterval = 30 * 60
    var isWorking: Bool { self == .working || self == .workingAndFinished }

    func label(_ language: AppLanguage) -> String {
        L10n.text(title, language) + (self == .workingAndFinished ? " ✓" : "")
    }

    var title: String {
        switch self {
        case .sleeping: return "Uyuyor"
        case .idle: return "Boşta"
        case .working, .workingAndFinished: return "Çalışıyor"
        case .waiting: return "Yanıt bekliyor"
        case .finished: return "Tamamlandı"
        }
    }
    var lifetime: TimeInterval {
        switch self {
        case .sleeping, .idle: return 0
        case .finished, .workingAndFinished: return 20
        case .working: return 600
        case .waiting: return 1800
        }
    }
    func frame(_ tick: Int) -> Int {
        switch self {
        case .idle: return 0
        case .sleeping: return 15 + tick % 6
        case .working, .workingAndFinished: return 1 + tick % 8
        case .waiting: return 9
        case .finished: return 10 + min(tick, 4)
        }
    }
}

struct SessionActivity {
    var state: Activity = .idle
    var time = Date.distantPast
    var offset: UInt64 = 0
    var turnStartedAt: Date?
    var questionID: String?
    var ignored = false
    var inferredQuestion = false

    var expires: Date { time.addingTimeInterval(inferredQuestion ? Activity.finished.lifetime : state.lifetime) }

    func current(at now: Date) -> Activity {
        now < expires ? state : .idle
    }

    mutating func consume(_ row: [String: Any], for agent: Agent, at date: Date) {
        guard !ignored, let type = row["type"] as? String else { return }
        var question = false
        func final(_ text: Any?) -> Activity {
            let last = (text as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).last
            question = last == "?" || last == "？"
            return question ? .waiting : .finished
        }
        let next: Activity
        switch agent {
        case .codex:
            guard let p = row["payload"] as? [String: Any] else { return }
            if type == "session_meta" {
                ignored = (p["source"] as? [String: Any])?["subagent"] != nil
                return
            }
            switch p["type"] as? String {
            case "task_started", "turn_started", "user_message": next = .working
            case "task_complete", "turn_completed": next = .finished
            case "turn_aborted", "turn_cancelled": next = .idle
            case "request_user_input", "exec_approval_request", "apply_patch_approval_request", "request_permissions":
                questionID = p["call_id"] as? String
                next = .waiting
            case "exec_command_begin", "patch_apply_begin", "approval_resolved":
                guard questionID == nil || p["call_id"] as? String == questionID else { return }
                next = .working
            case "function_call", "custom_tool_call":
                if ["request_user_input", "request_user_input_async", "request_permissions"].contains(p["name"] as? String ?? "") {
                    questionID = p["call_id"] as? String
                    next = .waiting
                } else if state != .waiting { next = .working } else { return }
            case "function_call_output", "custom_tool_call_output":
                if state == .waiting {
                    guard let questionID, p["call_id"] as? String == questionID else { return }
                    // Async acknowledgement means the UI accepted the question, not that the user replied.
                    if let output = p["output"] as? String,
                       let result = try? UsageParser.object(Data(output.utf8)), result["accepted"] as? Bool == true { return }
                }
                next = .working
            case "message":
                guard p["role"] as? String == "user" else { return }
                next = .working
            case "token_count", "reasoning":
                guard state == .working || time == .distantPast else { return }
                next = .working
            default: return
            }
        case .claude:
            guard row["isSidechain"] as? Bool != true else { return }
            let message = row["message"] as? [String: Any] ?? [:]
            let parts = message["content"] as? [[String: Any]] ?? []
            switch type {
            case "user": next = .working
            case "assistant":
                if let tool = parts.first(where: { $0["name"] as? String == "AskUserQuestion" }) {
                    questionID = tool["id"] as? String
                    next = .waiting
                } else if message["stop_reason"] as? String == "end_turn" {
                    next = final(parts.last?["text"] ?? message["content"])
                } else if state != .waiting { next = .working } else { return }
            case "permission_request": next = .waiting
            case "system" where row["subtype"] as? String == "turn_duration" && state == .working: next = .finished
            default: return
            }
        case .gemini:
            let status = row["status"] as? String
            let calls = row["tool_calls"] as? [[String: Any]] ?? []
            if type == "USER_INPUT" {
                if (row["content"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) == "/usage" { return }
                next = .working
            } else if type == "ERROR_MESSAGE" || status == "CANCELLED" { next = .idle }
            else if ["WAITING_FOR_USER", "PENDING_APPROVAL", "AWAITING_USER_INPUT"].contains(status ?? "")
                || calls.contains(where: { ["ask_user", "ask_user_question", "request_user_input", "notify_user"].contains($0["name"] as? String ?? "") }) {
                next = .waiting
            } else if type == "PLANNER_RESPONSE" {
                if status == "ERROR" { next = .idle }
                else { next = status == "DONE" && calls.isEmpty ? final(row["content"]) : .working }
            } else if type == "GENERIC" && status == "RUNNING" && state != .waiting { next = .working }
            else { return }
        case .copilot:
            let data = row["data"] as? [String: Any] ?? [:]
            switch type {
            case "user.message", "assistant.turn_start", "permission.completed", "user_input.completed",
                 "tool.execution_start", "tool.execution_complete": next = .working
            case "permission.requested", "user_input.requested": next = .waiting
            case "assistant.message":
                let tools = data["toolRequests"] as? [[String: Any]] ?? []
                if tools.contains(where: { $0["name"] as? String == "ask_user" }) { next = .waiting }
                else if tools.isEmpty && data["phase"] as? String != "commentary" { next = final(data["content"]) }
                else { next = .working }
            case "session.idle" where state == .working: next = .finished
            case "session.error", "abort": next = .idle
            case "session.shutdown" where state != .finished: next = .idle
            default: return
            }
        }
        if next != .waiting { questionID = nil }
        inferredQuestion = question
        state = next
        time = date
    }
}

// Watch transcript writes independently of quota refreshes. Only offsets, states and event times survive a read.
final class ActivityMonitor {
    private let queue = DispatchQueue(label: "AIlimitshower.activity", qos: .utility)
    private let roots: [Agent: [URL]]
    private let geminiDatabases: [URL]
    private var stream: FSEventStreamRef?
    private var sessions: [String: (Agent, SessionActivity)] = [:]
    private var codexTurns: [String: SessionActivity] = [:]
    private var codexIndexPending = false
    private var enabled: Set<Agent> = []
    private var published: [Agent: Activity] = [:]
    private var fallback: DispatchSourceTimer?
    private var awakeUntil: [Agent: Date] = [:]
    private var codexCheck: Date?
    private lazy var expiry: DispatchSourceTimer = {
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            // Recover a missed completion notification without scanning other sessions.
            if let check = self.codexCheck, check <= Date() {
                self.codexCheck = nil
                self.readCodexIndex()
                for (path, entry) in self.sessions where entry.0 == .codex &&
                    (entry.1.state == .waiting || entry.1.state == .working) {
                    self.read(URL(fileURLWithPath: path), agent: .codex)
                }
            }
            self.publish()
        }
        timer.resume()
        return timer
    }()
    private let deliver: ([Agent: Activity]) -> Void
    private let iso = ISO8601DateFormatter()
    private let fractional: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    init(roots: [Agent: URL]? = nil, deliver: @escaping ([Agent: Activity]) -> Void) {
        self.roots = roots?.mapValues { [$0.resolvingSymlinksInPath()] }
            ?? Dictionary(uniqueKeysWithValues: Agent.allCases.map { ($0, $0.directories) })
        geminiDatabases = roots == nil ? DesktopActivity.geminiHomes.map { $0.appendingPathComponent("conversation_summaries.db") } : []
        self.deliver = deliver
    }

    func enable(_ agents: Set<Agent>) {
        queue.async { [self] in
            guard agents != enabled else { return }
            let added = agents.subtracting(enabled)
            enabled = agents
            sessions = sessions.filter { agents.contains($0.value.0) }
            if !agents.contains(.codex) { codexTurns.removeAll() }
            if stream == nil && fallback == nil { watch() }
            scan(added)
        }
    }

    func stop() {
        queue.sync {
            expiry.cancel()
            fallback?.cancel()
            if let stream {
                FSEventStreamStop(stream)
                FSEventStreamInvalidate(stream)
                FSEventStreamRelease(stream)
                self.stream = nil
            }
        }
    }

    private func watch() {
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let flags = kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagNoDefer
        stream = FSEventStreamCreate(nil, { _, info, count, paths, flags, _ in
            guard let info else { return }
            let monitor = Unmanaged<ActivityMonitor>.fromOpaque(info).takeUnretainedValue()
            if (0..<count).contains(where: { flags[$0] & UInt32(kFSEventStreamEventFlagMustScanSubDirs) != 0 }) {
                monitor.scan(monitor.enabled)
                return
            }
            let changed = unsafeBitCast(paths, to: NSArray.self) as! [String]
            for path in Set(changed) {
                monitor.changed(URL(fileURLWithPath: path).standardizedFileURL)
            }
            monitor.publish()
        }, &context, watchedPaths as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
        0.4, FSEventStreamCreateFlags(flags))
        if let stream {
            FSEventStreamSetDispatchQueue(stream, queue)
            if FSEventStreamStart(stream) { return }
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 3, repeating: 3)
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            self.scan(self.enabled)
        }
        fallback = timer
        timer.resume()
    }

    private var codexHome: URL? { roots[.codex]?.first?.deletingLastPathComponent() }

    private func readCodexIndex() {
        guard enabled.contains(.codex), let home = codexHome,
              let turns = DesktopActivity.codex(home: home, now: Date()) else { return }
        codexTurns = turns
    }

    private var watchedPaths: [String] {
        roots.filter { $0.key != .codex && ($0.key != .gemini || geminiDatabases.isEmpty) }.values.flatMap { $0.map(\.path) }
            + (codexHome.map { [$0.path] } ?? [])
            + geminiDatabases.map { $0.deletingLastPathComponent().path }
    }

    private func changed(_ url: URL) {
        if enabled.contains(.codex), ["thread_history_1.sqlite", "thread_history_1.sqlite-wal"].contains(url.lastPathComponent),
           url.deletingLastPathComponent().path == codexHome?.path {
            // A single tool invocation can produce many writes to the WAL.
            if !codexIndexPending {
                codexIndexPending = true
                queue.asyncAfter(deadline: .now() + 0.25) { [weak self] in
                    guard let self else { return }
                    self.codexIndexPending = false
                    self.readCodexIndex()
                    self.publish()
                }
            }
            return
        }
        if enabled.contains(.gemini), let db = geminiDatabases.first(where: {
            url.path == $0.path || url.path == $0.path + "-wal"
        }) {
            readGemini(db)
            return
        }
        for (agent, directories) in roots where enabled.contains(agent) {
            guard let root = directories.first(where: { url.path.hasPrefix($0.path + "/") }) else { continue }
            if root == DesktopActivity.claudeCache { readClaude(url) }
            else if agent.accepts(url) { read(url, agent: agent) }
        }
    }

    private func readClaude(_ url: URL) {
        guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let modified = values.contentModificationDate, Date().timeIntervalSince(modified) < Activity.waiting.lifetime,
              let file = try? FileHandle(forReadingFrom: url) else { return }
        defer { try? file.close() }
        guard let data = try? file.read(upToCount: 16384), let event = DesktopActivity.claude(data) else { return }
        let key = DesktopActivity.claudeCache.path
        if event.time >= (sessions[key]?.1.time ?? .distantPast) { sessions[key] = (.claude, event) }
    }

    private func readGemini(_ db: URL) {
        guard FileManager.default.fileExists(atPath: db.path),
              let event = DesktopActivity.gemini(db, now: Date()) else { return }
        sessions[db.path] = (.gemini, event)
    }

    private func scan(_ agents: Set<Agent>) {
        if agents.contains(.codex) { readCodexIndex() }
        if agents.contains(.gemini) { geminiDatabases.forEach(readGemini) }
        for agent in agents {
            for root in roots[agent] ?? [] {
                guard let files = FileManager.default.enumerator(at: root,
                    includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey]) else { continue }
                for case let file as URL in files {
                    if root == DesktopActivity.claudeCache { readClaude(file) }
                    else if agent.accepts(file) { read(file.standardizedFileURL, agent: agent) }
                }
            }
        }
        publish()
    }

    private func read(_ url: URL, agent: Agent) {
        guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey, .isSymbolicLinkKey]),
              values.isRegularFile == true, values.isSymbolicLink != true,
              let modified = values.contentModificationDate, Date().timeIntervalSince(modified) < Activity.waiting.lifetime,
              let file = try? FileHandle(forReadingFrom: url) else { sessions[url.path] = nil; return }
        defer { try? file.close() }
        guard let end = try? file.seekToEnd() else { return }
        var session = sessions[url.path]?.1 ?? SessionActivity()
        if session.offset > end || agent == .gemini { session = SessionActivity() }
        guard !session.ignored, session.offset != end else { return }
        if session.offset == 0 && agent == .codex {
            try? file.seek(toOffset: 0)
            if let head = try? file.read(upToCount: 2048),
               String(decoding: head, as: UTF8.self).contains("\"source\":{\"subagent\":") { return }
        }
        let size: UInt64 = 512 * 1024
        // Recover a pending interaction even when the active turn exceeds one read buffer.
        if session.offset == 0, agent == .codex, let turn = codexTurns[url.path],
           turn.state == .working, turn.offset < end {
            session.offset = turn.offset
        } else if session.offset == 0 && end > size {
            session.offset = end - size
        }
        try? file.seek(toOffset: session.offset)
        while session.offset < end {
            let count = Int(min(end - session.offset, size))
            guard let data = try? file.read(upToCount: count), !data.isEmpty else { break }
            var cursor = 0
            autoreleasepool {
                while let newline = data[cursor...].firstIndex(of: 10) {
                    defer { cursor = newline + 1 }
                    guard let row = try? UsageParser.object(data[cursor..<newline]) else { continue }
                    let stamp = row[agent == .gemini ? "created_at" : "timestamp"] as? String ?? ""
                    let date = fractional.date(from: stamp) ?? iso.date(from: stamp) ?? modified
                    // agy timestamps both the prompt and answer at turn start.
                    let response = agent == .gemini && row["type"] as? String == "PLANNER_RESPONSE"
                    session.consume(row, for: agent, at: response ? modified : date)
                }
            }
            if cursor == 0 {
                guard data.count == size else { break } // Retry a partial line after the next write.
                cursor = data.count
            }
            session.offset += UInt64(cursor)
            if cursor < data.count { try? file.seek(toOffset: session.offset) }
        }
        sessions[url.path] = (agent, session)
    }

    private func publish() {
        let now = Date()
        var next: [Agent: Activity] = [:]
        var delay = TimeInterval.infinity
        var inferred: Set<Agent> = []
        var codexFinished = false
        // Keep only one deadline per provider when the short-lived badges expire.
        // Re-reading a log or reopening the panel must not restart the countdown.
        func recordUse(_ agent: Agent, _ time: Date) {
            let deadline = time.addingTimeInterval(Activity.sleepDelay)
            if deadline > (awakeUntil[agent] ?? .distantPast) { awakeUntil[agent] = deadline }
        }
        for (agent, log) in sessions.values where !log.ignored { recordUse(agent, log.time) }
        sessions = sessions.filter { _, entry in
            let (agent, log) = entry
            guard !log.ignored else { return false }
            // Keep the end marker while a cached inProgress row could still win.
            // current(at:) still limits the visible check mark to 20 seconds.
            if agent == .codex && (log.state == .finished || log.state == .idle) {
                return now.timeIntervalSince(log.time) < Activity.working.lifetime
            }
            return log.current(at: now) != .idle
        }
        var candidates = sessions
        for (path, turn) in codexTurns {
            if let log = sessions[path]?.1 {
                if turn.state == .working {
                    // updated_at belongs to the thread. It can advance after the
                    // log ends, so compare the turn start and its byte offset.
                    if let start = turn.turnStartedAt, log.time >= start, log.offset > turn.offset,
                       log.state != .working { continue }
                    if log.state == .working && log.time >= turn.time { continue }
                } else {
                    // The index uses whole seconds. Completion wins ties with a
                    // pending prompt or tool event, including after badge expiry.
                    let logSecond = log.time.timeIntervalSince1970.rounded(.down)
                    if logSecond > turn.time.timeIntervalSince1970 { continue }
                    if log.state == .waiting || log.state == .working { sessions[path] = nil }
                }
            }
            recordUse(.codex, turn.time)
            candidates[path] = (.codex, turn)
        }
        for (agent, session) in candidates.values {
            let state = session.current(at: now)
            guard state != .idle else { continue }
            if agent == .codex && state == .finished { codexFinished = true }
            delay = min(delay, session.expires.timeIntervalSince(now))
            if session.inferredQuestion {
                inferred.insert(agent)
            } else if state.rawValue > (next[agent] ?? .idle).rawValue { next[agent] = state }
        }
        if codexFinished && next[.codex] == .working { next[.codex] = .workingAndFinished }
        for agent in inferred where next[agent] == nil { next[agent] = .waiting }
        for agent in enabled where next[agent] == nil {
            if let deadline = awakeUntil[agent], deadline > now {
                next[agent] = .idle
                delay = min(delay, deadline.timeIntervalSince(now))
            } else {
                next[agent] = .sleeping
            }
        }
        // Frequent unrelated file changes must not postpone a pending check.
        if let codex = next[.codex], codex == .waiting || codex.isWorking {
            if codexCheck == nil { codexCheck = now.addingTimeInterval(2) }
            if let codexCheck { delay = min(delay, max(0, codexCheck.timeIntervalSince(now))) }
        } else {
            codexCheck = nil
        }
        // Wall time includes any time the Mac itself spent asleep.
        expiry.schedule(wallDeadline: delay.isFinite ? .now() + delay : .distantFuture)
        if next != published { published = next; deliver(next) }
    }
}
