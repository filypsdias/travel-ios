import SwiftUI
import AuthenticationServices
import CryptoKit
import TravelKit

/// Signed out: make an account, sign in with email and password, or connect with a one-time code
/// from the web app (Account → iPhone app). The form is a white boarding pass with the plane mascot
/// sitting on its top edge: its eyes follow the email as you type, its wing covers its eyes while you
/// type a password (one eye peeks if you show it), it looks worried on an error and hops when you're in.
/// The pass's tear-off stub switches between signing in and creating an account. Sign in with Apple sits under it.
struct PairView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var code = ""
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var signupOpen = true
    @State private var acceptedTerms = false
    @FocusState private var field: Field?
    enum Field { case name, email, password, code }
    @State private var server = ""
    @State private var busy = false
    @State private var done = false
    @State private var error: String?
    /// The error came from Sign in with Apple or Google, so the email and password fields aren't the problem.
    @State private var appleError = false
    @State private var showServer = false
    @State private var forgot = false
    @State private var mood: PlaneMascot.Mood = .idle
    @State private var cheer = 0
    @State private var shake = 0
    @State private var moodTask: Task<Void, Never>?
    /// The raw nonce of the Sign in with Apple request in flight; Apple gets its SHA-256.
    @State private var appleNonce = ""
    @Environment(\.webAuthenticationSession) private var webAuth

    static let fill = Color(hex: 0xF3F5FA)
    static let minPassword = 10
    /// The floating label stands in for the placeholder, so the fields have none of their own.
    static let noPrompt = ""

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                topBar
                VStack(spacing: -44) {
                    PlaneMascot(mood: pose, cheer: cheer, shake: shake, gaze: gaze, size: 168)
                        .contentShape(.rect)
                        .onTapGesture {
                            cheer += 1
                            play([(.cheer, 1.2), (.idle, 0)])
                        }
                        .zIndex(1)
                    card
                }
                .padding(.top, 6)

                moreWays.padding(.top, 20)
                // Only for someone running their own copy, who joins with a code from it: never on the sign-up form.
                if app.authMode == .code { serverChoice }
            }
            .padding(.horizontal, 20)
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
        .sensoryFeedback(.error, trigger: shake)
        .onAppear {
            server = app.server
            play([(.wave, 1.6), (.idle, 0)])
        }
        .onChange(of: app.authMode) {
            error = nil; done = false
            play([(.fly, 0.7), (.idle, 0)])
        }
        // Typing again clears the error, so the mascot stops worrying.
        .onChange(of: email) { if error != nil { withAnimation { error = nil } } }
        .onChange(of: password) { if error != nil { withAnimation { error = nil } } }
        .task {
            if let url = try? AppModel.serverURL(app.server).1 { signupOpen = await LiveService.signupOpen(server: url) }
            if !signupOpen && app.authMode == .register { app.authMode = .signIn }
        }
    }

    /// What the mascot does right now: the form wins over the little scripted moods (waving hello, flying between forms).
    var pose: PlaneMascot.Mood {
        if done { return .cheer }
        if field == .password { return showPassword ? .peek : .shy }
        if error != nil { return .sad }
        if field == .email || field == .name || field == .code { return .look }
        return mood
    }

    var gaze: Double {
        let text = field == .name ? name : field == .code ? code : email
        return min(1, Double(text.count) / 28)
    }

    // MARK: Sky and top bar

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
            square("chevron.left", label: String(localized: "What is Tripola?"), id: "replayIntro", filled: true) { withAnimation { app.introSeen = false } }
            Spacer()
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

    // MARK: The boarding pass

    var card: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                // With sign-up closed there is only one form, so no tabs to switch between.
                if app.authMode != .code && signupOpen {
                    segmented
                }
                header.padding(.top, app.authMode == .code || !signupOpen ? 4 : 20)
                if app.authMode == .signIn && !signupOpen {
                    Text("New registrations are currently closed.")
                        .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                        .accessibilityIdentifier("signupClosed")
                }
                // UX 09C: says what happens next, without naming the trip before the code is checked.
                if app.pendingJoin != nil {
                    Label("Sign in and we'll show the trip you were invited to.", systemImage: "envelope.open")
                        .font(.footnote.weight(.semibold)).foregroundStyle(Theme.ink).padding(.top, 10)
                        .accessibilityIdentifier("pendingJoinNote")
                }
                if app.authMode == .register { termsConsent.padding(.top, 16) }
                // The quickest way in comes first, so nobody has to scroll to find it.
                if app.authMode != .code {
                    appleButton.padding(.top, 20)
                    googleButton.padding(.top, 12)
                    orDivider.padding(.top, 18)
                }
                form.padding(.top, app.authMode == .code ? 22 : 16)

                if let error {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(Self.errorInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14).padding(.vertical, 11)
                        .background(Color(hex: 0xFFF0F3), in: .rect(cornerRadius: 14))
                        .padding(.top, 12)
                        .transition(.opacity.combined(with: .offset(y: -4)))
                        .accessibilityIdentifier("authError")
                }

                if app.authMode == .signIn {
                    Button("Forgot password?") { field = nil; forgot = true }
                        .font(.system(size: 14, weight: .semibold))
                        .tint(Self.link)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.top, 12)
                        .accessibilityIdentifier("forgotPassword")
                }

                submitButton.padding(.top, 18)


            }
            .padding(.horizontal, 22)
            .padding(.top, 48)
            .padding(.bottom, 22)

            stub
        }
        .background {
            Ticket(stub: Self.stubHeight)
                .fill(.white, style: FillStyle(eoFill: true))
                .shadow(color: Theme.ink.opacity(0.04), radius: 1, y: 1)
                .shadow(color: Theme.ink.opacity(0.14), radius: 30, y: 18)
        }
        .animation(Motion.soft, value: error)
        .animation(Motion.soft, value: app.authMode)
    }

    static let stubHeight: CGFloat = 58
    static let link = Color(hex: 0x0062C4)
    static let errorInk = Color(hex: 0xC7254E)
    static let success = Color(hex: 0x16703A)

    /// Sign in | Create account, with a white pill that slides between them.
    @Namespace private var segment
    var segmented: some View {
        HStack(spacing: 0) {
            ForEach([AppModel.AuthMode.signIn, .register], id: \.self) { m in
                let on = app.authMode == m
                Button {
                    app.authMode = m
                } label: {
                    Text(m.label)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(on ? Theme.ink : Theme.muted)
                        .lineLimit(1).minimumScaleFactor(0.8)
                        .frame(maxWidth: .infinity).frame(height: 36)
                        .background {
                            if on {
                                Capsule().fill(.white)
                                    .shadow(color: Theme.ink.opacity(0.16), radius: 6, y: 2)
                                    .matchedGeometryEffect(id: "pill", in: segment)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(on ? .isSelected : [])
                .accessibilityIdentifier(m == .signIn ? "segSignIn" : "segRegister")
            }
        }
        .padding(4)
        .background(Self.fill, in: .capsule)
        .frame(maxWidth: 290)
        .animation(.interpolatingSpring(stiffness: 420, damping: 34), value: app.authMode)
    }

    private var termsConsent: some View {
        VStack(spacing: 8) {
            Toggle("I agree to the Terms of Use and Privacy Policy.", isOn: $acceptedTerms)
                .font(.system(size: 14))
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("registerTerms")
            HStack(spacing: 16) {
                Link("Terms of Use", destination: Legal.url("terms"))
                Link("Privacy policy", destination: Legal.url("privacy"))
            }
            .font(.system(size: 13, weight: .semibold))
        }
    }

    var header: some View {
        VStack(spacing: 6) {
            Text(title).font(.system(size: 26, weight: .heavy)).kerning(-0.6).foregroundStyle(Theme.ink)
                .contentTransition(.opacity)
            Text(subtitle).font(.system(size: 15)).lineSpacing(1.5).foregroundStyle(Theme.muted)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .contentTransition(.opacity)
        }
        .frame(maxWidth: .infinity)
    }

    var title: String {
        switch app.authMode { case .register: String(localized: "Create your account"); case .signIn: String(localized: "Welcome back"); case .code: String(localized: "Connect this iPhone") }
    }

    var subtitle: String {
        switch app.authMode {
        case .register: String(localized: "Free for you and the family. Your trips, bookings and budget, ready for take-off.")
        case .signIn: String(localized: "Sign in with the email and password you use on the Tripola website.")
        case .code: String(localized: "On the Tripola website, open Account → iPhone app → Connect iPhone, then type the 8-character code.")
        }
    }

    /// The torn-off stub under the dashed perforation: switch to the other form.
    var stub: some View {
        VStack(spacing: 0) {
            PassPerforation().stroke(Theme.line, style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
                .frame(height: 2)
                .padding(.horizontal, 22)
            HStack(spacing: 8) {
                Image(systemName: "airplane").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.blue).accessibilityHidden(true)
                Group {
                    if app.authMode == .register {
                        Text("Already have an account?").foregroundStyle(Theme.muted)
                        Spacer(minLength: 6)
                        Button("Sign in") { app.authMode = .signIn }.accessibilityIdentifier("toSignIn")
                    } else if app.authMode == .code {
                        Text("Have a password?").foregroundStyle(Theme.muted)
                        Spacer(minLength: 6)
                        Button("Sign in") { app.authMode = .signIn }.accessibilityIdentifier("toSignIn")
                    } else if signupOpen {
                        Text("New to Tripola?").foregroundStyle(Theme.muted)
                        Spacer(minLength: 6)
                        Button("Create account") { app.authMode = .register }.accessibilityIdentifier("toRegister")
                    } else {
                        Text("Plans, maps and checklists for every trip.").foregroundStyle(Theme.muted)
                        Spacer(minLength: 0)
                    }
                }
                .lineLimit(1).minimumScaleFactor(0.8)
            }
            .font(.system(size: 14, weight: .medium))
            .fontWeight(.semibold)
            .tint(Self.link)
            .padding(.horizontal, 22)
            .frame(height: Self.stubHeight - 2)
        }
    }

    // MARK: Forms

    @ViewBuilder
    var form: some View {
        VStack(spacing: 12) {
            switch app.authMode {
            case .register:
                input(String(localized: "Your name"), text: $name, field: .name, icon: "person", id: "regName").textContentType(.name)
                input(String(localized: "Email address"), text: $email, field: .email, icon: "envelope", id: "email")
                    .textContentType(.emailAddress).keyboardType(.emailAddress)
                passwordInput(String(localized: "Password (10+ characters)"), text: $password, id: "password").textContentType(.newPassword)
                Runway(length: password.count, min: Self.minPassword).padding(.top, 2)
            case .signIn:
                input(String(localized: "Email address"), text: $email, field: .email, icon: "envelope", id: "email")
                    .textContentType(.username).keyboardType(.emailAddress)
                passwordInput(String(localized: "Password"), text: $password, id: "password").textContentType(.password)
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
        box(f, label: label, icon: icon, filled: !text.wrappedValue.isEmpty) {
            TextField(Self.noPrompt, text: text)
                .textInputAutocapitalization(f == .name ? .words : .never)
                .autocorrectionDisabled()
                .focused($field, equals: f)
                .submitLabel(next(after: f) == nil ? .go : .next)
                .onSubmit { advance(from: f) }
                .accessibilityLabel(label)
                .accessibilityIdentifier(id)
        } trailing: {
            EmptyView()
        }
    }

    func passwordInput(_ label: String, text: Binding<String>, id: String) -> some View {
        box(.password, label: label, icon: "lock", filled: !text.wrappedValue.isEmpty) {
            Group {
                if showPassword { TextField(Self.noPrompt, text: text) } else { SecureField(Self.noPrompt, text: text) }
            }
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($field, equals: .password)
            .submitLabel(.go)
            .onSubmit { advance(from: .password) }
            .accessibilityLabel(label)
            .accessibilityIdentifier(id)
        } trailing: {
            Button {
                showPassword.toggle()
                // Swapping the secure field for a plain one drops focus; keep typing where you were.
                if field != .password { field = .password }
            } label: {
                Image(systemName: showPassword ? "eye.slash" : "eye").font(.system(size: 17)).frame(width: 40, height: 40)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Theme.muted)
            .accessibilityLabel(showPassword ? String(localized: "Hide password") : String(localized: "Show password"))
            .accessibilityIdentifier("togglePassword")
        }
    }

    /// A soft grey field with its icon on the left and a label that rides up once you type; white with a blue edge while active.
    func box<C: View, T: View>(_ f: Field, label: String, icon: String, filled: Bool, @ViewBuilder content: () -> C, @ViewBuilder trailing: () -> T) -> some View {
        let on = field == f
        let up = on || filled
        let bad = error != nil && !appleError && (f == .password || f == .email)
        return HStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 17))
                .foregroundStyle(bad ? Self.errorInk : on ? Theme.blue : Theme.muted.opacity(0.8))
                .frame(width: 20)
                .accessibilityHidden(true)
            ZStack(alignment: .leading) {
                Text(label)
                    .font(.system(size: up ? 11.5 : 15.5, weight: up ? .semibold : .regular))
                    .foregroundStyle(bad ? Self.errorInk : up && on ? Self.link : Theme.muted)
                    .lineLimit(1)
                    .offset(y: up ? -12 : 0)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
                content()
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(Theme.ink)
                    .offset(y: up ? 8 : 0)
            }
            trailing()
        }
        .padding(.leading, 16).padding(.trailing, 6)
        .frame(height: 58)
        .background(bad ? Color(hex: 0xFFF6F8) : on ? Color.white : Self.fill, in: .rect(cornerRadius: 18))
        .overlay(RoundedRectangle(cornerRadius: 18).stroke(bad ? Color(hex: 0xE0567A) : on ? Theme.blue : .clear, lineWidth: 1.5))
        .background(RoundedRectangle(cornerRadius: 18).stroke(Theme.blue.opacity(on ? 0.14 : 0), lineWidth: 8))
        .contentShape(.rect)
        .onTapGesture { field = f }
        .animation(Motion.follow, value: up)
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
                if done { Image(systemName: "checkmark").fontWeight(.heavy) }
                Text(done ? doneTitle : busy ? busyTitle : submitTitle).contentTransition(.opacity)
                if !busy && !done { Image(systemName: "arrow.right") }
            }
            .font(.system(size: 16.5, weight: .semibold)).foregroundStyle(.white)
            .frame(maxWidth: .infinity).frame(height: 54)
            .background(done ? Self.success : Theme.blue.opacity(ready || busy ? 1 : 0.45), in: .capsule)
            .shadow(color: (done ? Self.success : Theme.blue).opacity(ready ? 0.35 : 0), radius: 12, y: 8)
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .disabled(!ready || busy || done)
        .animation(Motion.soft, value: ready)
        .animation(Motion.soft, value: done)
        .accessibilityIdentifier(app.authMode == .code ? "pairConnect" : "authSubmit")
    }

    var orDivider: some View {
        HStack(spacing: 12) {
            Rectangle().fill(Theme.ink.opacity(0.1)).frame(height: 1)
            Text("or use your email").font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.muted).fixedSize()
            Rectangle().fill(Theme.ink.opacity(0.1)).frame(height: 1)
        }
    }

    /// Sign in with Apple: makes the account the first time, signs in after that (the server links it by Apple ID).
    var appleButton: some View {
        SignInWithAppleButton(app.authMode == .register ? .signUp : .continue) { request in
            appleNonce = Self.randomNonce()
            request.requestedScopes = [.fullName, .email]
            request.nonce = Self.sha256(appleNonce)
        } onCompletion: { result in
            Task { await apple(result) }
        }
        .signInWithAppleButtonStyle(.black)
        .frame(height: 52)
        .clipShape(.capsule)
        .disabled(busy || done || (app.authMode == .register && !acceptedTerms))
        .accessibilityIdentifier("signInWithApple")
    }

    /// Sign in with Google, in Google's style (white, grey edge, the four-colour G), under Apple's button.
    var googleButton: some View {
        Button { Task { await google() } } label: {
            HStack(spacing: 10) {
                Image("GoogleG").resizable().frame(width: 20, height: 20).accessibilityHidden(true)
                Text(app.authMode == .register ? String(localized: "Sign up with Google") : String(localized: "Continue with Google"))
                    .font(.system(size: 19, weight: .medium)).foregroundStyle(Color(hex: 0x1F1F1F))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity).frame(height: 52)
            .background(.white, in: .capsule)
            .overlay(Capsule().strokeBorder(Color(hex: 0x747775), lineWidth: 1))
            .contentShape(.capsule)
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .disabled(busy || done || (app.authMode == .register && !acceptedTerms))
        .accessibilityIdentifier("signInWithGoogle")
    }

    /// Tripola's own server is the default; someone running their own copy can type its address here.
    var serverChoice: some View {
        VStack(spacing: 10) {
            Button {
                withAnimation(Motion.soft) { showServer.toggle() }
            } label: {
                Label(showServer ? String(localized: "Hide server") : String(localized: "Change server"), systemImage: "server.rack")
                    .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted)
                    .frame(minHeight: 44)
            }
            .accessibilityIdentifier("serverToggle")
            if showServer {
                TextField("Server", text: $server)
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                    .padding(.horizontal, 18).frame(height: 52)
                    .background(.white, in: .rect(cornerRadius: 16))
                    .accessibilityIdentifier("serverField")
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .padding(.top, 14)
    }

    var moreWays: some View {
        HStack(spacing: 12) {
            if app.authMode == .code {
                way(String(localized: "Email"), symbol: "envelope.fill", tint: Theme.blue, id: "useEmail") { app.authMode = .signIn }
            } else {
                way(String(localized: "A code"), symbol: "qrcode", tint: Theme.blue, id: "useCode") { app.authMode = .code }
            }
        }
    }

    func way(_ title: String, symbol: String, tint: Color, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: symbol).font(.system(size: 15, weight: .semibold)).foregroundStyle(tint)
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
            }
            .frame(maxWidth: .infinity).frame(height: 52)
            .background(.white, in: .capsule)
            .shadow(color: .black.opacity(0.05), radius: 8, y: 3)
        }
        .buttonStyle(PressStyle(scale: 0.96))
        .accessibilityIdentifier(id)
    }

    // MARK: Logic

    var submitTitle: String { switch app.authMode { case .register: String(localized: "Create account"); case .signIn: String(localized: "Sign in"); case .code: String(localized: "Connect") } }
    var busyTitle: String { switch app.authMode { case .register: String(localized: "Creating your account…"); case .signIn: String(localized: "Signing in…"); case .code: String(localized: "Connecting…") } }
    var doneTitle: String { app.authMode == .register ? String(localized: "You're all set") : String(localized: "Signed in") }
    var emailOK: Bool { email.contains("@") && email.contains(".") }
    var ready: Bool {
        switch app.authMode {
        case .register: acceptedTerms && !name.trimmingCharacters(in: .whitespaces).isEmpty && emailOK && password.count >= Self.minPassword
        case .signIn: emailOK && !password.isEmpty
        case .code: code.count == 9
        }
    }

    /// Return moves down the form; on the last field it submits.
    func next(after f: Field) -> Field? {
        switch (app.authMode, f) {
        case (.register, .name): .email
        case (_, .email): .password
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

    func apple(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let e):
            // Closing Apple's sheet isn't an error.
            if (e as? ASAuthorizationError)?.code == .canceled { return }
            appleError = true
            withAnimation { error = String(localized: "Sign in with Apple didn't work. Try again.") }
            shake += 1
        case .success(let auth):
            guard let cred = auth.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = cred.identityToken, let token = String(data: tokenData, encoding: .utf8) else {
                appleError = true
                withAnimation { error = String(localized: "Sign in with Apple didn't work. Try again.") }
                shake += 1
                return
            }
            let code = cred.authorizationCode.flatMap { String(data: $0, encoding: .utf8) }
            let name = cred.fullName.map { PersonNameComponentsFormatter.localizedString(from: $0, style: .default) }
            busy = true; error = nil; appleError = true
            play([(.fly, 0)])
            defer { busy = false }
            do {
                try await app.signInWithApple(server: server, identityToken: token, authorizationCode: code, nonce: appleNonce, name: name) {
                    withAnimation { done = true }
                    cheer += 1
                    try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 750))
                }
            } catch {
                done = false
                let text = (error as? APIError)?.reason == "no_email"
                    ? String(localized: "Apple didn't share an email address. In Settings, tap your name → Sign-In & Security → Sign in with Apple → Tripola → Stop Using, then try again and share or hide your email.")
                    : error.localizedDescription
                withAnimation { self.error = text }
                shake += 1
                play([(.idle, 0)])
            }
        }
    }

    /// Google's page in the system sign-in sheet (PKCE, no SDK); the code it sends back is traded for Google's ID token,
    /// which the server checks against the nonce. Closing the sheet isn't an error.
    func google() async {
        let g = GoogleSignIn()
        let verifier = Self.randomNonce(), state = Self.randomNonce(), nonce = Self.randomNonce()
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
        let failed = String(localized: "Sign in with Google didn't work. Try again.")
        let callback: URL
        do {
            callback = try await webAuth.authenticate(using: g.authorizationURL(state: state, codeChallenge: challenge, hashedNonce: Self.sha256(nonce)),
                                                      callbackURLScheme: g.callbackScheme)
        } catch {
            if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { return }
            appleError = true
            withAnimation { self.error = failed }
            shake += 1
            return
        }
        let code: String
        switch g.callback(callback, state: state) {
        case .cancelled: return
        case .failed:
            appleError = true
            withAnimation { error = failed }
            shake += 1
            return
        case .code(let c): code = c
        }
        busy = true; error = nil; appleError = true
        play([(.fly, 0)])
        defer { busy = false }
        do {
            let idToken = try await g.idToken(code: code, verifier: verifier)
            try await app.signInWithGoogle(server: server, idToken: idToken, nonce: nonce) {
                withAnimation { done = true }
                cheer += 1
                try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 750))
            }
        } catch {
            done = false
            let text = (error as? APIError)?.reason == "no_email"
                ? String(localized: "Google didn't confirm an email address for this account. Confirm it with Google, or sign up with your email and a password.")
                : error is GoogleSignInError ? failed : error.localizedDescription
            withAnimation { self.error = text }
            shake += 1
            play([(.idle, 0)])
        }
    }

    static func randomNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    static func sha256(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func submit() async {
        guard ready else { return }
        busy = true; error = nil; appleError = false
        play([(.fly, 0)])
        defer { busy = false }
        let at = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        // Once the server says yes: the green button and the hop for joy, then the app opens.
        let celebrate: @MainActor () async -> Void = {
            withAnimation { done = true }
            cheer += 1
            try? await Task.sleep(for: .milliseconds(reduceMotion ? 0 : 750))
        }
        do {
            switch app.authMode {
            case .register: try await app.register(server: server, name: name.trimmingCharacters(in: .whitespaces), email: at, password: password, then: celebrate)
            case .signIn: try await app.signIn(server: server, email: at, password: password, then: celebrate)
            case .code: try await app.pair(server: server, code: code, then: celebrate)
            }
        } catch {
            done = false
            withAnimation { self.error = error.localizedDescription }
            shake += 1
            play([(.idle, 0)])
        }
    }
}

/// The boarding pass: a rounded card with a half-circle notch cut from each side where the stub tears off.
struct Ticket: Shape {
    var stub: CGFloat
    func path(in r: CGRect) -> Path {
        var p = Path(roundedRect: r, cornerRadius: 30, style: .continuous)
        let y = r.maxY - stub
        p.addEllipse(in: CGRect(x: r.minX - 12, y: y - 12, width: 24, height: 24))
        p.addEllipse(in: CGRect(x: r.maxX - 12, y: y - 12, width: 24, height: 24))
        return p
    }
}

/// A straight line across its frame, for the dashed perforation.
private struct PassPerforation: Shape {
    func path(in r: CGRect) -> Path {
        Path { p in p.move(to: CGPoint(x: r.minX, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)) }
    }
}

/// Password length as a runway: the little plane rolls along as it grows and lifts off once it's long enough.
struct Runway: View {
    var length: Int
    var min: Int

    var body: some View {
        let p = CGFloat(Swift.min(1, Double(length) / 16))
        let ok = length >= min
        let tint: Color = ok ? Color(hex: 0x34C759) : length > 5 ? Color(hex: 0xFF9500) : Color(hex: 0xFF5C7A)
        VStack(alignment: .leading, spacing: 8) {
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(hex: 0xE8ECF3)).frame(height: 6)
                    Capsule().fill(tint).frame(width: Swift.max(6, w * p), height: 6)
                    // Where take-off starts.
                    Rectangle().fill(.white).frame(width: 2, height: 6).offset(x: w * CGFloat(min) / 16)
                    Image(systemName: "airplane")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(ok ? PairView.success : Theme.muted)
                        .frame(width: 24, height: 24)
                        .background(.white, in: .circle)
                        .shadow(color: .black.opacity(0.15), radius: 4, y: 2)
                        .rotationEffect(.degrees(ok ? -20 : 0))
                        .offset(x: w * p - 12, y: ok ? -12 : 0)
                }
                .frame(height: 24)
                .animation(.interpolatingSpring(stiffness: 200, damping: 22), value: length)
                .animation(.interpolatingSpring(stiffness: 200, damping: 22), value: ok)
            }
            .frame(height: 24)
            HStack(spacing: 6) {
                Image(systemName: ok ? "checkmark" : "key").font(.system(size: 11, weight: .bold))
                Text(label)
            }
            .font(.system(size: 12.5, weight: .medium))
            .foregroundStyle(ok ? PairView.success : Theme.muted)
            .contentTransition(.opacity)
        }
        .padding(.horizontal, 4)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(label)
    }

    var label: String {
        if length == 0 { return String(localized: "At least \(min) characters") }
        if length < min { return String(localized: "\(min - length) more to go") }
        return length < 16 ? String(localized: "Good, cleared for take-off") : String(localized: "Strong. Up and away!")
    }
}
