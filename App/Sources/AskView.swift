import SwiftUI
import TravelKit

/// Ask AI about the trip. Suggestions come back as cards; nothing changes until you tap Apply.
struct AskView: View {
    @Environment(TripModel.self) private var model
    var openMoney: () -> Void = {}
    var openPacking: () -> Void = {}
    /// Opened from the AI tab's question field: the keyboard is ready. Nothing is sent until Send.
    var compose = false
    @State private var text = ""
    @State private var thinking = false
    @State private var forecast = false
    @FocusState private var focused: Bool

    let starters = [String(localized: "What's on day 3?"), String(localized: "Add a to-do to book car seats"), String(localized: "How much have we spent?"), String(localized: "Which documents are missing?")]

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    AskMoneyCard(openMoney: openMoney)
                    Button { forecast = true } label: { ForecastRow().card(radius: Theme.rLg) }.buttonStyle(.plain).accessibilityIdentifier("forecastEntry")
                    if model.chat.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Image(systemName: "sparkles").font(.system(size: 30)).foregroundStyle(Theme.blue).symbolEffect(.breathe)
                            Text("Ask about \(model.trip?.title ?? String(localized: "this trip"))").font(Theme.display(22)).foregroundStyle(Theme.ink)
                            Text("Plans, bookings, budget and documents are all in context. Suggested changes wait for your Apply.")
                                .font(Theme.small).foregroundStyle(Theme.muted)
                            FlowChips(items: starters) { s in send(s) }
                        }
                        .padding(.top, 8)
                    }
                    ForEach(model.chat) { m in bubble(m).id(m.id) }
                    if thinking {
                        HStack(spacing: 6) {
                            ForEach(0..<3) { i in
                                Circle().fill(Theme.muted).frame(width: 7, height: 7)
                                    .phaseAnimator([0.3, 1]) { c, p in c.opacity(p) } animation: { _ in .easeInOut(duration: 0.5).delay(Double(i) * 0.15) }
                            }
                        }
                        .padding(14).background(.white, in: .rect(cornerRadius: 18))
                        .id("thinking")
                        .transition(.scale(scale: 0.8, anchor: .bottomLeading).combined(with: .opacity))
                    }
                }
                .padding(16)
            }
            .onChange(of: model.chat.count) { withAnimation { proxy.scrollTo(model.chat.last?.id, anchor: .bottom) } }
            .onChange(of: thinking) { if thinking { withAnimation { proxy.scrollTo("thinking", anchor: .bottom) } } }
        }
        .scrollDismissesKeyboard(.interactively)
        .task {
            guard compose else { return }
            try? await Task.sleep(for: .milliseconds(500))
            focused = true
        }
        .screenBackground()
        .sheet(isPresented: $forecast) { ForecastView(openPacking: openPacking).environment(model) }
        .navigationTitle("Ask AI")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if !model.chat.isEmpty { Button("Clear") { withAnimation { model.chat = []; model.costTests = [] } } }
        }
        .safeAreaInset(edge: .bottom) { inputBar }
    }

    var inputBar: some View {
        HStack(spacing: 10) {
            TextField("Ask anything about the trip", text: $text, axis: .vertical)
                .lineLimit(1...4)
                .focused($focused)
                .padding(.horizontal, 16).padding(.vertical, 12)
                .accessibilityIdentifier("askField")
            Button { send(text) } label: {
                Image(systemName: "arrow.up").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    .frame(width: 36, height: 36).background(text.isEmpty ? Theme.line : Theme.blue, in: .circle)
            }
            .disabled(text.trimmingCharacters(in: .whitespaces).isEmpty || thinking)
            .padding(.trailing, 6)
            .accessibilityIdentifier("askSend")
        }
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 26))
        .padding(.horizontal, 12).padding(.bottom, 8)
    }

    func send(_ s: String) {
        let q = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty, !thinking else { return }
        text = ""
        // QA round D: the answer isn't hidden behind the keyboard, and one swipe closes the sheet.
        focused = false
        Task {
            withAnimation(Theme.spring) { thinking = true }
            await model.ask(q)
            withAnimation(Theme.spring) { thinking = false }
        }
    }

    @ViewBuilder
    func bubble(_ m: ChatMessage) -> some View {
        let mine = m.role == "user"
        VStack(alignment: mine ? .trailing : .leading, spacing: 8) {
            Text(LocalizedStringKey(m.content))
                .font(Theme.body)
                .foregroundStyle(mine ? .white : Theme.ink)
                .padding(.horizontal, 14).padding(.vertical, 10)
                .background(mine ? Theme.blue : .white, in: .rect(cornerRadius: 18))
                .textSelection(.enabled)
            if model.canEdit, !m.picks.isEmpty { PickTasks(message: m) }
            ForEach(Array(m.actions.enumerated()).filter { !(model.canEdit && $0.element.isPick) }, id: \.offset) { i, a in
                let done = m.applied.contains(i)
                HStack(spacing: 12) {
                    Image(systemName: a.symbol).foregroundStyle(Theme.blue)
                        .frame(width: 34, height: 34).background(Theme.soft, in: .rect(cornerRadius: 10))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(verbatim: a.title(in: model.full?.items ?? [])).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                        if !a.detail.isEmpty { Text(verbatim: a.detail).font(Theme.small).foregroundStyle(Theme.muted) }
                    }
                    .multilineTextAlignment(.leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("askAction")
                    Spacer(minLength: 0)
                    if done {
                        VStack(alignment: .trailing, spacing: 0) {
                            Label("Applied", systemImage: "checkmark.circle.fill").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.green)
                                .transition(.scale.combined(with: .opacity))
                            if model.canEdit, let undo = m.undo?[i], undo.possible(in: model.full?.items ?? []) {
                                Button("Undo") { Task { await model.takeBack(index: i, in: m) } }
                                    .font(.system(size: 14, weight: .semibold)).buttonStyle(.borderless)
                                    .frame(minWidth: 44, minHeight: 44)
                                    .accessibilityIdentifier("askUndo")
                            }
                        }
                    } else if model.canEdit {
                        Button("Apply") { Task { await model.apply(a, index: i, in: m) } }
                            .font(.system(size: 14, weight: .semibold))
                            .buttonStyle(.glassProminent)
                            .accessibilityIdentifier("applyAction")
                    }
                }
                .card(padding: 12)
                .sensoryFeedback(.success, trigger: done)
            }
        }
        .frame(maxWidth: .infinity, alignment: mine ? .trailing : .leading)
        .padding(mine ? .leading : .trailing, 40)
        .transition(.move(edge: .bottom).combined(with: .opacity))
    }
}

struct FlowChips: View {
    var items: [String]
    var tap: (String) -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(items, id: \.self) { s in
                Button { tap(s) } label: {
                    Text(s).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .glassEffect(.regular.interactive(), in: .capsule)
                }
                .buttonStyle(.press)
            }
        }
    }
}

// MARK: - AI settings

struct AISettingsView: View {
    @Environment(TripModel.self) private var model
    @State private var settings: AISettings?
    @State private var provider = "builtin"
    @State private var modelName = ""
    @State private var key = ""
    @State private var models: [String] = []
    @State private var saved = false
    @State private var error: String?

    var info: AIProviderInfo? { settings?.providers.first { $0.id == provider } }

    var body: some View {
        Form {
            if let settings {
                Section {
                    Picker("Provider", selection: $provider) { ForEach(settings.providers) { Text($0.label).tag($0.id) } }
                    if !models.isEmpty {
                        Picker("Model", selection: $modelName) { ForEach(models, id: \.self) { Text($0).tag($0) } }
                    } else {
                        TextField("Model", text: $modelName).textInputAutocapitalization(.never).autocorrectionDisabled()
                    }
                } footer: { Text("This is your own setting; it applies to Ask AI on every trip.") }
                if info?.needsKey == true {
                    Section {
                        SecureField(settings.hasKey && settings.provider == provider ? "Saved key \(settings.keyHint ?? "")" : "API key", text: $key)
                        if let u = info?.keyUrl, let url = URL(string: u) { Link("Get a key", destination: url) }
                        Button("Load models") { Task { await loadModels() } }
                    } header: { Text("API key") } footer: { Text("The key is stored encrypted on your Tripola server, never on this iPhone.") }
                }
                Section {
                    Button(saved ? "Saved" : "Save") { Task { await save() } }.disabled(modelName.isEmpty)
                    if settings.hasKey { Button("Forget my key", role: .destructive) { Task { await forget() } } }
                }
                if let error { Text(error).foregroundStyle(Theme.red) }
            } else {
                ProgressView()
            }
        }
        .navigationTitle("AI settings")
        .task { await load() }
        .onChange(of: provider) { _, p in
            models = []
            if p != settings?.provider { modelName = settings?.providers.first { $0.id == p }?.defaultModel ?? "" }
        }
    }

    func load() async {
        do {
            let s = try await model.service.aiSettings()
            settings = s; provider = s.provider ?? "builtin"; modelName = s.model ?? (s.providers.first { $0.id == provider }?.defaultModel ?? "")
        } catch { self.error = error.localizedDescription }
    }
    func loadModels() async {
        do { models = try await model.service.aiModels(provider: provider, key: key.isEmpty ? nil : key); if !models.contains(modelName) { modelName = models.first ?? modelName } }
        catch { self.error = error.localizedDescription }
    }
    func save() async {
        do { settings = try await model.service.saveAI(provider: provider, model: modelName, key: key.isEmpty ? nil : key); key = ""; withAnimation { saved = true } }
        catch { self.error = error.localizedDescription }
    }
    func forget() async {
        do { let s = try await model.service.forgetAI(); settings = s; provider = s.provider ?? "builtin" } catch { self.error = error.localizedDescription }
    }
}
