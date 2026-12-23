import SwiftUI
import TravelKit
import UniformTypeIdentifiers

// Settling a balance with Pix (travel #2): the code to pay in a bank app, for whoever owes, or to show, for whoever's owed,
// and the person's own key. Same words as the web's (web/src/trip/Pix.tsx). Nothing here moves money or knows it moved: a
// payment counts once somebody records it.

/// A short explanation or warning inside these sheets.
private struct PixNote: View {
    var text: Text
    var warn = false
    var body: some View {
        Label { text.fixedSize(horizontal: false, vertical: true) } icon: { Image(systemName: warn ? "exclamationmark.triangle.fill" : "info.circle") }
            .font(Theme.small).foregroundStyle(Theme.ink)
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(warn ? Color(hex: 0xF5A524).opacity(0.14) : Theme.blue.opacity(0.08), in: .rect(cornerRadius: 12))
    }
}

struct PixPaySheet: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    var split: SplitInfo
    var transfer: SplitTransfer
    /// Go on to my own key, or to writing the payment down, once this sheet has closed.
    var openKey: () -> Void
    var record: (SplitTransfer) -> Void

    @State private var pay: PixPay?
    @State private var qr: UIImage?
    @State private var showQR = false
    @State private var copied = false
    @State private var gone = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let problem {
                        PixNote(text: Text(verbatim: problem), warn: true)
                        Button("Try again") { Task { await load() } }.buttonStyle(.bordered).buttonBorderShape(.capsule)
                    } else if gone {
                        PixNote(text: Text("This balance is already settled. Don't send another transfer."), warn: true).accessibilityIdentifier("pixGone")
                    } else if let pay {
                        if abs(pay.amount - transfer.amount) > 0.004 {
                            PixNote(text: Text("This balance was \(Fmt.money(transfer.amount)) and is now \(Fmt.money(pay.amount)). If you've already paid, record the amount you really sent. If not, check before you send anything."), warn: true)
                        }
                        if pay.state == .ready, let code = pay.code { ready(pay, code) } else { missing(pay) }
                    } else {
                        ProgressView().frame(maxWidth: .infinity).padding(50)
                    }
                }
                .padding(20)
            }
            .screenBackground()
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } } }
        }
        .task { await load() }
        .presentationDetents([.large])
    }

    var title: Text { pay?.mine == true ? Text("Get paid by \(split.name(transfer.from))") : Text("Pay \(split.name(transfer.to))") }

    func load() async {
        problem = nil
        do {
            let p = try await model.service.pixPay(trip: model.id, from: transfer.from, to: transfer.to)
            qr = CodeImage.make(p.code, format: .qr)
            // The bank app is usually on this same phone, so whoever pays starts from the code to copy.
            showQR = p.mine
            pay = p
            if abs(p.amount - transfer.amount) > 0.004 { await model.loadBudget() }
        } catch let e as APIError where e.reason == "balance_changed" {
            gone = true
            await model.loadBudget()
        } catch is CancellationError {
        } catch { problem = error.localizedDescription }
    }

    @ViewBuilder func ready(_ p: PixPay, _ code: String) -> some View {
        VStack(spacing: 12) {
            LabeledContent("Recipient") { Text(verbatim: p.recipient ?? "").fontWeight(.semibold).foregroundStyle(Theme.ink) }
            LabeledContent("Pix key") { Text(verbatim: p.key ?? "").fontWeight(.semibold).foregroundStyle(Theme.ink) }
            LabeledContent("Amount") { Text(Fmt.money(p.amount)).fontWeight(.semibold).foregroundStyle(Theme.ink) }
        }
        .card(radius: Theme.rLg)
        if showQR, let qr {
            VStack(spacing: 8) {
                // Black on white in dark mode too: some bank apps don't read it the other way round.
                Image(uiImage: qr).interpolation(.none).resizable().scaledToFit().frame(maxWidth: 220)
                    .padding(16).background(.white, in: .rect(cornerRadius: 16))
                    .accessibilityLabel("Pix QR code").accessibilityIdentifier("pixQR")
                if !p.mine { Text("Scan it in the bank app, with another phone.").font(Theme.small).foregroundStyle(Theme.muted) }
            }
            .frame(maxWidth: .infinity)
        }
        Button { copy(code) } label: { Label("Copy Pix code", systemImage: copied ? "checkmark" : "doc.on.doc").frame(maxWidth: .infinity) }
            .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).accessibilityIdentifier("pixCopy")
        if copied { Text("Copied. Paste it in your bank app.").font(Theme.small).foregroundStyle(Theme.muted).frame(maxWidth: .infinity) }
        if !p.mine, qr != nil {
            Button { withAnimation(Theme.spring) { showQR.toggle() } } label: {
                Label(showQR ? String(localized: "Hide QR code") : String(localized: "Show QR code"), systemImage: "qrcode").frame(maxWidth: .infinity)
            }
            .buttonBorderShape(.capsule).accessibilityIdentifier("pixToggleQR")
        }
        PixNote(text: p.mine ? Text("\(split.name(transfer.from)) can scan this code in their bank app. It doesn't mark the debt as paid.")
                : Text("Check the name in your bank before you confirm: it must be \(p.recipient ?? ""). Copying the code doesn't mark the debt as paid."))
        if !p.mine { recordButton(Text("I have paid"), p.amount) }
    }

    @ViewBuilder func missing(_ p: PixPay) -> some View {
        let name = split.name(transfer.to)
        if p.mine {
            PixNote(text: Text("So the people who owe you can pay you."))
            Button { dismiss(); openKey() } label: { Label("Your Pix key", systemImage: "qrcode").frame(maxWidth: .infinity) }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).accessibilityIdentifier("pixAddKey")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if p.state == .noKey {
                    Text("\(name) hasn't added a Pix key").font(Theme.title).foregroundStyle(Theme.ink)
                    Text("Only \(name) can add it, in this trip's balances. The balance stays open until the payment is recorded.")
                } else {
                    Text("\(name) has no account on this trip, so there's no Pix key to show. You can still pay another way and record it.")
                }
            }
            .font(Theme.small).foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(radius: Theme.rLg)
            if p.state == .noKey {
                ShareLink(item: String(localized: "Can you add your Pix key in Tripola? I'd like to pay you \(Fmt.money(p.amount)) for \(model.trip?.title ?? ""). It's in the trip's balances, under Your Pix key.")) {
                    Label("Ask \(name) for a key", systemImage: "square.and.arrow.up").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).buttonBorderShape(.capsule).controlSize(.large).accessibilityIdentifier("pixAsk")
            }
            recordButton(Text("Record a payment made another way"), p.amount)
        }
    }

    @ViewBuilder func recordButton(_ label: Text, _ amount: Double) -> some View {
        if model.canEdit {
            Button {
                var x = transfer; x.amount = amount
                dismiss(); record(x)
            } label: { label.frame(maxWidth: .infinity) }
                .buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.large).accessibilityIdentifier("pixPaid")
        } else {
            Text("Once it's paid, ask someone who can edit the trip to record it.").font(Theme.small).foregroundStyle(Theme.muted)
        }
    }

    /// The code carries somebody's key: it stays on this phone, and leaves the clipboard after ten minutes.
    func copy(_ code: String) {
        UIPasteboard.general.setItems([[UTType.utf8PlainText.identifier: code]], options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(600)])
        withAnimation(Theme.spring) { copied = true }
        UIAccessibility.post(notification: .announcement, argument: String(localized: "Copied. Paste it in your bank app."))
    }
}

/// My own key: one for all my trips.
struct PixKeySheet: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var loaded = false
    @State private var saved: PixKey?
    @State private var kind = PixKey.Kind.phone
    @State private var key = ""
    @State private var name = ""
    @State private var busy = false
    @State private var removing = false
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                if loaded {
                    Section {
                        Picker("Type of key", selection: $kind) {
                            Text("Phone").tag(PixKey.Kind.phone)
                            Text("Email").tag(PixKey.Kind.email)
                            Text("Random").tag(PixKey.Kind.random)
                        }
                        .pickerStyle(.segmented).labelsHidden().accessibilityIdentifier("pixKind")
                        TextField(text: $key, prompt: Text(verbatim: hint)) { Text("Pix key") }
                            .keyboardType(kind == .phone ? .phonePad : kind == .email ? .emailAddress : .asciiCapable)
                            .textContentType(kind == .phone ? .telephoneNumber : kind == .email ? .emailAddress : nil)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .accessibilityIdentifier("pixKeyField")
                    } header: { Text("Pix key") } footer: { Text("Use a key registered in your own name.") }
                    Section {
                        TextField("Your name at the bank", text: $name).textContentType(.name).accessibilityIdentifier("pixNameField")
                    } header: { Text("Your name at the bank") } footer: { Text("Whoever pays sees it to check it's you.") }
                    Section {
                        if let problem { Text(verbatim: problem).foregroundStyle(Theme.red) }
                        Button { save() } label: { HStack { Spacer(); if busy { ProgressView() } else { Text("Save my key").fontWeight(.semibold) }; Spacer() } }
                            .disabled(busy || key.trimmingCharacters(in: .whitespaces).isEmpty || name.trimmingCharacters(in: .whitespaces).isEmpty)
                            .accessibilityIdentifier("pixSaveKey")
                    } footer: { Text("Only people who owe you on a trip get it, inside the payment code. We keep it encrypted and use it on all your trips in reais. You can remove it at any time.") }
                    if saved != nil {
                        Section { Button("Remove my key", role: .destructive) { removing = true }.disabled(busy).accessibilityIdentifier("pixRemoveKey") }
                    }
                } else if let problem {
                    Text(verbatim: problem)
                    Button("Try again") { Task { await load() } }
                } else {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
            }
            .navigationTitle("Your Pix key")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .keyboardDone()
            .onChange(of: kind) { _, k in if loaded { key = saved?.kind == k ? saved?.key ?? "" : "" } }
            .confirmationDialog("Remove your Pix key? People who owe you will no longer be able to pay with it here.", isPresented: $removing, titleVisibility: .visible) {
                Button("Remove my key", role: .destructive) { remove() }
            }
        }
        .task { await load() }
        .presentationDetents([.large])
    }

    var hint: String {
        switch kind {
        case .phone: "(61) 91234-5678"
        case .email: "nome@exemplo.com.br"
        case .random: "123e4567-e89b-12d3-a456-426614174000"
        }
    }

    func load() async {
        problem = nil
        do {
            let k = try await model.service.pixKey()
            saved = k
            if let k { kind = k.kind; key = k.key; name = k.name }
            loaded = true
        } catch is CancellationError {
        } catch { problem = error.localizedDescription }
    }
    func save() {
        guard !busy else { return }
        busy = true; problem = nil
        Task {
            defer { busy = false }
            do { _ = try await model.service.savePixKey(PixKey(kind: kind, key: key, name: name)); dismiss() }
            catch let e as APIError where e.reason == "pix_key" { problem = String(localized: "That doesn't look like a key of this type.") }
            catch let e as APIError where e.reason == "pix_name" { problem = String(localized: "Enter your name as it is at your bank.") }
            catch { problem = error.localizedDescription }
        }
    }
    func remove() {
        busy = true; problem = nil
        Task {
            defer { busy = false }
            do { try await model.service.deletePixKey(); dismiss() } catch { problem = error.localizedDescription }
        }
    }
}
