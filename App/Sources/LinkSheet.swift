import SwiftUI
import TravelKit

/// The email links that open in the app (universal links): "Confirm your email" confirms right away and says so;
/// "Choose a new password" checks the link, asks for the password and signs this iPhone in with it.
/// An expired or used link explains itself and offers a new one.
struct LinkSheet: View {
    let link: AppLink
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    enum Step: Equatable { case checking, confirmed(String), already(String), choose(String), saving, saved, refused(String), failed(String), resent }
    @State private var step = Step.checking
    @State private var password = ""
    @State private var askNew = false

    var body: some View {
        NavigationStack {
            Form { content }
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button(finished ? "Done" : "Cancel") { dismiss() }.accessibilityIdentifier("closeLink")
                    }
                    if case .choose = step {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") { Task { await save() } }
                                .disabled(password.count < PairView.minPassword)
                                .accessibilityIdentifier("saveNewPassword")
                        }
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .task { await check() }
        .sheet(isPresented: $askNew) { ForgotPasswordView(server: app.server, email: "") }
    }

    var title: LocalizedStringKey {
        switch link { case .verify: "Confirm your email"; case .reset: "Choose a new password" }
    }

    var finished: Bool {
        switch step { case .confirmed, .already, .saved, .refused, .resent: true; default: false }
    }

    @ViewBuilder var content: some View {
        switch step {
        case .checking, .saving:
            HStack(spacing: 12) {
                ProgressView()
                Text(step == .saving ? "Saving…" : "Checking the link…").foregroundStyle(Theme.muted)
            }
        case .confirmed(let email), .already(let email):
            Section {
                Label {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(step == .already(email) ? "This email was already confirmed." : "Your email is confirmed. Thanks!")
                            .font(.system(size: 16, weight: .semibold))
                        if !email.isEmpty { Text(email).font(Theme.small).foregroundStyle(Theme.muted) }
                    }
                } icon: { Image(systemName: "checkmark.seal.fill").foregroundStyle(Theme.green) }
                .accessibilityIdentifier("emailConfirmed")
            }
        case .choose(let email):
            Section {
                LabeledContent("Email", value: email)
                SecureField("New password", text: $password)
                    .textContentType(.newPassword)
                    .submitLabel(.done)
                    .onSubmit { if password.count >= PairView.minPassword { Task { await save() } } }
                    .accessibilityIdentifier("newPassword")
            } footer: {
                Text("At least \(PairView.minPassword) characters. Saving signs this iPhone in and signs out everywhere else.")
            }
        case .saved:
            Label("New password saved. You're signed in.", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("passwordSaved")
        case .refused(let why):
            Section {
                Label(why, systemImage: "exclamationmark.circle.fill").foregroundStyle(Theme.ink)
            }
            Section {
                Button(isVerify ? "Send a new link" : "Ask for a new link") { Task { await askAgain() } }
                    .accessibilityIdentifier("newLink")
            }
        case .failed(let message):
            Label(message, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.red)
            Button("Try again") { Task { await check() } }
        case .resent:
            Label("New link sent. Check your inbox.", systemImage: "envelope.badge").foregroundStyle(Theme.ink)
        }
    }

    var isVerify: Bool { if case .verify = link { true } else { false } }

    var server: URL? { try? AppModel.serverURL(app.server).1 }

    func check() async {
        guard let server else { return }
        withAnimation { step = .checking }
        do {
            switch link {
            case .verify(let token):
                switch try await LiveService.confirmEmail(server: server, token: token) {
                case .confirmed(let email): step = .confirmed(email)
                case .alreadyConfirmed(let email): step = .already(email)
                }
                app.emailConfirmed = true
            case .reset(let token):
                step = .choose(try await LiveService.resetLinkEmail(server: server, token: token))
            }
        } catch let e as LinkError {
            withAnimation { step = .refused(Self.explain(e.reason)) }
        } catch {
            withAnimation { step = .failed(error.localizedDescription) }
        }
    }

    func save() async {
        guard case .choose = step else { return }
        withAnimation { step = .saving }
        do {
            try await app.resetPassword(token: link.token, password: password)
            withAnimation { step = .saved }
        } catch let e as LinkError {
            withAnimation { step = .refused(Self.explain(e.reason)) }
        } catch {
            withAnimation { step = .failed(error.localizedDescription) }
        }
    }

    /// A new confirmation link goes straight out (the old link says which account); for a password, the usual form.
    func askAgain() async {
        guard isVerify else { askNew = true; return }
        guard let server else { return }
        do { try await LiveService.resendConfirmation(server: server, token: link.token); withAnimation { step = .resent } }
        catch { withAnimation { step = .failed(error.localizedDescription) } }
    }

    static func explain(_ reason: String) -> String {
        switch reason {
        case "expired": String(localized: "This link has expired.")
        case "used": String(localized: "This link was already used.")
        default: String(localized: "This link isn't valid. Use the newest email we sent.")
        }
    }
}
