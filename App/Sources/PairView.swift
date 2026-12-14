import SwiftUI
import TravelKit

/// Signed out: make an account, sign in with email and password, or connect with a one-time code
/// from the web app (Account → iPhone app).
struct PairView: View {
    @Environment(AppModel.self) private var app
    @State private var code = ""
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var repeatPassword = ""
    @State private var signupOpen = true
    @FocusState private var field: Field?
    enum Field { case name, email, password, repeatPassword }
    @State private var server = ""
    @State private var busy = false
    @State private var error: String?
    @State private var showServer = false
    @FocusState private var focused: Bool

    var body: some View {
        ScrollView {
            VStack(spacing: 28) {
                ZStack {
                    Image("cover-miami").resizable().scaledToFill()
                        .frame(height: 240).clipped()
                        .overlay(LinearGradient(colors: [.clear, .black.opacity(0.35)], startPoint: .center, endPoint: .bottom))
                    FlyingPlane(size: 30)
                    VStack(spacing: 6) {
                        Spacer()
                        Text("Travel").font(.system(size: 40, weight: .bold)).foregroundStyle(.white)
                        Text("Your family trips, in your pocket").font(Theme.body).foregroundStyle(.white.opacity(0.9))
                    }
                    .padding(.bottom, 28)
                }
                .frame(height: 240)
                .clipShape(.rect(cornerRadius: Theme.rXl))
                .padding(.horizontal, 12)

                VStack(alignment: .leading, spacing: 14) {
                    @Bindable var app = app
                    Picker("How", selection: $app.authMode) {
                        ForEach(AppModel.AuthMode.allCases.filter { signupOpen || $0 != .register }, id: \.self) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("authMode")
                    .onChange(of: app.authMode) { error = nil }

                    switch app.authMode {
                    case .register: registerForm
                    case .signIn: signInForm
                    case .code: codeForm
                    }

                    if showServer {
                        TextField("Server", text: $server)
                            .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
                            .padding(14).background(.white, in: .rect(cornerRadius: Theme.rMd))
                            .transition(.move(edge: .top).combined(with: .opacity))
                    }

                    if let error {
                        Label(error, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red)
                            .transition(.opacity)
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        HStack {
                            if busy { ProgressView().tint(.white) }
                            Text(busy ? busyTitle : submitTitle).font(.system(size: 17, weight: .semibold))
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent)
                    .controlSize(.large)
                    .disabled(!ready || busy)
                    .accessibilityIdentifier(app.authMode == .code ? "pairConnect" : "authSubmit")

                    HStack {
                        Button(showServer ? "Hide server" : "Change server") { withAnimation(Theme.spring) { showServer.toggle() } }
                        Spacer()
                        Button("Try the demo") { withAnimation { app.startDemo() } }
                            .accessibilityIdentifier("tryDemo")
                    }
                    .font(.system(size: 15, weight: .medium))
                    .padding(.top, 4)
                    Button("What is Travel?") { withAnimation { app.introSeen = false } }
                        .font(.system(size: 15, weight: .medium)).frame(maxWidth: .infinity)
                        .accessibilityIdentifier("replayIntro")
                }
                .padding(.horizontal, 24)
            }
            .padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .screenBackground()
        .onAppear { server = app.server }
        .task {
            if let url = try? AppModel.serverURL(app.server).1 { signupOpen = await LiveService.signupOpen(server: url) }
            if !signupOpen && app.authMode == .register { app.authMode = .signIn }
        }
    }

    var submitTitle: String { switch app.authMode { case .register: "Create account"; case .signIn: "Sign in"; case .code: "Connect" } }
    var busyTitle: String { switch app.authMode { case .register: "Creating your account…"; case .signIn: "Signing in…"; case .code: "Connecting…" } }
    var emailOK: Bool { email.contains("@") && email.contains(".") }
    var ready: Bool {
        switch app.authMode {
        case .register: !name.trimmingCharacters(in: .whitespaces).isEmpty && emailOK && password.count >= 10 && password == repeatPassword
        case .signIn: emailOK && !password.isEmpty
        case .code: code.count == 9
        }
    }

    var registerForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Create your account").font(Theme.display(24)).foregroundStyle(Theme.ink)
            Text("Free for you and your family. This iPhone stays signed in.").font(Theme.body).foregroundStyle(Theme.muted)
            input("Your name", text: $name, field: .name, id: "regName").textContentType(.name)
            input("Email", text: $email, field: .email, id: "email").textContentType(.emailAddress).keyboardType(.emailAddress)
            input("Password (10+ characters)", text: $password, field: .password, id: "password", secure: true).textContentType(.newPassword)
            input("Repeat the password", text: $repeatPassword, field: .repeatPassword, id: "password2", secure: true).textContentType(.newPassword)
            if !repeatPassword.isEmpty && repeatPassword != password {
                Text("The passwords don't match yet.").font(Theme.small).foregroundStyle(Theme.orange)
            }
        }
    }

    var signInForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Welcome back").font(Theme.display(24)).foregroundStyle(Theme.ink)
            Text("Sign in with the email and password you use on the Travel website.").font(Theme.body).foregroundStyle(Theme.muted)
            input("Email", text: $email, field: .email, id: "email").textContentType(.username).keyboardType(.emailAddress)
            input("Password", text: $password, field: .password, id: "password", secure: true).textContentType(.password)
        }
    }

    var codeForm: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Connect this iPhone").font(Theme.display(24)).foregroundStyle(Theme.ink)
            Text("On the Travel website, open Account → iPhone app → Connect iPhone, then type the 8-character code here.")
                .font(Theme.body).foregroundStyle(Theme.muted)
            TextField("XXXX-XXXX", text: $code)
                .font(.system(size: 28, weight: .semibold, design: .monospaced))
                .multilineTextAlignment(.center)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .focused($focused)
                .padding(.vertical, 16)
                .background(.white, in: .rect(cornerRadius: Theme.rMd))
                .overlay(RoundedRectangle(cornerRadius: Theme.rMd).stroke(focused ? Theme.blue : Theme.line, lineWidth: focused ? 2 : 1))
                .accessibilityIdentifier("pairCode")
                .onChange(of: code) { _, v in
                    let clean = String(v.uppercased().filter { $0.isLetter || $0.isNumber }.prefix(8))
                    let formatted = clean.count > 4 ? String(clean.prefix(4)) + "-" + String(clean.dropFirst(4)) : clean
                    if formatted != v { code = formatted }
                }
        }
    }

    @ViewBuilder
    func input(_ label: String, text: Binding<String>, field f: Field, id: String, secure: Bool = false) -> some View {
        Group {
            if secure { SecureField(label, text: text) } else { TextField(label, text: text) }
        }
        .textInputAutocapitalization(f == .name ? .words : .never)
        .autocorrectionDisabled()
        .focused($field, equals: f)
        .padding(.horizontal, 16).frame(height: 52)
        .background(.white, in: .rect(cornerRadius: Theme.rMd))
        .overlay(RoundedRectangle(cornerRadius: Theme.rMd).stroke(field == f ? Theme.blue : Theme.line, lineWidth: field == f ? 2 : 1))
        .submitLabel(next(after: f) == nil ? .go : .next)
        .onSubmit {
            if let n = next(after: f) { field = n } else { field = nil; if ready { Task { await submit() } } }
        }
        .accessibilityIdentifier(id)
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

    func submit() async {
        busy = true; error = nil
        defer { busy = false }
        let at = email.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        do {
            switch app.authMode {
            case .register: try await app.register(server: server, name: name.trimmingCharacters(in: .whitespaces), email: at, password: password)
            case .signIn: try await app.signIn(server: server, email: at, password: password)
            case .code: try await app.pair(server: server, code: code)
            }
        } catch { withAnimation { self.error = error.localizedDescription } }
    }
}
