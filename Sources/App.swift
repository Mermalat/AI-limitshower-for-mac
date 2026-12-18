// SPDX-License-Identifier: GPL-3.0-only
// Copyright (C) 2026 Mermalat

import AppKit
import SwiftUI
import Darwin

@MainActor
final class UsageStore: ObservableObject {
    let mascots = Dictionary(uniqueKeysWithValues: Agent.allCases.map { ($0, Mascot($0)) })
    @Published var codexTokens: TokenHistorySummary?
    @Published var claudeTokens: TokenHistorySummary?
    @Published var geminiTokens: TokenHistorySummary?
    @Published var copilotTokens: TokenHistorySummary?
    @Published var historyLoading = false
    @Published var codex: UsageSnapshot?
    @Published var claude: UsageSnapshot?
    @Published var gemini: UsageSnapshot?
    @Published var geminiError: Error?
    @Published var geminiLoading = false
    @Published private(set) var geminiVisible: Bool
    @Published var geminiExpanded = false
    private var geminiRevision = 0
    @Published var copilot: UsageSnapshot?
    @Published var copilotError: Error?
    @Published var copilotLoading = false
    @Published private(set) var copilotVisible: Bool
    @Published var copilotExpanded = false
    private var copilotRevision = 0
    var visibility: [Bool] { [codexVisible, claudeVisible, geminiVisible, copilotVisible] }
    var canHideProvider: Bool { visibility.filter { $0 }.count > 1 }
    @Published var codexError: Error?
    @Published var claudeError: Error?
    @Published var codexLoading = false
    @Published var claudeSigningIn = false
    @Published var claudeLoading = false
    @Published private(set) var claudeEnabled: Bool
    @Published private(set) var codexVisible: Bool
    @Published private(set) var claudeVisible: Bool
    @Published private(set) var codexExpanded = false
    @Published private(set) var claudeExpanded = false
    @Published private(set) var tokensVisible: Bool
    @Published private(set) var menuBarLimitsVisible: Bool
    @Published private(set) var language: AppLanguage
    private let defaults: UserDefaults
    private var codexRevision = 0
    private var claudeRevision = 0

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        tokensVisible = defaults.object(forKey: "tokensVisible") as? Bool ?? true
        menuBarLimitsVisible = defaults.object(forKey: "menuBarLimitsVisible") as? Bool ?? true
        language = AppLanguage(rawValue: defaults.string(forKey: "language") ?? "tr") ?? .tr
        claudeEnabled = defaults.bool(forKey: "claudeEnabled")
        codexVisible = defaults.object(forKey: "codexVisible") as? Bool ?? true
        claudeVisible = defaults.object(forKey: "claudeVisible") as? Bool ?? true
        let minutes = defaults.integer(forKey: "refreshMinutes")
        refreshMinutes = (1...10).contains(minutes) ? minutes : 5
        geminiVisible = defaults.object(forKey: "geminiVisible") as? Bool ?? (Providers.agyPath() != nil)
        copilotVisible = defaults.object(forKey: "copilotVisible") as? Bool ?? (Providers.copilotPath() != nil)
        if !visibility.contains(true) {
            codexVisible = true
            defaults.set(true, forKey: "codexVisible")
        }
    }

    func setGeminiVisible(_ visible: Bool) {
        guard visible != geminiVisible, visible || canHideProvider else { return }
        geminiVisible = visible
        geminiRevision += 1
        defaults.set(visible, forKey: "geminiVisible")
        if visible { refreshGemini(); refreshHistory() } else { gemini = nil; geminiError = nil; geminiTokens = nil }
        onChange?()
    }

    private func refreshGemini() {
        guard geminiVisible && !geminiLoading else { return }
        geminiLoading = true
        let revision = geminiRevision
        Task {
            let result = await Task.detached(priority: .utility) { try Providers.gemini() }.result
            geminiLoading = false
            if geminiVisible && revision == geminiRevision {
                switch result {
                case .success(let snapshot): gemini = snapshot; geminiError = nil
                case .failure(let error): geminiError = error
                }
            } else if geminiVisible {
                refreshGemini()
            }
            onChange?()
        }
    }

    func setCopilotVisible(_ visible: Bool) {
        guard visible != copilotVisible, visible || canHideProvider else { return }
        copilotVisible = visible
        copilotRevision += 1
        defaults.set(visible, forKey: "copilotVisible")
        if visible { refreshCopilot(); refreshHistory() } else { copilot = nil; copilotError = nil; copilotTokens = nil }
        onChange?()
    }

    private func refreshCopilot() {
        guard copilotVisible && !copilotLoading else { return }
        copilotLoading = true
        let revision = copilotRevision
        Task {
            let result = await Task.detached(priority: .utility) { try Providers.copilot() }.result
            copilotLoading = false
            if copilotVisible && revision == copilotRevision {
                switch result {
                case .success(let snapshot): copilot = snapshot; copilotError = nil
                case .failure(let error): copilotError = error
                }
            } else if copilotVisible {
                refreshCopilot()
            }
            onChange?()
        }
    }

    func setCodexVisible(_ visible: Bool) {
        guard visible != codexVisible, visible || canHideProvider else { return }
        codexVisible = visible
        codexRevision += 1
        defaults.set(visible, forKey: "codexVisible")
        if visible { refresh() } else { codex = nil; codexError = nil; codexTokens = nil }
        onChange?()
    }

    func setClaudeVisible(_ visible: Bool) {
        guard visible != claudeVisible, visible || canHideProvider else { return }
        claudeVisible = visible
        claudeRevision += 1
        defaults.set(visible, forKey: "claudeVisible")
        if visible { refresh() } else { claude = nil; claudeError = nil; claudeTokens = nil }
        onChange?()
    }
    @Published private(set) var refreshMinutes: Int
    var onChange: (() -> Void)?
    private var timer: Timer?
    private var claudeRetryAt = Date.distantPast
    private var lastManualRefresh = Date.distantPast

    func setCodexExpanded(_ expanded: Bool) {
        guard expanded != codexExpanded else { return }
        codexExpanded = expanded
        onChange?()
    }

    func setClaudeExpanded(_ expanded: Bool) {
        guard expanded != claudeExpanded else { return }
        claudeExpanded = expanded
        onChange?()
    }

    func setMenuBarLimitsVisible(_ visible: Bool) {
        guard visible != menuBarLimitsVisible else { return }
        menuBarLimitsVisible = visible
        defaults.set(visible, forKey: "menuBarLimitsVisible")
        onChange?()
    }

    func setTokensVisible(_ visible: Bool) {
        guard visible != tokensVisible else { return }
        tokensVisible = visible
        defaults.set(visible, forKey: "tokensVisible")
        if visible { refreshHistory() }
        onChange?()
    }

    func setLanguage(_ language: AppLanguage) {
        guard language != self.language else { return }
        self.language = language
        defaults.set(language.rawValue, forKey: "language")
        onChange?()
    }

    func start() {
        refresh()
        scheduleRefresh()
    }

    func setRefreshMinutes(_ minutes: Int) {
        guard (1...10).contains(minutes), minutes != refreshMinutes else { return }
        refreshMinutes = minutes
        defaults.set(minutes, forKey: "refreshMinutes")
        scheduleRefresh()
    }

    private func scheduleRefresh() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(refreshMinutes * 60), repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }

    private var historyPending = false

    private func refreshHistory() {
        guard tokensVisible else { return }
        guard !historyLoading else { historyPending = true; return }
        historyLoading = true
        let providers: [(HistoryProvider, Bool)] = [
            (.copilot, copilotVisible), (.gemini, geminiVisible), (.claude, claudeVisible), (.codex, codexVisible)
        ]
        let now = Date()
        Task {
            for (provider, visible) in providers where visible && tokensVisible && !historyPending {
                let result = await Task.detached(priority: .utility) { TokenHistory.read(provider, now: now) }.value
                guard tokensVisible && !historyPending else { break }
                switch provider {
                case .codex: if codexVisible { codexTokens = result }
                case .claude: if claudeVisible { claudeTokens = result }
                case .gemini: if geminiVisible { geminiTokens = result }
                case .copilot: if copilotVisible { copilotTokens = result }
                }
                onChange?()
            }
            historyLoading = false
            if historyPending { historyPending = false; refreshHistory() }
        }
    }

    func refresh(manual: Bool = false) {
        if manual {
            guard Date().timeIntervalSince(lastManualRefresh) >= 30 else { return }
            lastManualRefresh = Date()
        }
        refreshGemini()
        refreshCopilot()
        refreshHistory()
        if codexVisible && !codexLoading {
            codexLoading = true
            let revision = codexRevision
            Task {
                do {
                    let snapshot = try await Task.detached(priority: .utility) { try Providers.codex() }.value
                    if codexVisible && revision == codexRevision { codex = snapshot; codexError = nil }
                } catch {
                    if codexVisible && revision == codexRevision { codexError = error }
                }
                codexLoading = false
                onChange?()
            }
        }
        refreshClaude()
        onChange?()
    }

    private func refreshClaude() {
        if claudeVisible && claudeEnabled && !claudeSigningIn && !claudeLoading {
            claudeLoading = true
            let revision = claudeRevision
            let canPollServer = Date() >= claudeRetryAt
            Task {
                var serverError: Error?
                if canPollServer {
                    do {
                        let snapshot = try await Task.detached(priority: .utility) { try await Providers.claude() }.value
                        if claudeVisible && revision == claudeRevision { claude = snapshot; claudeError = nil }
                    } catch {
                        serverError = error
                        if claudeVisible && revision == claudeRevision, case UsageError.rateLimited(let date) = error {
                            claudeRetryAt = date
                        }
                    }
                } else {
                    serverError = UsageError.rateLimited(claudeRetryAt)
                }
                if let serverError {
                    let local = await Task.detached(priority: .utility) { Providers.desktopQuota() }.value
                    if claudeVisible && revision == claudeRevision {
                        applyClaudeFallback(local, serverError: serverError)
                    }
                }
                claudeLoading = false
                if claudeVisible && revision != claudeRevision { refreshClaude() }
                onChange?()
            }
        }
    }

    func openClaudeDesktop() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") else { return }
        NSWorkspace.shared.open(url)
        Task {
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            refreshClaude()
        }
    }

    func applyClaudeFallback(_ local: UsageSnapshot?, serverError: Error) {
        if let local, local.fetchedAt >= (claude?.fetchedAt ?? .distantPast) {
            claude = local
            claudeError = nil
        } else if claude?.fromClaudeDesktop == true {
            claudeError = UsageError.message("Eski veri")
        } else {
            claudeError = serverError
            if claude == nil, case .claudeSignInRequired = serverError as? UsageError { claudeExpanded = true }
        }
    }

    func signInClaude() {
        guard !claudeSigningIn else { return }
        claudeSigningIn = true
        onChange?()
        Task {
            do {
                try await Task.detached(priority: .userInitiated) { try Providers.signInClaude() }.value
                claudeError = nil
                claudeRetryAt = .distantPast
                claudeSigningIn = false
                refresh()
            } catch {
                claudeError = error
                claudeSigningIn = false
                onChange?()
            }
        }
    }

    func enableClaude() {
        claudeEnabled = true
        defaults.set(true, forKey: "claudeEnabled")
        refresh()
    }

}

private let codexAccent = Color(red: 0.18, green: 0.66, blue: 0.49)
private let claudeAccent = Color(red: 0.80, green: 0.47, blue: 0.34)

struct LimitsPanel: View {
    @ObservedObject var store: UsageStore
    private var language: AppLanguage { store.language }
    private var providerNames: String {
        let names = zip(["Codex", "Claude", "Gemini", "Copilot"], store.visibility).compactMap { $1 ? $0 : nil }
        return names.formatted(.list(type: .and).locale(language.locale))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.text("Kullanım durumu", language)).font(.system(size: 21, weight: .semibold))
                    Text(L10n.text("%@ · kalan kota", language, providerNames)).font(.system(size: 12)).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "gauge.with.dots.needle.50percent")
                    .font(.system(size: 25, weight: .light)).foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }

            if store.codexVisible {
                ProviderCard(mascot: store.mascots[.codex]!, expanded: store.codexExpanded, onToggle: { store.setCodexExpanded(!store.codexExpanded) }, language: language, accent: codexAccent, snapshot: store.codex,
                             error: store.codexError, loading: store.codexLoading, tokens: store.codexTokens, tokensVisible: store.tokensVisible,
                             usageURL: "https://chatgpt.com/codex/settings/usage")
            }

            if store.claudeVisible {
                if store.claudeEnabled {
                    ProviderCard(mascot: store.mascots[.claude]!, expanded: store.claudeExpanded, onToggle: { store.setClaudeExpanded(!store.claudeExpanded) }, language: language, accent: claudeAccent, snapshot: store.claude,
                                 error: store.claudeError, loading: store.claudeLoading, tokens: store.claudeTokens, tokensVisible: store.tokensVisible,
                                 usageURL: "https://claude.ai/settings/usage", signingIn: store.claudeSigningIn, onSignIn: { store.signInClaude() }, onOpenDesktop: { store.openClaudeDesktop() })
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 9) {
                            MascotLabel(mascot: store.mascots[.claude]!, language: language)
                            Spacer()
                            Text(L10n.text("Bağlı değil", language)).font(.system(size: 11)).foregroundStyle(.secondary)
                            ProviderArrow(name: "Claude", expanded: store.claudeExpanded, language: language) {
                                store.mascots[.claude]?.acknowledge()
                                store.setClaudeExpanded(!store.claudeExpanded)
                            }
                        }
                        if store.claudeExpanded {
                            VStack(alignment: .leading, spacing: 12) {
                                Text(L10n.text("Mevcut Claude Code oturumunla limitlerini göster. Bağlantı, oturum token’ını yalnızca Anthropic’in kullanım servisine gönderir.", language))
                                    .font(.system(size: 12)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                if store.tokensVisible {
                                    TokenUsageView(summary: store.claudeTokens, language: language, provider: "Claude Code").accentColor(claudeAccent)
                                }
                                Button(L10n.text("Claude bağlantısını etkinleştir", language)) { store.enableClaude() }
                                    .buttonStyle(.borderedProminent).tint(claudeAccent)
                            }
                        }
                    }.clipped().padding(16).background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
                }
            }

            if store.geminiVisible {
                ProviderCard(mascot: store.mascots[.gemini]!, expanded: store.geminiExpanded, onToggle: {
                    store.geminiExpanded.toggle()
                    store.onChange?()
                }, language: language, accent: .blue, snapshot: store.gemini,
                error: store.geminiError, loading: store.geminiLoading, tokens: store.geminiTokens, tokensVisible: store.tokensVisible,
                usageURL: nil)
            }

            if store.copilotVisible {
                ProviderCard(mascot: store.mascots[.copilot]!, expanded: store.copilotExpanded, onToggle: {
                    store.copilotExpanded.toggle()
                    store.onChange?()
                }, language: language, accent: .purple, snapshot: store.copilot,
                error: store.copilotError, loading: store.copilotLoading, tokens: store.copilotTokens, tokensVisible: store.tokensVisible,
                usageURL: "https://github.com/settings/copilot")
            }

            HStack(spacing: 6) {
                Image(systemName: "clock.arrow.circlepath")
                Menu {
                    Picker(L10n.text("Otomatik güncelleme", language), selection: Binding(
                        get: { store.refreshMinutes }, set: { store.setRefreshMinutes($0) })) {
                        ForEach(1...10, id: \.self) { minutes in
                            Text(L10n.text("%d dakika", language, minutes)).tag(minutes)
                        }
                    }
                } label: {
                    Text(L10n.text("%d dakikada bir güncellenir", language, store.refreshMinutes))
                }
                .menuStyle(.borderlessButton).fixedSize()
                .help(L10n.text("Otomatik güncelleme aralığını seç (1–10 dakika)", language))
                .accessibilityLabel(L10n.text("%d dakikada bir güncellenir", language, store.refreshMinutes))
                Spacer()
                Button { store.refresh(manual: true) } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(.borderless)
                .disabled((store.codexVisible && store.codexLoading) || (store.claudeVisible && store.claudeLoading) || (store.geminiVisible && store.geminiLoading)
                          || (store.copilotVisible && store.copilotLoading))
                .help(L10n.text("Şimdi yenile (en sık 30 saniyede bir)", language))
                .accessibilityLabel(L10n.text("Limitleri şimdi yenile", language))
                Menu {
                    Button(L10n.text(store.codexVisible ? "Codex’i kapat" : "Codex’i aç", language)) {
                        store.setCodexVisible(!store.codexVisible)
                    }.disabled(store.codexVisible && !store.canHideProvider)
                    Button(L10n.text(store.claudeVisible ? "Claude’u kapat" : "Claude’u aç", language)) {
                        store.setClaudeVisible(!store.claudeVisible)
                    }.disabled(store.claudeVisible && !store.canHideProvider)
                    Button(L10n.text(store.geminiVisible ? "Gemini’ı kapat" : "Gemini’ı aç", language)) {
                        store.setGeminiVisible(!store.geminiVisible)
                    }.disabled(store.geminiVisible && !store.canHideProvider)
                    Button(L10n.text(store.copilotVisible ? "Copilot’u kapat" : "Copilot’u aç", language)) {
                        store.setCopilotVisible(!store.copilotVisible)
                    }.disabled(store.copilotVisible && !store.canHideProvider)
                    Text(L10n.text("En az bir sağlayıcı açık kalmalı", language))
                    Divider()
                    Button(L10n.text(store.menuBarLimitsVisible ? "Menü çubuğundaki limitleri gizle" : "Menü çubuğundaki limitleri göster", language)) {
                        store.setMenuBarLimitsVisible(!store.menuBarLimitsVisible)
                    }
                    Button(L10n.text(store.tokensVisible ? "Token bölümünü kapat" : "Token bölümünü aç", language)) {
                        store.setTokensVisible(!store.tokensVisible)
                    }
                    Divider()
                    Picker(L10n.text("Dil", language), selection: Binding(
                        get: { store.language }, set: { store.setLanguage($0) })) {
                        ForEach(AppLanguage.allCases) { language in
                            Text(language.name).tag(language)
                        }
                    }
                    Divider()
                    Button(L10n.text("Çıkış", language)) { NSApp.terminate(nil) }.keyboardShortcut("q")
                } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).fixedSize()
                .accessibilityLabel(L10n.text("Uygulama menüsü", language))
            }.font(.system(size: 11)).foregroundStyle(.secondary)
        }
        .padding(20)
        .frame(width: 370)
    }
}

struct PanelContent: View {
    @ObservedObject var store: UsageStore

    var body: some View {
        ScrollView {
            LimitsPanel(store: store).fixedSize(horizontal: false, vertical: true)
        }.frame(width: 370)
            .transaction { $0.animation = nil }
    }
}

@MainActor
final class PanelController: NSHostingController<PanelContent> {
    private let store: UsageStore
    private let maximumHeight: CGFloat
    private let onResize: (NSSize) -> Void

    init(store: UsageStore, maximumHeight: CGFloat, onResize: @escaping (NSSize) -> Void) {
        self.store = store
        self.maximumHeight = maximumHeight
        self.onResize = onResize
        super.init(rootView: PanelContent(store: store))
        // AppKit owns the viewport size; SwiftUI must not retain an old minimum height.
        sizingOptions = []
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is unavailable") }

    func resizeToContent() {
        let measurement = NSHostingView(rootView: LimitsPanel(store: store))
        let height = min(ceil(measurement.fittingSize.height), maximumHeight)
        onResize(NSSize(width: 370, height: max(1, height)))
    }
}

private struct ProviderArrow: View {
    let name: String
    let expanded: Bool
    let language: AppLanguage
    let onToggle: () -> Void

    var body: some View {
        Button(action: onToggle) {
            Image(systemName: "chevron.down")
                .font(.system(size: 11, weight: .semibold))
                .rotationEffect(.degrees(expanded ? 180 : 0))
                .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeInOut(duration: 0.25), value: expanded)
                .padding(6).contentShape(Rectangle())
        }.buttonStyle(.plain)
            .accessibilityLabel(L10n.text(expanded ? "%@ ayrıntılarını kapat" : "%@ ayrıntılarını aç", language, name))
            .help(L10n.text(expanded ? "%@ ayrıntılarını kapat" : "%@ ayrıntılarını aç", language, name))
    }
}

private struct ProviderCard: View {
    let mascot: Mascot
    private var name: String { mascot.agent.rawValue }
    let expanded: Bool
    let onToggle: () -> Void
    let language: AppLanguage
    let accent: Color
    let snapshot: UsageSnapshot?
    let error: Error?
    let loading: Bool
    let tokens: TokenHistorySummary?
    let tokensVisible: Bool
    let usageURL: String?
    var signingIn = false
    var onSignIn: (() -> Void)? = nil
    var onOpenDesktop: (() -> Void)? = nil

    private var needsClaudeSignIn: Bool {
        if case .claudeSignInRequired = error as? UsageError { return true }
        return false
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 9) {
                MascotLabel(mascot: mascot, language: language)
                if let plan = snapshot?.plan {
                    Text(plan.capitalized).font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                        .padding(.horizontal, 6).padding(.vertical, 3).background(.quaternary, in: Capsule())
                }
                Spacer()
                if loading { ProgressView().controlSize(.small) }
                else if snapshot?.staleDesktopReading == true {
                    Text(L10n.text("Eski veri", language)).font(.system(size: 10, weight: .medium)).foregroundStyle(.orange)
                } else if snapshot?.fromClaudeDesktop == true && error == nil {
                    Text("Claude Desktop").font(.system(size: 10, weight: .medium)).foregroundStyle(.secondary)
                } else if error != nil {
                    Text(L10n.text(snapshot == nil ? "Bağlantı yok" : "Eski veri", language))
                        .font(.system(size: 10, weight: .medium)).foregroundStyle(.orange)
                } else {
                    Circle().fill(accent).frame(width: 6, height: 6).accessibilityLabel(L10n.text("Bağlı", language))
                }
                if !expanded, let remaining = snapshot?.remaining {
                    Text("\(Int(remaining.rounded()))%")
                        .font(.system(size: 13, weight: .semibold)).monospacedDigit().foregroundStyle(accent)
                }
                ProviderArrow(name: name, expanded: expanded, language: language) {
                    mascot.acknowledge()
                    onToggle()
                }
            }
            if expanded {
                VStack(alignment: .leading, spacing: 14) {
                    if let snapshot {
                        ForEach(snapshot.windows) { window in
                            WindowRow(window: window, language: language, accent: accent).opacity(error == nil ? 1 : 0.5)
                        }
                    } else if error == nil {
                        Text(L10n.text("Limitler okunuyor…", language)).font(.system(size: 12)).foregroundStyle(.secondary)
                    }
                    if let error {
                        Label(L10n.error(error, language), systemImage: "exclamationmark.circle")
                            .font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    if let onOpenDesktop, snapshot?.staleDesktopReading == true || needsClaudeSignIn,
                       NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.anthropic.claudefordesktop") != nil {
                        Button(L10n.text("Claude Desktop’ı aç ve yenile", language), action: onOpenDesktop)
                    }
                    if let onSignIn, signingIn || needsClaudeSignIn {
                        Button(L10n.text(signingIn ? "Tarayıcıda Claude girişini tamamla…" : "Claude’a yeniden giriş yap", language), action: onSignIn)
                            .disabled(signingIn)
                            .help(L10n.text("Giriş resmi Claude Code üzerinden açılır.", language))
                    }
                    if tokensVisible {
                        Divider()
                        TokenUsageView(summary: tokens, language: language, provider: name == "Claude" ? "Claude Code" : name == "Copilot" ? "Copilot CLI" : name).accentColor(accent)
                    }
                    HStack {
                        if let snapshot {
                            Text(L10n.text("Güncellendi: %@", language, snapshot.fetchedAt.formatted(Date.FormatStyle(date: snapshot.fromClaudeDesktop ? .abbreviated : .omitted, time: .shortened).locale(language.locale))))
                                .font(.system(size: 10)).foregroundStyle(.tertiary)
                        }
                        Spacer()
                        if let usageURL, let url = URL(string: usageURL) {
                            Link(destination: url) {
                                Image(systemName: "arrow.up.right.square").font(.system(size: 11))
                            }.foregroundStyle(.secondary).help(L10n.text("%@ kullanım sayfasını aç", language, name))
                                .accessibilityLabel(L10n.text("%@ kullanım sayfasını aç", language, name))
                        } else { Text("Antigravity · agy").font(.system(size: 10)).foregroundStyle(.secondary) }
                    }
                }
            }
        }.clipped().padding(16).background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
    }
}

private func tokenCost(_ usd: Double, hasPrice: Bool, partial: Bool, language: AppLanguage) -> String {
    guard hasPrice else { return "—" }
    let digits = usd > 0 && usd < 0.01 ? 4 : 2
    return (partial ? "≥ " : "") + usd.formatted(.currency(code: "USD").locale(language.locale)
        .precision(.fractionLength(digits)))
}

private struct TokenUsageView: View {
    let summary: TokenHistorySummary?
    let language: AppLanguage
    let provider: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.text("Son 7 gün · token kullanımı", language))
                .font(.system(size: 12, weight: .medium))
            Text(L10n.text("%@ · yalnızca yerel kayıtlar", language, provider))
                .font(.system(size: 10)).foregroundStyle(.secondary)
            Text(L10n.text("Masaüstü ve uzak oturumların tamamını kapsamayabilir.", language))
                .font(.system(size: 10)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if let summary, summary.available {
                if let date = summary.latestRecordAt {
                    Text(L10n.text("Son sayılan kullanım: %@", language,
                                   date.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(language.locale))))
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                } else {
                    Text(L10n.text("Son 7 gün için yerel kullanım kaydı yok.", language))
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
                if summary.records > 0 {
                    HStack {
                        Text(summary.tokens.formatted(.number.locale(language.locale).precision(.fractionLength(0))) + " tokens")
                            .monospacedDigit()
                        Spacer()
                        Text(tokenCost(summary.usd, hasPrice: summary.hasPrice, partial: summary.unpricedTokens > 0, language: language))
                            .monospacedDigit().fontWeight(.semibold)
                    }.font(.system(size: 13))
                    Text(L10n.text(provider == "Copilot CLI" ? "AI kredilerinin USD karşılığı · fatura değildir" : "Tahmini API karşılığı · fatura değildir", language))
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                    DailyTokenChart(days: summary.days, language: language)
                }
                if summary.unpricedTokens > 0 {
                    Text(L10n.text("Bazı modellerin fiyatı bilinmiyor; tutar eksik olabilir.", language))
                        .font(.system(size: 10)).foregroundStyle(.orange)
                }
                if summary.incomplete {
                    Text(L10n.text("Bazı yerel kayıtlar okunamadı; toplam eksik olabilir.", language))
                        .font(.system(size: 10)).foregroundStyle(.orange)
                }
            } else {
                Text(L10n.text(summary == nil ? "Token kullanımı hesaplanıyor…" : "Yerel kullanım kaydı bulunamadı.", language))
                    .font(.system(size: 11)).foregroundStyle(.secondary)
            }
        }.help(L10n.text(provider == "Copilot CLI" ? "AI kredilerinin USD karşılığı · fatura değildir" : "Bugün dahil son 7 gün, bu Mac’in yerel saatine göre. Standart API karşılığı; fatura değildir.", language))
    }
}

struct DailyTokenChart: View {
    let days: [DailyTokenUsage]
    let language: AppLanguage
    private var peak: Double { max(1, days.map(\.tokens).max() ?? 0) }

    var body: some View {
        VStack(spacing: 8) {
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(days) { day in
                    VStack(spacing: 5) {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.08))
                            RoundedRectangle(cornerRadius: 4).fill(Color.accentColor)
                                .frame(height: 90 * day.tokens / peak)
                        }.frame(height: 90)
                        Text(day.date.formatted(Date.FormatStyle().day().month(.twoDigits).locale(language.locale)))
                            .font(.system(size: 9)).lineLimit(1).minimumScaleFactor(0.7)
                    }.frame(maxWidth: .infinity)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(detail(day))
                        .help(detail(day))
                }
            }.padding(.top, 6)
            HStack {
                Text(L10n.text("Tarih", language)).frame(maxWidth: .infinity, alignment: .leading)
                Text("Tokens").frame(maxWidth: .infinity, alignment: .trailing)
                Text("USD").frame(width: 75, alignment: .trailing)
            }.foregroundStyle(.secondary)
            ForEach(days) { day in
                HStack {
                    Text(day.date.formatted(Date.FormatStyle().day().month(.abbreviated).locale(language.locale)))
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Text(day.tokens.formatted(.number.locale(language.locale).precision(.fractionLength(0))))
                        .frame(maxWidth: .infinity, alignment: .trailing)
                    Text(cost(day)).lineLimit(1).minimumScaleFactor(0.75).frame(width: 75, alignment: .trailing)
                }.monospacedDigit()
            }
        }.font(.system(size: 10))
    }

    private func cost(_ day: DailyTokenUsage) -> String {
        tokenCost(day.usd, hasPrice: day.hasPrice, partial: day.unpricedTokens > 0, language: language)
    }

    private func detail(_ day: DailyTokenUsage) -> String {
        day.date.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted).locale(language.locale))
            + " · " + day.tokens.formatted(.number.locale(language.locale).precision(.fractionLength(0)))
            + " tokens · " + cost(day)
    }
}

private struct WindowRow: View {
    let window: UsageWindow
    let language: AppLanguage
    let accent: Color
    private var color: Color { window.remaining <= 10 ? .red : window.remaining <= 30 ? .orange : accent }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline) {
                Text(L10n.windowTitle(window.title, language)).font(.system(size: 12, weight: .medium)).foregroundStyle(.secondary)
                Spacer()
                if let allowance = window.allowance {
                    Text(allowance).font(.system(size: 11)).monospacedDigit().foregroundStyle(.secondary)
                }
                Text(window.percentText).font(.system(size: 22, weight: .semibold, design: .rounded))
                    .monospacedDigit().foregroundStyle(color)
                Text(L10n.text("kaldı", language)).font(.system(size: 10)).foregroundStyle(.secondary)
            }
            GeometryReader { geometry in
                ZStack(alignment: .leading) {
                    Capsule().fill(color.opacity(0.13))
                    Capsule().fill(color).frame(width: geometry.size.width * window.remaining / 100)
                }
            }.frame(height: 5).accessibilityHidden(true)
            if let reset = window.reset {
                TimelineView(.periodic(from: .now, by: 60)) { context in
                    Text(reset > context.date ? L10n.text("Yenilenme: %@", language, reset.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(language.locale))) : L10n.text("Yenilenme zamanı geldi · güncelleme bekleniyor", language))
                        .font(.system(size: 10)).foregroundStyle(.tertiary)
                }
            }
        }.accessibilityElement(children: .combine)
            .help(L10n.text("Kullanılan: %d%%", language, Int(min(100, window.used).rounded())))
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var statusItems: [NSStatusItem] = []
    private weak var anchorButton: NSStatusBarButton?
    private let popover = NSPopover()
    private let store = UsageStore()
    private var sleepTimer: Timer?
    private var sleeping: [Mascot] = []
    private lazy var activityMonitor = ActivityMonitor(defaults: .standard) { [weak self] states in
        DispatchQueue.main.async {
            guard let self else { return }
            for (agent, mascot) in self.store.mascots {
                mascot.set(states[agent] ?? .idle, checked: states.checkmarks.contains(agent))
            }
            self.updateTitle()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        sleepTimer?.invalidate()
        activityMonitor.stop()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Prevent two menu items when the same app is opened twice.
        if NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "com.mermalat.TopBarClaudeCodexLimits").count > 1 {
            NSApp.terminate(nil)
            return
        }
        for agent in Agent.allCases {
            let mascot = store.mascots[agent]!
            mascot.onAcknowledge = { [weak self] in self?.activityMonitor.acknowledge(agent) }
            let name = agent.rawValue
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
            item.autosaveName = name
            item.isVisible = true
            if let button = item.button {
                button.image = mascot.image
                mascot.onFrame = { [weak button] image in button?.image = image }
                button.imageScaling = .scaleProportionallyDown
                button.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
                button.target = self
                button.action = #selector(togglePanel(_:))
            }
            statusItems.append(item)
        }
        popover.behavior = .transient
        // Animated viewport resizing conflicts with SwiftUI layout and can overlay card contents.
        popover.animates = false
        popover.delegate = self
        store.onChange = { [weak self] in self?.updateTitle() }
        store.start()
        updateTitle()
        togglePanel(nil)
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !popover.isShown { togglePanel(nil) }
        return true
    }

    // One low-frequency timer for all visible, resting mascots.
    private func updateSleep(_ visible: Set<Agent>) {
        sleeping = visible.compactMap { store.mascots[$0] }.filter { $0.state == .sleeping }
        guard !sleeping.isEmpty, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else {
            sleepTimer?.invalidate()
            sleepTimer = nil
            return
        }
        guard sleepTimer == nil else { return }
        let timer = Timer(timeInterval: 0.6, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self else { timer.invalidate(); return }
                self.sleeping.forEach { $0.advanceSleep() }
            }
        }
        timer.tolerance = 0.12
        sleepTimer = timer
        RunLoop.main.add(timer, forMode: .common)
    }

    private func updateTitle() {
        func text(_ snapshot: UsageSnapshot?, _ error: Error?) -> String {
            guard let remaining = snapshot?.remaining else { return "—" }
            return "\(Int(remaining.rounded()))%" + (error != nil || snapshot?.staleDesktopReading == true ? "!" : "")
        }
        let visibility = store.visibility
        let visible = Set(zip(Agent.allCases, visibility).compactMap { $1 ? $0 : nil })
        activityMonitor.enable(visible)
        updateSleep(visible)
        if popover.isShown, let anchorButton,
           let index = statusItems.firstIndex(where: { $0.button === anchorButton }), !visibility[index] {
            self.anchorButton = statusItems[visibility.firstIndex(of: true)!].button
            if let button = self.anchorButton {
                popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            }
        }
        for (index, provider) in [("Codex", store.codex, store.codexError),
                                   ("Claude", store.claude, store.claudeError),
                                   ("Gemini", store.gemini, store.geminiError),
                                   ("Copilot", store.copilot, store.copilotError)].enumerated() {
            let (name, snapshot, error) = provider
            let value = text(snapshot, error)
            statusItems[index].isVisible = visibility[index]
            let button = statusItems[index].button
            let mascot = store.mascots[Agent.allCases[index]]!
            let title = mascot.state.menuBarTitle(store.menuBarLimitsVisible ? value : nil, checked: mascot.showsCheckmark)
            button?.imagePosition = title.isEmpty ? .imageOnly : .imageLeading
            button?.title = title
            button?.toolTip = name == "Copilot" ? "GitHub Copilot · " + value : L10n.text("%@ · kısa dönem ve haftalık limitlerden en düşük kalan yüzde. ! = eski veri.", store.language, name)
            let status = mascot.state.label(store.language, checked: mascot.showsCheckmark)
            button?.toolTip?.append(" · " + status)
            button?.setAccessibilityLabel(L10n.text("%@ %@ kaldı", store.language, name, value) + " · " + status)
        }
        if popover.isShown {
            (popover.contentViewController as? PanelController)?.resizeToContent()
            positionPanelOnScreen()
        }
    }

    @objc private func togglePanel(_ sender: NSStatusBarButton?) {
        if let sender, let index = statusItems.firstIndex(where: { $0.button === sender }) {
            store.mascots[Agent.allCases[index]]?.acknowledge()
        }
        guard let button = sender ?? statusItems.first(where: { $0.isVisible })?.button else { return }
        if popover.isShown { popover.performClose(nil) }
        else {
            anchorButton = button
            guard let screen = button.window?.screen ?? NSScreen.main else { return }
            let maximum = screen.visibleFrame.height - 48
            let controller = PanelController(store: store, maximumHeight: maximum) { [weak self] size in
                self?.resizePanel(to: size)
            }
            popover.contentViewController = controller
            controller.resizeToContent()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        }
    }

    func popoverDidShow(_ notification: Notification) {
        positionPanelOnScreen()
    }

    private func resizePanel(to size: NSSize) {
        guard popover.contentSize != size else { return }
        popover.contentSize = size
    }

    private func positionPanelOnScreen() {
        guard let window = popover.contentViewController?.view.window,
              let button = anchorButton, let statusWindow = button.window,
              let screen = statusWindow.screen ?? NSScreen.main else { return }
        let anchor = statusWindow.convertToScreen(button.convert(button.bounds, to: nil))
        var frame = window.frame
        frame.origin.x = anchor.maxY >= screen.visibleFrame.maxY
            ? anchor.midX - frame.width / 2
            : screen.visibleFrame.maxX - frame.width - 8
        frame.origin.y = screen.visibleFrame.maxY - frame.height - 8
        window.setFrame(PanelPlacement.fit(frame, inside: screen.visibleFrame), display: true)
        if ProcessInfo.processInfo.environment["TOPBAR_VERIFY_PLACEMENT"] == "1" {
            precondition(screen.visibleFrame.contains(window.frame), "Panel ekran dışında kaldı")
            print("PANEL_OK frame=\(window.frame) visible=\(screen.visibleFrame) anchor=\(anchor)")
            fflush(stdout)
        }
    }
}

#if !TESTING
@main
enum TopBarApp {
    static func main() {
        signal(SIGPIPE, SIG_IGN)
        let application = NSApplication.shared
        application.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        application.delegate = delegate
        withExtendedLifetime(delegate) { application.run() }
    }
}

#endif
