import SwiftUI
import UIKit
import TravelKit

// Sharing a trip between accounts (src/sharing.mjs on the server). The owner shares with an invite code
// (link, WhatsApp or read out; 7 days, any number of uses) or invites someone who already uses Travel by
// email, who then accepts on their trips page. Owners manage people; editors change plans; viewers look,
// tick the checklist for themselves and keep their own private items.

// MARK: - People and sharing

struct PeopleView: View {
    @Environment(TripModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var code: ShareCode?
    @State private var codeLoaded = false
    @State private var newRole: Role = .viewer
    @State private var email = ""
    @State private var inviteRole: Role = .viewer
    @State private var busy = false
    @State private var copied = false
    @State private var meId: Int?
    @State private var confirmOff = false
    @State private var confirmLeave = false
    @State private var handOver: Member?
    @State private var removing: Member?
    var onLeft: (() -> Void)?

    var body: some View {
        let members = model.full?.members ?? []
        let invites = model.full?.invites ?? []
        List {
            if model.isOwner {
                Section {
                    codeCard
                } header: { Text("Share this trip") } footer: {
                    Text("Anyone signed in to Travel can join with the code for 7 days, as many times as needed. A new code turns the old one off.")
                }
                Section {
                    TextField("name@example.com", text: $email)
                        .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                        .accessibilityIdentifier("inviteEmail")
                    Picker("Joins as", selection: $inviteRole) { roleOptions }
                        .accessibilityIdentifier("inviteRole")
                    Button { Task { await invite() } } label: {
                        if busy { ProgressView() } else { Text("Invite") }
                    }
                    .disabled(!email.contains("@") || busy)
                    .accessibilityIdentifier("sendInvite")
                } header: { Text("Add in the app") } footer: {
                    Text("For people who already use Travel. They see the invite on their trips page and choose to accept.")
                }
            } else if model.trip != nil {
                Section {
                    AccessChip()
                    Text(model.canEdit ? "You can change plans, the checklist and shopping. Only \(model.ownerName) can share the trip and change who's in."
                                       : "You can look, tick the checklist for yourself and keep your own private items. Only \(model.ownerName) can share the trip and change who's in.")
                        .font(Theme.small).foregroundStyle(Theme.muted)
                } header: { Text("Your access") }
            }

            Section {
                ForEach(members) { m in memberRow(m) }
                ForEach(invites) { i in inviteRow(i) }
            } header: {
                Text(invites.isEmpty ? "Who's in · \(members.count)" : "Who's in · \(members.count) · \(invites.count) invited")
            }

            if !model.isOwner && model.trip != nil {
                Section {
                    Button("Leave trip", role: .destructive) { confirmLeave = true }.accessibilityIdentifier("leaveTrip")
                } footer: { Text("Your private items on this trip are deleted. You can join again with a new code.") }
            }
        }
        .navigationTitle("People")
        .task {
            meId = try? await model.service.me().user.id
            guard model.isOwner else { return }
            do { code = try await model.service.shareCode(trip: model.id); newRole = code?.role ?? .viewer } catch { model.error = error.localizedDescription }
            codeLoaded = true
        }
        .confirmationDialog("Turn off the invite code?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Turn off", role: .destructive) { Task { if await model.run({ try await model.service.revokeShareCode(trip: model.id) }) { withAnimation { code = nil } } } }
        } message: { Text("Nobody else can join with it. People already on the trip stay.") }
        .confirmationDialog("Leave this trip?", isPresented: $confirmLeave, titleVisibility: .visible) {
            Button("Leave trip", role: .destructive) {
                Task {
                    guard let meId else { return }
                    if await model.run({ try await model.service.removeMember(trip: model.id, member: meId) }) { onLeft?() }
                }
            }
        }
        .confirmationDialog("Make \(handOver?.name ?? "") the owner?", isPresented: Binding(get: { handOver != nil }, set: { if !$0 { handOver = nil } }), titleVisibility: .visible, presenting: handOver) { m in
            Button("Make owner") { Task { await setRole(m, .owner) } }
        } message: { _ in Text("They'll manage sharing and the trip's settings. You stay on the trip and can still edit.") }
        .confirmationDialog("Remove \(removing?.name ?? "") from the trip?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { m in
            Button("Remove", role: .destructive) {
                Task { await model.run { try await model.service.removeMember(trip: model.id, member: m.id); withAnimation { model.full?.members.removeAll { $0.id == m.id } } } }
            }
        } message: { _ in Text("Their private items on this trip are deleted too.") }
    }

    @ViewBuilder var roleOptions: some View {
        Text("View only").tag(Role.viewer)
        Text("Can edit").tag(Role.editor)
    }

    // MARK: Invite code

    @ViewBuilder var codeCard: some View {
        if let code {
            VStack(spacing: 6) {
                Text(ShareCodes.display(code.code))
                    .font(.system(size: 34, weight: .bold, design: .monospaced))
                    .kerning(3)
                    .foregroundStyle(Theme.blue)
                    .textSelection(.enabled)
                    .accessibilityIdentifier("shareCode")
                Text("Invite code · \(expiry(code.expiresAt))").font(.system(size: 13)).foregroundStyle(Theme.blue.opacity(0.8))
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 18)
            .background(Theme.soft, in: .rect(cornerRadius: Theme.rLg))
            .listRowSeparator(.hidden)

            Picker("Joins as", selection: Binding(get: { code.role }, set: { r in Task { await setCodeRole(r) } })) { roleOptions }
                .accessibilityIdentifier("codeRole")

            HStack(spacing: 10) {
                Button { openURL(whatsApp(code)) } label: {
                    Label("WhatsApp", systemImage: "message.fill").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent).tint(Theme.green)
                Button {
                    UIPasteboard.general.string = code.link
                    withAnimation { copied = true }
                    Task { try? await Task.sleep(nanoseconds: 1_800_000_000); withAnimation { copied = false } }
                } label: {
                    Label(copied ? "Copied" : "Copy link", systemImage: copied ? "checkmark" : "doc.on.doc").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .sensoryFeedback(.success, trigger: copied) { _, new in new }
                ShareLink(item: URL(string: code.link) ?? URL(string: "https://travel.filipe-apps.duckdns.org")!, message: Text(message(code))) {
                    Image(systemName: "square.and.arrow.up").frame(height: 20)
                }
                .buttonStyle(.bordered)
                .accessibilityLabel("Share")
            }
            .controlSize(.large)
            .listRowSeparator(.hidden)

            HStack {
                Button { Task { await makeCode(code.role) } } label: { Label("New code", systemImage: "arrow.triangle.2.circlepath") }
                    .accessibilityIdentifier("newCode")
                Spacer()
                Button(role: .destructive) { confirmOff = true } label: { Label("Turn off", systemImage: "xmark.circle") }
                    .accessibilityIdentifier("turnOffCode")
            }
            .buttonStyle(.borderless)
            .font(.system(size: 15, weight: .medium))
        } else if codeLoaded {
            VStack(alignment: .leading, spacing: 12) {
                Text("No invite code right now.").foregroundStyle(Theme.ink)
                Picker("Joins as", selection: $newRole) { roleOptions }
                Button { Task { await makeCode(newRole) } } label: { Label("Make invite code", systemImage: "key.horizontal.fill").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent).controlSize(.large)
                    .accessibilityIdentifier("makeCode")
            }
        } else {
            ProgressView().frame(maxWidth: .infinity)
        }
    }

    func message(_ c: ShareCode) -> String {
        "Join \"\(model.trip?.title ?? "our trip")\" on Travel: \(c.link)\nOr open Travel and enter the code \(ShareCodes.display(c.code)). It works for 7 days."
    }
    func whatsApp(_ c: ShareCode) -> URL {
        var u = URLComponents(string: "https://wa.me/")!
        u.queryItems = [URLQueryItem(name: "text", value: message(c))]
        return u.url!
    }
    func expiry(_ iso: String) -> String {
        guard let d = ISO8601DateFormatter.withFraction.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return "expires in 7 days" }
        let days = Int(ceil(d.timeIntervalSinceNow / 86_400))
        return days <= 0 ? "expires today" : days == 1 ? "expires tomorrow" : "expires in \(days) days"
    }

    func makeCode(_ r: Role) async {
        await model.run { let c = try await model.service.newShareCode(trip: model.id, role: r); withAnimation(Theme.spring) { code = c } }
    }
    func setCodeRole(_ r: Role) async {
        await model.run { let c = try await model.service.setShareRole(trip: model.id, role: r); withAnimation { code = c } }
    }

    // MARK: Email invites

    func invite() async {
        busy = true; defer { busy = false }
        await model.run {
            let sent = try await model.service.inviteMember(trip: model.id, email: email, role: inviteRole)
            withAnimation(Theme.spring) { model.full?.invites = sent }
            email = ""
        }
    }

    func inviteRow(_ i: SentInvite) -> some View {
        HStack(spacing: 12) {
            Avatars(names: [i.name.isEmpty ? i.email : i.name]).opacity(0.6)
            VStack(alignment: .leading, spacing: 2) {
                Text(i.name.isEmpty ? i.email : i.name).foregroundStyle(Theme.ink)
                Text("\(i.email) · \(ShareCodes.label(i.role).lowercased()) once they accept").font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            Spacer()
            Badge(text: "Invited", color: Theme.orange)
            if model.isOwner {
                Button {
                    Task { await model.run { let left = try await model.service.cancelInvite(trip: model.id, invite: i.id); withAnimation { model.full?.invites = left } } }
                } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(Theme.muted) }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel invite")
            }
        }
    }

    // MARK: Members

    func memberRow(_ m: Member) -> some View {
        HStack(spacing: 12) {
            Avatars(names: [m.name])
            VStack(alignment: .leading, spacing: 2) {
                Text(m.id == meId ? "\(m.name) (you)" : m.name).foregroundStyle(Theme.ink)
                Text(m.email).font(.system(size: 12)).foregroundStyle(Theme.muted)
            }
            Spacer()
            if model.isOwner && m.role != .owner {
                Menu {
                    Picker("Access", selection: Binding(get: { m.role }, set: { r in Task { await setRole(m, r) } })) { roleOptions }
                    Divider()
                    Button("Make owner", systemImage: "crown") { handOver = m }
                    Button("Remove from trip", systemImage: "person.badge.minus", role: .destructive) { removing = m }
                } label: {
                    HStack(spacing: 4) {
                        Text(ShareCodes.label(m.role))
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold))
                    }
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.blue)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Theme.soft, in: .capsule)
                }
                .accessibilityIdentifier("member-\(m.id)")
            } else {
                Badge(text: ShareCodes.label(m.role), color: m.role == .owner ? Theme.green : Theme.muted)
            }
        }
    }

    func setRole(_ m: Member, _ r: Role) async {
        await model.run {
            let ms = try await model.service.setRole(trip: model.id, member: m.id, role: r)
            withAnimation { model.full?.members = ms }
        }
        // Handing the trip over changes what this account may do, so take the trip again from the server.
        if r == .owner { await model.load() }
    }
}

extension ISO8601DateFormatter {
    nonisolated(unsafe) static let withFraction: ISO8601DateFormatter = { let f = ISO8601DateFormatter(); f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]; return f }()
}

/// "View only · Maria's trip", shown to everyone but the owner.
struct AccessChip: View {
    @Environment(TripModel.self) private var model
    var body: some View {
        let viewer = !model.canEdit
        HStack(spacing: 6) {
            Image(systemName: viewer ? "eye" : "pencil")
            Text("\(viewer ? "View only" : "Can edit")\(model.ownerName.isEmpty ? "" : " · \(model.ownerName)'s trip")")
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(Theme.muted)
        .padding(.horizontal, 12).padding(.vertical, 7)
        .background(Theme.line.opacity(0.6), in: .capsule)
        .accessibilityIdentifier("accessChip")
    }
}

/// On checklist and shopping items only the person who added them sees.
struct OnlyYouBadge: View {
    var body: some View {
        Label("Only you", systemImage: "lock.fill")
            .labelStyle(.titleAndIcon)
            .font(.system(size: 11, weight: .semibold))
            .foregroundStyle(Theme.blue)
            .padding(.horizontal, 7).padding(.vertical, 3)
            .background(Theme.soft, in: .capsule)
    }
}

// MARK: - Join with a code

struct JoinView: View {
    var service: any TravelService
    var initialCode = ""
    /// The trip to open once joined.
    var joined: (Int) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var code = ""
    @State private var preview: JoinPreview?
    @State private var error: String?
    @State private var busy = false
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("XXXX-XXXX or a link", text: $code)
                        .font(.system(size: 22, weight: .semibold, design: .monospaced))
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .focused($focused)
                        .submitLabel(.go)
                        .onSubmit { Task { await look() } }
                        .onChange(of: code) { _, _ in preview = nil; error = nil }
                        .accessibilityIdentifier("joinCode")
                } footer: { Text("Ask the trip's owner for the code or link. Codes work for 7 days.") }

                if let error { Text(error).foregroundStyle(Theme.red) }

                if let p = preview {
                    Section {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(p.trip.title).font(Theme.title).foregroundStyle(Theme.ink)
                            Text([p.trip.destinations, Fmt.range(p.trip.startDate, p.trip.endDate)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(Theme.small).foregroundStyle(Theme.muted)
                            if let o = p.trip.ownerName, !o.isEmpty { Text("\(o)'s trip").font(Theme.small).foregroundStyle(Theme.muted) }
                        }
                        if let mine = p.memberRole {
                            Label("You're already on this trip (\(ShareCodes.label(mine).lowercased())).", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.green)
                        } else {
                            Label("You'll join as \(ShareCodes.label(p.role).lowercased()).", systemImage: p.role == .viewer ? "eye" : "pencil").foregroundStyle(Theme.ink)
                        }
                    }
                }
            }
            .navigationTitle("Join with code")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(preview == nil ? "Next" : preview?.memberRole != nil ? "Open" : "Join") { Task { preview == nil ? await look() : await join() } }
                        .disabled(!ShareCodes.looksValid(code) || busy)
                        .accessibilityIdentifier("joinGo")
                }
            }
            .onAppear {
                if !initialCode.isEmpty { code = initialCode; Task { await look() } } else { focused = true }
            }
        }
        .presentationDetents([.medium, .large])
    }

    func look() async {
        guard ShareCodes.looksValid(code) else { error = "Codes have 8 letters and numbers, like LX7K-4P9Q."; return }
        busy = true; defer { busy = false }
        do { let p = try await service.joinPreview(code: code); withAnimation(Theme.spring) { preview = p; code = ShareCodes.display(code) } }
        catch { self.error = error.localizedDescription }
    }

    func join() async {
        busy = true; defer { busy = false }
        do { let r = try await service.join(code: code); dismiss(); joined(r.tripId) }
        catch { self.error = error.localizedDescription }
    }
}

// MARK: - Invites waiting on the trips page

struct InviteCard: View {
    var invite: PendingInvite
    var accept: () -> Void
    var decline: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(invite.invitedBy.isEmpty ? "Someone" : invite.invitedBy) invited you").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            Text(invite.trip.title).font(Theme.title).foregroundStyle(Theme.ink)
            Text([Fmt.range(invite.trip.startDate, invite.trip.endDate), ShareCodes.label(invite.role).lowercased()].filter { !$0.isEmpty }.joined(separator: " · "))
                .font(Theme.small).foregroundStyle(Theme.muted)
            HStack(spacing: 10) {
                Button("Decline", action: decline).buttonStyle(.glass).accessibilityIdentifier("declineInvite-\(invite.id)")
                Button("Accept", action: accept).buttonStyle(.glassProminent).accessibilityIdentifier("acceptInvite-\(invite.id)")
            }
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(radius: Theme.rLg)
    }
}
