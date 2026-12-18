// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import SQLite3

@main
struct ActivityTests {
    static func main() throws {
        try completionMarks()
        try sleepAfterInactivity()
        try codexSessions()
        try concurrentClaudeSessions()
        try desktopEvents()
        try delayedGeminiReply()
        let now = Date()
        func check(_ agent: Agent, _ rows: [(String, Activity)]) throws {
            var session = SessionActivity()
            for (row, expected) in rows {
                let event = try UsageParser.object(Data(row.utf8))
                session.consume(event, for: agent, at: now)
                assert(session.current(at: now) == expected, "\(agent): expected \(expected) for \(row)")
                assert(session.current(at: now.addingTimeInterval(expected.lifetime + 1)) == .idle)
            }
        }
        try check(.codex, [
            (#"{"type":"event_msg","payload":{"type":"task_started"}}"#, .working),
            (#"{"type":"response_item","payload":{"type":"function_call","name":"request_user_input_async","call_id":"ask"}}"#, .waiting),
            (#"{"type":"response_item","payload":{"type":"function_call_output","call_id":"ask","output":"{\"accepted\":true}"}}"#, .waiting),
            (#"{"type":"event_msg","payload":{"type":"token_count"}}"#, .waiting),
            (#"{"type":"response_item","payload":{"type":"message","role":"user"}}"#, .working),
            (#"{"type":"event_msg","payload":{"type":"task_complete"}}"#, .finished),
            (#"{"type":"event_msg","payload":{"type":"task_started"}}"#, .working),
            (#"{"type":"response_item","payload":{"type":"function_call","name":"request_user_input_async","call_id":"ask"}}"#, .waiting),
            (#"{"type":"event_msg","payload":{"type":"task_complete","last_agent_message":"Continue?"}}"#, .finished),
            (#"{"type":"event_msg","payload":{"type":"turn_aborted"}}"#, .idle)
        ])
        try check(.codex, [
            (#"{"type":"session_meta","payload":{"source":{"subagent":{"other":"guardian"}}}}"#, .idle),
            (#"{"type":"event_msg","payload":{"type":"task_started"}}"#, .idle)
        ])
        try check(.claude, [
            (#"{"type":"user"}"#, .working),
            (#"{"type":"assistant","message":{"content":[{"type":"tool_use","name":"AskUserQuestion"}]}}"#, .waiting),
            (#"{"type":"user","message":{"content":[{"type":"tool_result"}]}}"#, .working),
            (#"{"type":"assistant","message":{"stop_reason":"end_turn","content":[{"text":"Done."}]}}"#, .finished)
        ])
        try check(.gemini, [
            (#"{"type":"USER_INPUT","content":"/usage"}"#, .idle),
            (#"{"type":"USER_INPUT","content":"Run"}"#, .working),
            (#"{"type":"PLANNER_RESPONSE","status":"DONE","tool_calls":[{"name":"run_command"}]}"#, .working),
            (#"{"type":"PLANNER_RESPONSE","status":"DONE","content":"OK?"}"#, .waiting),
            (#"{"type":"USER_INPUT","content":"OK"}"#, .working),
            (#"{"type":"PLANNER_RESPONSE","status":"DONE","content":"Done"}"#, .finished)
        ])
        try check(.copilot, [
            (#"{"type":"session.start"}"#, .idle),
            (#"{"type":"assistant.turn_start"}"#, .working),
            (#"{"type":"permission.requested"}"#, .waiting),
            (#"{"type":"permission.completed"}"#, .working),
            (#"{"type":"assistant.message","data":{"phase":"final_answer"}}"#, .finished),
            (#"{"type":"session.shutdown"}"#, .finished)
        ])
        assert(Activity.working.frame(0) != Activity.working.frame(1))
        for state in [Activity.finished, .workingAndFinished] {
            assert(state.menuBarTitle("83%") == " ✓ 83%")
        }
        for state in [Activity.working, .waiting, .idle, .sleeping] {
            assert(state.menuBarTitle("83%") == " 83%")
        }
        assert(Activity.finished.frame(4) == Activity.finished.frame(100))
        assert(Activity.idle.frame(0) == 0 && Activity.idle.frame(5) == 0)
        assert(Set((0..<6).map(Activity.sleeping.frame)).count == 6)
        assert(Activity.sleeping.frame(0) == Activity.sleeping.frame(6))
        print("PASS: four agent states, questions, subagents, expiry and animation frames.")
    }

    private static func completionMarks() throws {
        let suite = "ActivityTests." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        var marks = CompletionMarks(defaults: defaults)
        let now = Date()
        let finish = SessionActivity(state: .finished, time: now)
        let sleeping = Dictionary(uniqueKeysWithValues: Agent.allCases.map { ($0, Activity.sleeping) })
        for agent in Agent.allCases { marks.observe(agent, finish) }
        assert(marks.snapshot([.copilot: .finished]).checkmarks == [.copilot])
        assert(marks.snapshot(sleeping).checkmarks == [.codex, .claude, .gemini])
        assert(Activity.sleeping.menuBarTitle("83%", checked: true) == " ✓ 83%")
        assert(Activity.finished.menuBarTitle("83%", checked: false) == " 83%")
        assert(Activity.sleeping.menuBarTitle(nil, checked: true) == " ✓")
        assert(Activity.working.menuBarTitle(nil, checked: false).isEmpty)
        assert(Activity.finished.menuBarTitle(nil, checked: false).isEmpty)

        marks.acknowledge(.claude, at: now.addingTimeInterval(1))
        assert(marks.snapshot(sleeping).checkmarks == [.codex, .gemini])
        marks = CompletionMarks(defaults: defaults)
        for agent in Agent.allCases { marks.observe(agent, finish) }
        assert(marks.snapshot(sleeping).checkmarks == [.codex, .gemini])

        // A later tool result in an already running session isn't a new prompt.
        var parallel = SessionActivity()
        parallel.consume(["type": "user"], for: .claude, at: now)
        let later = now.addingTimeInterval(2)
        marks.observe(.claude, SessionActivity(state: .finished, time: later))
        let result = #"{"type":"user","message":{"content":[{"type":"tool_result"}]}}"#
        parallel.consume(try UsageParser.object(Data(result.utf8)), for: .claude, at: now.addingTimeInterval(3))
        marks.observe(.claude, parallel)
        assert(marks.snapshot([.claude: .working]).checkmarks == [.claude])
        for agent in [Agent.codex, .claude, .gemini] {
            marks.observe(agent, SessionActivity(state: .working, time: now.addingTimeInterval(4)))
            marks.observe(agent, finish)
            assert(marks.snapshot([agent: .workingAndFinished]).checkmarks.isEmpty)
            marks.observe(agent, SessionActivity(state: .finished, time: now.addingTimeInterval(5)))
            assert(marks.snapshot([agent: .idle]).checkmarks == [agent])
        }
        print("PASS: per-provider completion marks, dismissal, restart, concurrent tasks and sleep.")
    }

    // The final response has the prompt timestamp even if it took 30 seconds to arrive.
    private static func delayedGeminiReply() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let folder = root.appendingPathComponent("chat/.system_generated/logs")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let stamp = ISO8601DateFormatter().string(from: Date().addingTimeInterval(-30))
        let rows = """
            {"type":"USER_INPUT","status":"DONE","created_at":"\(stamp)"}
            {"type":"PLANNER_RESPONSE","status":"DONE","created_at":"\(stamp)","content":"Done."}

            """
        try Data(rows.utf8).write(to: folder.appendingPathComponent("transcript.jsonl"))
        let signal = DispatchSemaphore(value: 0)
        let dismissed = DispatchSemaphore(value: 0)
        let monitor = ActivityMonitor(roots: [.gemini: root]) { states in
            guard states[.gemini] == .finished else { return }
            if states.checkmarks.contains(.gemini) { signal.signal() }
            else { dismissed.signal() }
        }
        defer { monitor.stop() }
        monitor.enable([.gemini])
        assert(signal.wait(timeout: .now() + 2) == .success)
        monitor.acknowledge(.gemini)
        assert(dismissed.wait(timeout: .now() + 2) == .success)
    }

    private static func sleepAfterInactivity() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let desktop = root.appendingPathComponent("sessions")
        let claude = root.appendingPathComponent("projects")
        for dir in [desktop, claude] { try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true) }
        assert(Activity.sleepDelay == 1800)
        let now = Date()
        func stamp(_ age: Double) -> String {
            ISO8601DateFormatter().string(from: now.addingTimeInterval(-age))
        }
        // Use original event times, not the file modification time or launch time.
        let older = #"{"timestamp":"\#(stamp(1801))","type":"event_msg","payload":{"type":"task_complete"}}"#
        let recent = #"{"timestamp":"\#(stamp(1798))","type":"event_msg","payload":{"type":"task_complete"}}"#
        try Data((older + "\n" + recent + "\n").utf8).write(to: desktop.appendingPathComponent("rollout-a.jsonl"))
        let done = #"{"timestamp":"\#(stamp(90))","type":"assistant","message":{"stop_reason":"end_turn"}}"#
        try Data((done + "\n").utf8).write(to: claude.appendingPathComponent("a.jsonl"))
        let idle = DispatchSemaphore(value: 0)
        let asleep = DispatchSemaphore(value: 0)
        let monitor = ActivityMonitor(roots: [.codex: desktop, .claude: claude]) { states in
            guard states[.claude] == .idle, states[.codex] != nil else { return }
            assert(states.checkmarks == [.claude, .codex])
            if states[.codex] == .idle { idle.signal() }
            if states[.codex] == .sleeping { asleep.signal() }
        }
        defer { monitor.stop() }
        monitor.enable([.codex, .claude])
        assert(idle.wait(timeout: .now() + 1) == .success)
        assert(asleep.wait(timeout: .now() + 4) == .success)

        // A new turn resets just this provider's deadline.
        let newer = #"{"timestamp":"\#(stamp(30))","type":"event_msg","payload":{"type":"task_complete"}}"#
        try Data((newer + "\n").utf8).write(to: desktop.appendingPathComponent("rollout-b.jsonl"))
        monitor.enable([.claude])
        monitor.enable([.codex, .claude])
        assert(idle.wait(timeout: .now() + 2) == .success)
    }

    private static func concurrentClaudeSessions() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let running = #"{"type":"user"}"#
        let done = #"{"type":"assistant","message":{"stop_reason":"end_turn"}}"#
        try Data((running + "\n").utf8).write(to: root.appendingPathComponent("working.jsonl"))
        try Data((done + "\n").utf8).write(to: root.appendingPathComponent("done.jsonl"))
        let signal = DispatchSemaphore(value: 0)
        let monitor = ActivityMonitor(roots: [.claude: root]) { states in
            if states[.claude] == .workingAndFinished { signal.signal() }
        }
        defer { monitor.stop() }
        monitor.enable([.claude])
        assert(signal.wait(timeout: .now() + 2) == .success)
    }

    private static func codexSessions() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).standardizedFileURL
        defer { try? FileManager.default.removeItem(at: dir) }
        let root = dir.appendingPathComponent("sessions")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let desktop = root.appendingPathComponent("rollout-desktop.jsonl")
        let terminal = root.appendingPathComponent("rollout-terminal.jsonl")
        let start = Date().timeIntervalSince1970
        var db: OpaquePointer?
        assert(sqlite3_open(dir.appendingPathComponent("thread_history_1.sqlite").path, &db) == SQLITE_OK)
        defer { sqlite3_close(db) }
        let sql = """
        ATTACH '\(dir.appendingPathComponent("state_5.sqlite").path)' AS metadata;
        CREATE TABLE metadata.threads(id TEXT, source TEXT, archived INTEGER, updated_at INTEGER, rollout_path TEXT);
        CREATE TABLE thread_turns(thread_id TEXT, status TEXT, started_at INTEGER, completed_at INTEGER, rollout_byte_offset INTEGER);
        INSERT INTO metadata.threads VALUES ('app','vscode',0,unixepoch(),'\(desktop.path)'),
            ('tui','cli',0,unixepoch(),'\(terminal.path)'), ('review','subagent',0,unixepoch(),'ignored');
        INSERT INTO thread_turns VALUES ('app','completed',unixepoch()-40,unixepoch(),0),
            ('tui','inProgress',unixepoch()-2,NULL,0), ('review','inProgress',unixepoch(),NULL,0);
        """
        assert(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        func expect(_ state: Activity) {
            let signal = DispatchSemaphore(value: 0)
            let monitor = ActivityMonitor(roots: [.codex: root]) { states in
                if states[.codex] == state { signal.signal() }
            }
            monitor.enable([.codex])
            defer { monitor.stop() }
            assert(signal.wait(timeout: .now() + 1) == .success, "Expected \(state)")
        }
        expect(.workingAndFinished)

        // The CLI has finished, but its index still says inProgress. The 20-second
        // badge has expired, so only the desktop completion should be visible.
        let ended = Int(Date().timeIntervalSince1970) - 45
        let stamp = ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(ended)))
        let complete = #"{"timestamp":"\#(stamp)","type":"event_msg","payload":{"type":"task_complete"}}"#
        try Data((complete + "\n").utf8).write(to: terminal)
        let stale = "UPDATE thread_turns SET started_at=\(ended - 5) WHERE thread_id='tui'"
        assert(sqlite3_exec(db, stale, nil, nil, nil) == SQLITE_OK)
        expect(.finished)

        // A real new CLI turn at the next offset must still wake the mascot.
        let restart = "UPDATE thread_turns SET started_at=unixepoch(), rollout_byte_offset=\(complete.utf8.count + 1) WHERE thread_id='tui'"
        assert(sqlite3_exec(db, restart, nil, nil, nil) == SQLITE_OK)
        expect(.workingAndFinished)
        assert(sqlite3_exec(db, "UPDATE thread_turns SET status='completed', completed_at=unixepoch() WHERE thread_id='tui'", nil, nil, nil) == SQLITE_OK)
        expect(.finished)
        // Resume a desktop thread without a file notification. The thread's
        // updated_at can lag behind the start recorded in the turn index.
        do {
            let idle = DispatchSemaphore(value: 0)
            let working = DispatchSemaphore(value: 0)
            let monitor = ActivityMonitor(roots: [.codex: root], watchFiles: false) { states in
                if states[.codex] == .idle { idle.signal() }
                if states[.codex] == .working { working.signal() }
            }
            defer { monitor.stop() }
            let old = "UPDATE thread_turns SET completed_at=unixepoch()-805; UPDATE metadata.threads SET updated_at=unixepoch()-805"
            assert(sqlite3_exec(db, old, nil, nil, nil) == SQLITE_OK)
            monitor.enable([.codex])
            assert(idle.wait(timeout: .now() + 2) == .success)
            let resume = "UPDATE thread_turns SET status='inProgress', started_at=unixepoch(), completed_at=NULL WHERE thread_id='app'"
            assert(sqlite3_exec(db, resume, nil, nil, nil) == SQLITE_OK)
            assert(working.wait(timeout: .now() + 5) == .success, "Missed a new Codex turn while idle")
            let restore = "UPDATE thread_turns SET status='completed', completed_at=unixepoch(); UPDATE metadata.threads SET updated_at=unixepoch()"
            assert(sqlite3_exec(db, restore, nil, nil, nil) == SQLITE_OK)
        }
        // SQLite completion and the last tool event can have the same timestamp.
        let work = #"{"timestamp":"\#(stamp)","type":"response_item","payload":{"type":"function_call"}}"#
        try Data((work + "\n").utf8).write(to: terminal)
        let closed = "UPDATE thread_turns SET completed_at=\(ended), started_at=\(ended - 5), rollout_byte_offset=0 WHERE thread_id='tui'"
        assert(sqlite3_exec(db, closed, nil, nil, nil) == SQLITE_OK)
        expect(.finished)
        try FileManager.default.removeItem(at: terminal)
        let head = String(repeating: " ", count: 500) + "\n"
        let question = #"{"type":"response_item","payload":{"type":"function_call","name":"request_user_input_async","call_id":"q"}}"#
        let reasoning = #"{"type":"response_item","payload":{"type":"reasoning"}}"#
        let history = head + question + "\n" + String(repeating: reasoning + "\n", count: 10500)
        try Data(history.utf8).write(to: desktop)
        let update = "UPDATE thread_turns SET status='inProgress', completed_at=NULL, started_at=\(Int(start)), rollout_byte_offset=501 WHERE thread_id='app'"
        assert(sqlite3_exec(db, update, nil, nil, nil) == SQLITE_OK)
        expect(.waiting)

        // A pending prompt may be the last visible log record even after the turn ends.
        try Data((question + "\n").utf8).write(to: desktop)
        assert(sqlite3_exec(db, "UPDATE thread_turns SET status='completed', completed_at=unixepoch() WHERE thread_id='app'", nil, nil, nil) == SQLITE_OK)
        expect(.finished)
        // Once the check mark expires, a completed desktop question must not mask the active CLI.
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-120)], ofItemAtPath: desktop.path)
        assert(sqlite3_exec(db, "UPDATE thread_turns SET completed_at=unixepoch()-60 WHERE thread_id='app'; UPDATE thread_turns SET status='inProgress', completed_at=NULL WHERE thread_id='tui'", nil, nil, nil) == SQLITE_OK)
        expect(.working)

        // Keep one monitor alive as the CLI asks a question and then completes.
        try Data((question + "\n").utf8).write(to: terminal)
        let asked = DispatchSemaphore(value: 0)
        let resolved = DispatchSemaphore(value: 0)
        let monitor = ActivityMonitor(roots: [.codex: root]) { states in
            if states[.codex] == .waiting { asked.signal() }
            if states[.codex] == .finished { resolved.signal() }
        }
        defer { monitor.stop() }
        monitor.enable([.codex])
        assert(asked.wait(timeout: .now() + 2) == .success)
        let finish = "UPDATE thread_turns SET status='completed', completed_at=unixepoch() WHERE thread_id='tui'"
        assert(sqlite3_exec(db, finish, nil, nil, nil) == SQLITE_OK)
        assert(resolved.wait(timeout: .now() + 5) == .success)
    }

    private static func desktopEvents() throws {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        func field(_ text: String) -> Data { Data([34, UInt8(text.utf8.count)]) + Data(text.utf8) }
        let time = field(ISO8601DateFormatter().string(from: now))
        let base = field("conversations") + field("updated_at") + time + field("needs_input")
        let live = base + Data([48]) + field("live_status")
        let done = live + Data([48]) + field("last_settled_at") + time
        let waiting = base + Data([84]) + field("live_status") + Data([48])
        assert(DesktopActivity.claude(live + field("running"))?.current(at: now) == .working)
        assert(DesktopActivity.claude(waiting)?.current(at: now) == .waiting)
        // Chromium Snappy literal block, followed by a copy of the prior time field.
        let literal = done.dropLast(time.count)
        let compressed = Data([255,17,2,UInt8(done.count),240,UInt8(literal.count-1)]) + literal
            + Data([UInt8((time.count-1)*4+2),UInt8(literal.count - base.range(of: time)!.lowerBound),0])
        assert(DesktopActivity.claude(compressed)?.current(at: now) == .finished)
        assert(DesktopActivity.claude(done)?.current(at: now.addingTimeInterval(21)) == .idle)
        assert(DesktopActivity.claude(Data([255,17,2,100,2,0,0])) == nil)
        assert(DesktopActivity.claude(Data(compressed.dropLast())) == nil)
        assert(Agent.claude.directories.contains(DesktopActivity.claudeCache))
        assert(Agent.gemini.directories.contains { $0.path.hasSuffix("/antigravity/brain") })
        let db = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: db) }
        var handle: OpaquePointer?
        assert(sqlite3_open(db.path, &handle) == SQLITE_OK)
        defer { sqlite3_close(handle) }
        let query = """
            CREATE TABLE conversation_summaries(status TEXT, not_fully_idle INT, last_modified_time TEXT,
                last_user_input_time TEXT, step_count INT, killed INT);
            INSERT INTO conversation_summaries VALUES('CASCADE_RUN_STATUS_RUNNING',1,datetime(1800000000,'unixepoch'),
                datetime(1800000000,'unixepoch'),3,0);
            """
        assert(sqlite3_exec(handle,query,nil,nil,nil) == SQLITE_OK)
        assert(DesktopActivity.gemini(db, now: now)?.state == .working)
        assert(sqlite3_exec(handle,"UPDATE conversation_summaries SET status='CASCADE_RUN_STATUS_IDLE',not_fully_idle=0",nil,nil,nil) == SQLITE_OK)
        assert(DesktopActivity.gemini(db, now: now)?.state == .idle)
        let later = now.addingTimeInterval(1200)
        assert(sqlite3_exec(handle,"UPDATE conversation_summaries SET last_modified_time=datetime(1800001200,'unixepoch')",nil,nil,nil) == SQLITE_OK)
        let lastInput = DesktopActivity.gemini(db, now: later)!.time
        assert(abs(lastInput.timeIntervalSince(now)) < 0.001)
    }
}
