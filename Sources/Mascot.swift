// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import SwiftUI

@MainActor
final class Mascot: ObservableObject {
    private static let sheet = NSImage(contentsOf: Bundle.main.url(forResource: "Mascots", withExtension: "png")!)!
        .cgImage(forProposedRect: nil, context: nil, hints: nil)!
    let agent: Agent
    private let frames: [NSImage]
    private var timer: Timer?
    private var tick = 0
    private(set) var state: Activity = .idle
    @Published private(set) var showsCheckmark = false
    @Published private(set) var image: NSImage
    var onFrame: ((NSImage) -> Void)?
    var onAcknowledge: (() -> Void)?

    init(_ agent: Agent) {
        self.agent = agent
        let row = Agent.allCases.firstIndex(of: agent)!
        frames = (0..<(Self.sheet.width / 96)).map { column in
            let area = CGRect(x: column * 96, y: row * 96, width: 96, height: 96)
            return NSImage(cgImage: Self.sheet.cropping(to: area)!, size: NSSize(width: 21, height: 21))
        }
        image = frames[Activity.idle.frame(0)]
    }

    func acknowledge() {
        if showsCheckmark { onAcknowledge?() }
    }

    func set(_ activity: Activity, checked: Bool? = nil) {
        let visible = checked ?? activity.showsCheckmark
        if visible != showsCheckmark { showsCheckmark = visible }
        guard activity != state else { return }
        timer?.invalidate()
        timer = nil
        state = activity
        tick = 0
        let reduced = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if reduced && state == .finished { tick = 4 }
        showFrame()
        guard !reduced && (state.isWorking || state == .finished) else { return }
        let loop = Timer(timeInterval: 0.15, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.tick += 1
                self.showFrame()
                if self.state == .finished && self.tick >= 4 { timer.invalidate() }
            }
        }
        timer = loop
        RunLoop.main.add(loop, forMode: .common)
    }

    func advanceSleep() {
        guard state == .sleeping else { return }
        tick += 1
        showFrame()
    }

    private func showFrame() {
        image = frames[state.frame(tick)]
        onFrame?(image)
    }
}

struct MascotLabel: View {
    @ObservedObject var mascot: Mascot
    let language: AppLanguage

    var body: some View {
        HStack(spacing: 8) {
            Image(nsImage: mascot.image).resizable().interpolation(.high)
                .frame(width: 42, height: 42).accessibilityHidden(true)
            if mascot.showsCheckmark {
                Text("✓").font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.primary).accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(mascot.agent.rawValue).font(.system(size: 15, weight: .semibold))
                Text(L10n.text(mascot.state.title, language)).font(.system(size: 11, weight: .medium))
                    .accessibilityLabel(mascot.state.label(language, checked: mascot.showsCheckmark))
                    .foregroundStyle(color).lineLimit(1).minimumScaleFactor(0.74)
            }
        }
        .contentShape(Rectangle())
        .onTapGesture { mascot.acknowledge() }
        .accessibilityElement(children: .combine)
    }

    private var color: Color {
        switch mascot.state {
        case .working, .workingAndFinished: return .accentColor
        case .waiting: return .orange
        case .finished: return .green
        case .idle, .sleeping: return .secondary
        }
    }
}
