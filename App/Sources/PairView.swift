import SwiftUI
import TravelKit

/// Signed out: make an account, sign in with email and password, or connect with a one-time code
/// from the web app (Account → iPhone app). Same sky and plane as the intro: a clean left-aligned
/// title, soft filled fields with their icon on the right, one blue button, then the other ways in.
struct PairView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var code = ""
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var repeatPassword = ""
    @State private var showPassword = false
    @State private var signupOpen = true
    @FocusState private var field: Field?
    enum Field { case name, email, password, repeatPassword, code }
    @State private var server = ""
    @State private var busy = false
    @State private var error: String?
    @State private var showServer = false
    @State private var forgot = false
    @State private var mood: PlaneMascot.Mood = .idle
    @State private var cheer = 0
    @State private var moodTask: Task<Void, Never>?

    static let fill = Color(hex: 0xEDF1F7)

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                topBar
                hero
                header
                form.padding(.top, 24)

                if showServer {
                    TextField("Server", text: $server)
                        .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .padding(.horizontal, 18).frame(height: 52)
                        .background(Self.fill, in: .rect(cornerRadius: 16))
                        .padding(.top, 12)
                        .transition(.move(edge: .top).combined(with: .opacity))
                }

                if let error {
                    Label(error, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red)
                        .padding(.top, 12)
                        .transition(.opacity)
                }

                submitButton.padding(.top, 24)
                orDivider.padding(.vertical, 20)
                otherWays
                footer.padding(.top, 22)
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 32)
            .animation(Motion.soft, value: app.authMode)
            .animation(Motion.soft, value: showServer)
        }
        .scrollDismissesKeyboard(.interactively)
        .overlay(alignment: .top) {
            // Keeps scrolled fields from sliding under the clock and battery.
            GeometryReader { g in
                LinearGradient(colors: [Color(hex: 0xCFE3FF), Color(hex: 0xCFE3FF).opacity(0)], startPoint: .center, endPoint: .bottom)
                    .frame(height: g.safeAreaInsets.top + 16)
                    .offset(y: -g.safeAreaInsets.top)
            }
            .allowsHitTesting(false)
        }
        .background { sky }
        .preferredColorScheme(.light)
        .sheet(isPresented: $forgot) { ForgotPasswordView(server: server, email: email.trimmingCharacters(in: .whitespacesAndNewlines)) }
        .sensoryFeedback(.selection, trigger: app.authMode)
        .sensoryFeedback(.impact(weight: .medium), trigger: cheer)
        .onAppear {
            server = app.server
            play([(.wave, 1.6), (.idle, 0)])
        }
        .onChange(of: app.authMode) {
            error = nil
            play([(.fly, 0.7), (.idle, 0)])
        }
        .task {
            if let url = try? AppModel.serverURL(app.server).1 { signupOpen = await LiveService.signupOpen(server: url) }
            if !signupOpen && app.authMode == .register { app.authMode = .signIn }
        }
    }

    // MARK: Sky, top bar and the plane

    var sky: some View {
        ZStack(alignment: .top) {
            OnboardingView.background
            LinearGradient(colors: [Color(hex: 0xCFE3FF), Color(hex: 0xE6F0FF), OnboardingView.background], startPoint: .top, endPoint: .center)
            SkyClouds().frame(height: 300)
        }
        .ignoresSafeArea()
    }

    var topBar: some View {
        HStack {
            square("chevron.left", label: String(localized: "What is Travel?"), id: "replayIntro", filled: true) { withAnimation { app.introSeen = false } }
            Spacer()
            square("server.rack", label: showServer ? String(localized: "Hide server") : String(localized: "Change server"), id: "serverToggle", filled: false) {
                showServer.toggle()
            }
        }
        .padding(.top, 8)
    }

    func square(_ symbol: String, label: String, id: String, filled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
                .foregroundStyle(filled ? .white : Theme.ink)
                .frame(width: 44, height: 44)
                .background(filled ? Theme.ink : .white, in: .rect(cornerRadius: 14))
                .shadow(color: .black.opacity(filled ? 0.18 : 0.06), radius: 10, y: 4)
        }
        .buttonStyle(PressStyle(scale: 0.92))
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }

    /// The mascot cruising in from a pin on the left, along a dotted route.
    var hero: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let start = CGPoint(x: w * 0.06, y: h * 0.82), end = CGPoint(x: w * 0.6, y: h * 0.5)
            ZStack(alignment: .topLeading) {
                Path { p in
                    p.move(to: start)
                    p.addQuadCurve(to: end, control: CGPoint(x: w * 0.26, y: h * 0.05))
                }
                .stroke(Theme.blue.opacity(0.3), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [1, 9]))
                Image(systemName: "mappin.circle.fill").font(.system(size: 22)).foregroundStyle(Theme.blue, Color.white)
                    .position(start)
                PlaneMascot(mood: mood, cheer: cheer, size: 118)
                    .contentShape(.rect)
                    .onTapGesture {
                        cheer += 1
                        play([(.cheer, 1.2), (.idle, 0)])
                    }
                    .position(x: w * 0.74, y: h * 0.48)
            }
        }
        .frame(height: 150)
        .accessibilityHidden(true)
    }

    var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 32, weight: .bold)).kerning(-0.7).foregroundStyle(Theme.ink)
                .contentTransition(.opacity)
            Text(subtitle).font(Theme.body).lineSpacing(2).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var title: String {
        switch app.authMode { case .register: String(localized: "Create account"); case .signIn: String(localized: "Welcome back"); case .code: String(localized: "Connect this iPhone") }
    }

    var subtitle: String {
        switch app.authMode {
        case .register: String(localized: "Free for you and the family. Your trips, bookings and budget, ready for take-off.")
        case .signIn: String(localized: "Sign in with the email and password you use on the Travel website.")
        case .code: String(localized: "On the Travel website, open Account → iPhone app → Connect iPhone, then type the 8-character code.")
        }
    }

    // MARK: Forms

    @ViewBuilder
    var form: some View {
        VStack(spacing: 12) {
            switch app.authMode {
            case .register:
                input(String(localized: "Full name"), text: $name, field: .name, icon: "person", id: "regName").textContentType(.name)
                input(String(localized: "Email address"), text: $email, field: .email, icon: "envelope", id: "email")
                    .textContentType(.emailAddress).keyboardType(.emailAddress)
                passwordInput(String(localized: "Password (10+ characters)"), text: $password, field: .password, id: "password").textContentType(.newPassword)
                passwordInput(String(localized: "Repeat the password"), text: $repeatPassword, field: .repeatPassword, id: "password2").textContentType(.newPassword)
                if !repeatPassword.isEmpty && repeatPassword != password {
                    Text("The passwords don't match yet.").font(Theme.small).foregroundStyle(Theme.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            case .signIn:
                input(String(localized: "Email address"), text: $email, field: .email, icon: "envelope", id: "email")
                    .textContentType(.username).keyboardType(.emailAddress)
                passwordInput(String(localized: "Password"), text: $password, field: .password, id: "password").textContentType(.password)
                Button("Forgot password?") { field = nil; forgot = true }
                    .font(.system(size: 14, weight: .medium))
                    .tint(Theme.blue)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .accessibilityIdentifier("forgotPassword")
            case .code:
                TextField("XXXX-XXXX", text: $code)
                    .font(.system(size: 28, weight: .semibold, design: .monospaced))
                    .multilineTextAlignment(.center)
                    .textInputAutocapitalization(.characters)
                    .autocorrectionDisabled()
                    .focused($field, equals: .code)
                    .frame(height: 72)
                    .background(field == .code ? Color.white : Self.fill, in: .rect(cornerRadius: 18))
                    .overlay(RoundedRectangle(cornerRadius: 18).stroke(field == .code ? Theme.blue : .clear, lineWidth: 1.5))
                    .accessibilityIdentifier("pairCode")
                    .onChange(of: code) { _, v in
                        let clean = String(v.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(8))
                        let formatted = clean.count > 4 ? String(clean.prefix(4)) + "-" + String(clean.dropFirst(4)) : clean
                        if formatted != v { code = formatted }
                    }
            }
        }
        .transition(.opacity.combined(with: .offset(y: 8)))
    }

    func input(_ label: String, text: Binding<String>, field f: Field, icon: String, id: String) -> some View {
        box(f, icon: icon) {
            TextField(label, text: text)
                .textInputAutocapitalization(f == .name ? .words : .never)
                .autocorrectionDisabled()
                .focused($field, equals: f)
                .submitLabel(next(after: f) == nil ? .go : .next)
                .onSubmit { advance(from: f) }
                .accessibilityIdentifier(id)
        }
    }

    func passwordInput(_ label: String, text: Binding<String>, field f: Field, id: String) -> some View {
        box(f, icon: nil) {
            Group {
                if showPassword { TextField(label, text: text) } else { SecureField(label, text: text) }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($field, equals: f)
            .submitLabel(next(after: f) == nil ? .go : .next)
            .onSubmit { advance(from: f) }
            .accessibilityIdentifier(id)
            Button { showPassword.toggle() } label: {
                Image(systemName: showPassword ? "eye" : "eye.slash").frame(width: 28, height: 28)
            }
            .buttonStyle(.plain)
            .foregroundStyle(field == f ? Theme.blue : Theme.muted.opacity(0.7))
            .accessibilityLabel(showPassword ? "Hide password" : "Show password")
        }
    }

    /// A soft grey field that turns white with a blue edge while you type in it.
    func box<C: View>(_ f: Field, icon: String?, @ViewBuilder content: () -> C) -> some View {
        let on = field == f
        return HStack(spacing: 12) {
            content()
            if let icon { Image(systemName: icon).foregroundStyle(on ? Theme.blue : Theme.muted.opacity(0.7)).accessibilityHidden(true) }
        }
        .font(.system(size: 16))
        .padding(.horizontal, 18).frame(height: 56)
        .background(on ? Color.white : Self.fill, in: .rect(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).stroke(on ? Theme.blue : .clear, lineWidth: 1.5))
        .shadow(color: on ? Theme.blue.opacity(0.12) : .clear, radius: 10, y: 4)
        .animation(Motion.follow, value: on)
    }

    // MARK: Buttons

    var submitButton: some View {
        Button {
            field = nil
            Task { await submit() }
        } label: {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(.white) }
                Text(busy ? busyTitle : submitTitle).contentTransition(.opacity)
                if !busy { Image(systemName: submitSymbol) }
            }
            .font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity).frame(height: 56)
            .background(Theme.blue.opacity(ready || busy ? 1 : 0.45), in: .rect(cornerRadius: 18))
            .shadow(color: Theme.blue.opacity(ready ? 0.28 : 0), radius: 14, y: 8)
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .disabled(!ready || busy)
        .animation(Motion.soft, value: ready)
        .accessibilityIdentifier(app.authMode == .code ? "pairConnect" : "authSubmit")
    }

    var orDivider: some View {
        HStack(spacing: 12) {
            Rectangle().fill(Theme.line).frame(height: 1)
            Text("or continue with").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.muted).fixedSize()
            Rectangle().fill(Theme.line).frame(height: 1)
        }
    }

    var otherWays: some View {
        HStack(spacing: 12) {
            if app.authMode == .code {
                way(String(localized: "Email"), symbol: "envelope.fill", tint: Theme.blue, id: "useEmail") { app.authMode = .signIn }
            } else {
                way(String(localized: "A code"), symbol: "qrcode", tint: Theme.blue, id: "useCode") { app.authMode = .code }
            }
            way(String(localized: "The demo"), symbol: "sparkles", tint: Theme.orange, id: "tryDemo") { withAnimation { app.startDemo() } }
        }
    }

    func way(_ title: String, symbol: String, tint: Color, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            }
            .frame(maxWidth: .infinity).frame(height: 52)
            .background(.white, in: .rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).stroke(Theme.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.04), radius: 8, y: 3)
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .accessibilityIdentifier(id)
    }

    @ViewBuilder
    var footer: some View {
        HStack(spacing: 4) {
            if app.authMode == .register {
                Text("Already have an account?").foregroundStyle(Theme.muted)
                Button("Sign in") { app.authMode = .signIn }.accessibilityIdentifier("toSignIn")
            } else if signupOpen {
                Text("New to Travel?").foregroundStyle(Theme.muted)
                Button("Create account") { app.authMode = .register }.accessibilityIdentifier("toRegister")
            } else if app.authMode == .code {
                Text("Have a password?").foregroundStyle(Theme.muted)
                Button("Sign in") { app.authMode = .signIn }.accessibilityIdentifier("toSignIn")
            }
        }
        .font(.system(size: 15))
        .fontWeight(.medium)
        .tint(Theme.blue)
        .frame(maxWidth: .infinity)
    }

    // MARK: Logic

    var submitTitle: String { switch app.authMode { case .register: String(localized: "Create account"); case .signIn: String(localized: "Sign in"); case .code: String(localized: "Connect") } }
    var submitSymbol: String { switch app.authMode { case .register: "airplane.departure"; case .signIn: "airplane"; case .code: "link" } }
    var busyTitle: String { switch app.authMode { case .register: String(localized: "Creating your account…"); case .signIn: String(localized: "Signing in…"); case .code: String(localized: "Connecting…") } }
    var emailOK: Bool { email.contains("@") && email.contains(".") }
    var ready: Bool {
        switch app.authMode {
        case .register: !name.trimmingCharacters(in: .whitespaces).isEmpty && emailOK && password.count >= 10 && password == repeatPassword
        case .signIn: emailOK && !password.isEmpty
        case .code: code.count == 9
        }
    }

    /// Return moves down the form; on the last field it submits.
    func next(after f: Field) -> Field? {
        switch (app.authMode, f) {
        case (.register, .name): .email
        case (_, .email): .password
        case (.register, .password): .repeatPassword
        default: nil
        }
    }

    func advance(from f: Field) {
        if let n = next(after: f) { field = n } else { field = nil; if ready { Task { await submit() } } }
    }

    /// Plays mood steps in order; each step lasts its seconds, the last one stays.
    func play(_ steps: [(PlaneMascot.Mood, Double)]) {
        moodTask?.cancel()
        guard !reduceMotion else { mood = .idle; return }
        moodTask = Task { @MainActor in
            for (m, seconds) in steps {
                mood = m
                guard seconds > 0 else { return }
                try? await Task.sleep(for: .seconds(seconds))
                if Task.isCancelled { return }
            }
        }
    }

    func submit() async {
        busy = true; error = nil
        play([(.fly, 0)])
        defer { busy = false }
        let at = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        do {
            switch app.authMode {
            case .register: try await app.register(server: server, name: name.trimmingCharacters(in: .whitespaces), email: at, password: password)
            case .signIn: try await app.signIn(server: server, email: at, password: password)
            case .code: try await app.pair(server: server, code: code)
            }
            cheer += 1
        } catch {
            withAnimation { self.error = error.localizedDescription }
            play([(.idle, 0)])
        }
    }
}
