import SwiftUI
import TravelKit

/// Settings and data: who is signed in, a copy of everything in the account, and deleting it.
/// Opened from the account menu on the trips list and in Everything.
struct AccountView: View {
    var service: any TravelService
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var user: User?
    @State private var deleting = false
    @State private var plans = PlanStore.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    LabeledContent("Name", value: user?.name ?? app.userName)
                    if let email = user?.email { LabeledContent("Email", value: email) }
                    if service.isDemo {
                        Label("Demo trip — nothing is saved", systemImage: "theatermasks").foregroundStyle(Theme.muted)
                    }
                }
                if plans.enabled {
                    Section {
                        NavigationLink { YourPlanView(service: service) } label: { Label("Your plan", systemImage: "creditcard") }
                            .accessibilityIdentifier("openPlan")
                        if plans.priceWatch {
                            NavigationLink { PriceWatchView(service: service) } label: { Label("Price Watch", systemImage: "chart.line.downtrend.xyaxis") }
                                .accessibilityIdentifier("openPriceWatch")
                        }
                    }
                }
                Section {
                    NavigationLink { LanguageSettingsView() } label: {
                        LabeledContent {
                            Text(verbatim: app.chosenLanguage.flatMap { c in AppLanguage.all.first { $0.code == c }?.name } ?? String(localized: "Automatic"))
                        } label: {
                            Label("App language", systemImage: "globe")
                        }
                    }
                    .accessibilityIdentifier("openAppLanguage")
                }
                Section {
                    NavigationLink { NotificationsView(service: service) } label: {
                        Label("Notifications", systemImage: "bell.badge")
                    }
                    .accessibilityIdentifier("openNotifications")
                } footer: {
                    Text("Trip countdown, joins and invites, trip changes, day of travel, and flight alerts.")
                }
                if !service.isDemo { AIFeaturesSection(service: service, user: $user) }
                if !service.isDemo { ProactiveSection(service: service) }
                if !service.isDemo { AppLockSection() }
                Section {
                    ExportButton(service: service, id: "exportAccount")
                } header: {
                    Text("Your data")
                } footer: {
                    Text("A JSON file with everything in your account: trips, plans, budget, checklists and travellers. Keep it, or open it in another app.")
                }
                LegalSection()
                Section {
                    Button(role: .destructive) { deleting = true } label: {
                        Label("Delete account", systemImage: "trash")
                    }
                    .accessibilityIdentifier("deleteAccount")
                }
                Section {
                    Button(role: .destructive) { dismiss(); Task { await app.signOut() } } label: {
                        Label(service.isDemo ? "Leave the demo" : "Sign out of this iPhone", systemImage: "rectangle.portrait.and.arrow.right")
                    }
                }
            }
            .navigationTitle("Settings and data")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("closeAccount")
                }
            }
            .sheet(isPresented: $deleting) {
                DeleteAccountView(service: service, hasPassword: user?.hasPassword ?? true)
            }
            .task { user = try? await service.me().user }
        }
    }
}

/// Fetches the export, saves it as a file on the phone, then offers it to share or save in Files.
struct ExportButton: View {
    var service: any TravelService
    var id: String
    @State private var file: URL?
    @State private var busy = false
    @State private var error: String?

    var body: some View {
        Group {
            if let file {
                ShareLink(item: file) {
                    Label("Share the export (\(file.lastPathComponent))", systemImage: "square.and.arrow.up")
                }
                .accessibilityIdentifier("\(id)-share")
            } else {
                Button { Task { await export() } } label: {
                    HStack {
                        Label(busy ? "Preparing your data…" : "Export my data", systemImage: "arrow.down.doc")
                        Spacer()
                        if busy { ProgressView() }
                    }
                }
                .disabled(busy)
                .accessibilityIdentifier(id)
            }
            if let error {
                Text(error).font(Theme.small).foregroundStyle(Theme.red).accessibilityIdentifier("\(id)-error")
            }
        }
    }

    func export() async {
        busy = true; error = nil
        defer { busy = false }
        do {
            let data = try await service.exportAccount()
            let url = FileManager.default.temporaryDirectory.appendingPathComponent("travel-export-\(Fmt.today()).json")
            try data.write(to: url, options: .atomic)
            withAnimation { file = url }
        } catch {
            withAnimation { self.error = error.localizedDescription }
        }
    }
}

/// Says what goes with the account, offers the export first, then asks for the password to confirm.
struct DeleteAccountView: View {
    var service: any TravelService
    var hasPassword: Bool
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var typed = ""
    @State private var busy = false
    @State private var error: String?
    @State private var plans = PlanStore.shared
    @State private var managing = false

    /// An annual plan that still renews, and who takes the payments.
    var renews: (String) -> Bool { { by in plans.billing?.purchases?.contains { $0.provider == by && $0.renews == true && $0.isActive } ?? false } }
    var ready: Bool { hasPassword ? !password.isEmpty : typed.trimmingCharacters(in: .whitespaces) == "DELETE" }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Deleting your account can't be undone.").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.ink)
                        point("trash", String(localized: "Trips only you own are deleted, with their photos and documents."))
                        point("person.2", String(localized: "Trips you share are handed to another member, so they keep them."))
                        point("iphone.slash", String(localized: "This iPhone and your other devices are signed out."))
                        if renews("stripe") { point("creditcard", String(localized: "Your annual plan stops renewing when the account is deleted, and the time left is lost.")) }
                        if renews("apple") { point("creditcard", String(localized: "Your plan was bought on the iPhone and keeps renewing after the account is deleted. Cancel it first: iPhone Settings, your name, Subscriptions.")) }
                    }
                    .padding(.vertical, 4)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("deleteExplainer")
                    if renews("apple") { Button("Manage subscription") { managing = true } }
                }
                Section {
                    ExportButton(service: service, id: "deleteExport")
                } header: {
                    Text("Before you go")
                } footer: {
                    Text("Save a copy of your data first if you might want it later.")
                }
                Section {
                    if hasPassword {
                        SecureField("Your password", text: $password)
                            .textContentType(.password)
                            .accessibilityIdentifier("deletePassword")
                    } else {
                        TextField("Type DELETE", text: $typed)
                            .textInputAutocapitalization(.characters).autocorrectionDisabled()
                            .accessibilityIdentifier("deleteConfirmText")
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red)
                            .accessibilityIdentifier("deleteError")
                    }
                } header: {
                    Text("Confirm")
                } footer: {
                    Text(hasPassword ? "Enter the password you sign in with." : "Your account has no password, so type DELETE to confirm.")
                }
                Section {
                    Button(role: .destructive) { Task { await delete() } } label: {
                        HStack {
                            Text(busy ? "Deleting…" : "Delete my account").fontWeight(.semibold)
                            Spacer()
                            if busy { ProgressView() }
                        }
                    }
                    .disabled(!ready || busy)
                    .accessibilityIdentifier("confirmDelete")
                }
            }
            .navigationTitle("Delete account")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.accessibilityIdentifier("cancelDelete")
                }
            }
            .interactiveDismissDisabled(busy)
            .manageSubscriptionsSheet(isPresented: $managing)
            .task { if plans.enabled { try? await plans.load(service) } }
        }
    }

    func point(_ symbol: String, _ text: String) -> some View {
        Label { Text(text).foregroundStyle(Theme.ink) } icon: { Image(systemName: symbol).foregroundStyle(Theme.red) }
            .font(Theme.small)
    }

    func delete() async {
        busy = true; error = nil
        defer { busy = false }
        do {
            _ = try await service.deleteAccount(password: hasPassword ? password : nil)
            dismiss()
            await app.accountDeleted()
        } catch let e as APIError where e.reason == "cancel_failed" {
            withAnimation { self.error = String(localized: "We couldn't cancel your plan's renewal, so the account wasn't deleted. Try again in a few minutes.") }
        } catch {
            withAnimation { self.error = error.localizedDescription }
        }
    }
}

/// Signed out: ask for a link to choose a new password. The answer is the same whether or not the email has an account.
struct ForgotPasswordView: View {
    var server: String
    var email: String
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var busy = false
    @State private var sent = false
    @State private var error: String?

    var emailOK: Bool { address.contains("@") && address.contains(".") }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Email address", text: $address)
                        .textContentType(.username).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                        .disabled(sent)
                        .accessibilityIdentifier("forgotEmail")
                } footer: {
                    Text("We'll email a link to choose a new password. Open it on this iPhone or any browser, then sign in here with the new password.")
                }
                if sent {
                    Label("If an account exists for this email, we sent a link to choose a new password.", systemImage: "envelope.badge")
                        .foregroundStyle(Theme.ink)
                        .accessibilityIdentifier("forgotSent")
                }
                if let error {
                    Label(error, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red)
                }
            }
            .navigationTitle("Forgot password")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(sent ? "Done" : "Cancel") { dismiss() }.accessibilityIdentifier("cancelForgot")
                }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else if !sent {
                        Button("Send link") { Task { await send() } }
                            .disabled(!emailOK)
                            .accessibilityIdentifier("sendForgot")
                    }
                }
            }
            .onAppear { if address.isEmpty { address = email } }
        }
        .presentationDetents([.medium, .large])
    }

    func send() async {
        busy = true; error = nil
        defer { busy = false }
        do {
            try await app.forgotPassword(server: server, email: address.trimmingCharacters(in: .whitespacesAndNewlines).lowercased())
            withAnimation { sent = true }
        } catch {
            withAnimation { self.error = error.localizedDescription }
        }
    }
}
