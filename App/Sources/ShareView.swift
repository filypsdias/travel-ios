import SwiftUI
import UIKit
import TravelKit

// Sharing a trip between accounts (src/sharing.mjs on the server). The owner shares with an invite code
// (link, WhatsApp or read out; 7 days, any number of uses) or invites someone who already uses Tripola by
// email, who then accepts on their trips page. Owners manage people; editors change plans; viewers look,
// tick the checklist for themselves and keep their own private items.
//
// Every sharing screen wears the intro's sky and plane: a big left-aligned title, one short line, the code in
// eight boxes and one main button, like a one-time-code screen.

// MARK: - Shared pieces

/// The sign-in sky: soft blue fading to paper, clouds drifting across the top.
struct ShareSky: View {
    var body: some View {
        ZStack(alignment: .top) {
            OnboardingView.background
            LinearGradient(colors: [Color(hex: 0xCFE3FF), Color(hex: 0xE6F0FF), OnboardingView.background], startPoint: .top, endPoint: .center)
            SkyClouds().frame(height: 300)
        }
        .ignoresSafeArea()
    }
}

/// Where the plane is during its loop-the-loop: offset, tilt and which way it faces.
struct Flight { var x: CGFloat = 0; var y: CGFloat = 0; var r: Double = 0; var sx: CGFloat = 1 }

/// The mascot cruising in from a pin along a dotted route. Bump `flight` to send it once around the sky
/// (a code that works), `cheer` to make it hop.
struct ShareHero: View {
    var mood: PlaneMascot.Mood = .idle
    var cheer = 0
    var flight = 0
    var tint = Theme.blue
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let start = CGPoint(x: w * 0.06, y: h * 0.82), end = CGPoint(x: w * 0.6, y: h * 0.5)
            ZStack(alignment: .topLeading) {
                Path { p in
                    p.move(to: start)
                    p.addQuadCurve(to: end, control: CGPoint(x: w * 0.26, y: h * 0.05))
                }
                .stroke(tint.opacity(0.3), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [1, 9]))
                Image(systemName: "mappin.circle.fill").font(.system(size: 22)).foregroundStyle(tint, Color.white)
                    .position(start)
                PlaneMascot(mood: mood, cheer: cheer, size: 118)
                    .keyframeAnimator(initialValue: Flight(), trigger: reduceMotion ? 0 : flight) { v, f in
                        v.scaleEffect(x: f.sx, y: 1).rotationEffect(.degrees(f.r)).offset(x: f.x, y: f.y)
                    } keyframes: { _ in
                        // Climb right, turn back over the top, sweep left across the sky, dip and land where it started.
                        KeyframeTrack(\.x) {
                            CubicKeyframe(46, duration: 0.3)
                            CubicKeyframe(0, duration: 0.25)
                            CubicKeyframe(-w * 0.5, duration: 0.4)
                            CubicKeyframe(-w * 0.58, duration: 0.2)
                            CubicKeyframe(-w * 0.3, duration: 0.3)
                            SpringKeyframe(0, duration: 0.45, spring: Spring(stiffness: 280, damping: 22))
                        }
                        KeyframeTrack(\.y) {
                            CubicKeyframe(-30, duration: 0.3)
                            CubicKeyframe(-52, duration: 0.25)
                            CubicKeyframe(-34, duration: 0.4)
                            CubicKeyframe(14, duration: 0.2)
                            CubicKeyframe(30, duration: 0.3)
                            SpringKeyframe(0, duration: 0.45, spring: Spring(stiffness: 280, damping: 22))
                        }
                        KeyframeTrack(\.r) {
                            CubicKeyframe(-18, duration: 0.3)
                            CubicKeyframe(-8, duration: 0.25)
                            CubicKeyframe(6, duration: 0.4)
                            CubicKeyframe(-14, duration: 0.2)
                            CubicKeyframe(-10, duration: 0.3)
                            SpringKeyframe(0, duration: 0.45, spring: Spring(stiffness: 280, damping: 22))
                        }
                        KeyframeTrack(\.sx) {
                            LinearKeyframe(1, duration: 0.42)
                            SpringKeyframe(-1, duration: 0.2, spring: Spring(stiffness: 620, damping: 36))
                            LinearKeyframe(-1, duration: 0.53)
                            SpringKeyframe(1, duration: 0.2, spring: Spring(stiffness: 620, damping: 36))
                            LinearKeyframe(1, duration: 0.55)
                        }
                    }
                    .position(x: w * 0.74, y: h * 0.48)
            }
        }
        .frame(height: 150)
        .accessibilityHidden(true)
    }
}

/// Title and one line under it, as on the sign-in screens.
struct ShareHeader: View {
    var title: String
    var subtitle: String
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 31, weight: .bold)).kerning(-0.6).foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
            Text(subtitle).font(Theme.body).lineSpacing(2).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// An eight-character code in boxes, XXXX–XXXX. Shows a code, or the one being typed with a caret in the next box.
struct CodeBoxes: View {
    var code: String
    var focused = false
    var failed = false
    @State private var caretOn = true

    var body: some View {
        let chars = Array(ShareCodes.clean(code).prefix(8))
        HStack(spacing: 6) {
            ForEach(0..<8, id: \.self) { i in
                if i == 4 { Capsule().fill(Theme.muted.opacity(0.35)).frame(width: 10, height: 3) }
                box(i < chars.count ? String(chars[i]) : nil, current: focused && i == chars.count)
            }
        }
        .onAppear { withAnimation(.easeInOut(duration: 0.55).repeatForever()) { caretOn = false } }
    }

    func box(_ c: String?, current: Bool) -> some View {
        let fill: Color = c != nil || current ? .white : Color(hex: 0xE9EDF4)
        let edge: Color = failed ? Theme.red : current ? Theme.blue : c != nil ? Theme.line : .clear
        return ZStack {
            RoundedRectangle(cornerRadius: 14).fill(fill)
            RoundedRectangle(cornerRadius: 14).strokeBorder(edge, lineWidth: failed || current ? 2 : 1)
            if let c {
                Text(c).font(.system(size: 24, weight: .bold, design: .rounded)).foregroundStyle(failed ? Theme.red : Theme.ink)
                    .transition(.scale(scale: 0.6).combined(with: .opacity))
            } else if current {
                Capsule().fill(Theme.blue).frame(width: 2, height: 24).opacity(caretOn ? 1 : 0.15)
            }
        }
        .frame(height: 54)
        .shadow(color: current ? Theme.blue.opacity(0.18) : .clear, radius: 6)
        .animation(Motion.settle, value: c)
    }
}

/// One shake, left-right, when a code doesn't work.
struct Shake: ViewModifier {
    var trigger: Int
    func body(content: Content) -> some View {
        content.keyframeAnimator(initialValue: CGFloat(0), trigger: trigger) { v, x in v.offset(x: x) } keyframes: { _ in
            KeyframeTrack {
                LinearKeyframe(-10, duration: 0.06); LinearKeyframe(10, duration: 0.08); LinearKeyframe(-7, duration: 0.07)
                LinearKeyframe(6, duration: 0.07); SpringKeyframe(0, duration: 0.2)
            }
        }
    }
}

/// The big buttons: one blue (or green) main action, white ones beside it.
struct SkyButton: View {
    var title: String
    var symbol: String? = nil
    var color: Color = Theme.blue
    var enabled = true
    var busy = false
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if busy { ProgressView().tint(.white) } else {
                    Text(title)
                    if let symbol { Image(systemName: symbol) }
                }
            }
            .font(.system(size: 18, weight: .bold))
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity).frame(height: 56)
            .background(enabled ? color : Color(hex: 0x93C0FB), in: .rect(cornerRadius: 18))
            .shadow(color: enabled ? color.opacity(0.35) : .clear, radius: 12, y: 8)
        }
        .buttonStyle(PressStyle(scale: 0.97))
        .disabled(!enabled || busy)
    }
}

struct GhostLabel: View {
    var title: String
    var symbol: String
    var body: some View {
        HStack(spacing: 8) { Image(systemName: symbol); Text(title) }
            .font(.system(size: 16, weight: .semibold))
            .foregroundStyle(Theme.ink)
            .frame(maxWidth: .infinity).frame(height: 52)
            .background(.white, in: .rect(cornerRadius: 16))
            .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.line))
    }
}

/// Enough of a trip to decide: cover, name, whose and when, and what you'll be able to do.
struct TripPeek: View {
    var trip: InviteTrip
    var role: Role
    var already: Role? = nil
    var showOwner = true

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 16).fill(Covers.gradient(seed: trip.id))
                    .overlay(Image(systemName: "mountain.2.fill").font(.system(size: 24)).foregroundStyle(.white.opacity(0.85)))
                    .frame(width: 62, height: 62)
                VStack(alignment: .leading, spacing: 3) {
                    Text(trip.title).font(.system(size: 18, weight: .bold)).foregroundStyle(Theme.ink)
                    Text(subtitle).font(Theme.small).foregroundStyle(Theme.muted)
                }
            }
            HStack(spacing: 8) {
                if let already {
                    chip(String(localized: "You're on this trip · \(ShareCodes.label(already))"), "checkmark.circle.fill", Theme.green, Theme.green.opacity(0.12))
                } else {
                    chip(role == .viewer ? String(localized: "View only") : String(localized: "You'll be able to edit"), role == .viewer ? "eye" : "pencil", Theme.blue, Theme.soft)
                }
                if let n = trip.memberCount, n > 0 { chip(String(localized: "\(n) people going"), "person.2", Color(hex: 0x2B4A7A), Color(hex: 0xEEF3FB)) }
            }
        }
        .card(radius: 22)
    }

    var subtitle: String {
        var parts: [String] = []
        if showOwner, let o = trip.ownerName, !o.isEmpty { parts.append(String(localized: "\(o)'s trip")) }
        let dates = Fmt.range(trip.startDate, trip.endDate)
        if !dates.isEmpty { parts.append(dates) }
        if !showOwner, let d = trip.destinations, !d.isEmpty { parts.append(d) }
        return parts.joined(separator: " · ")
    }

    func chip(_ t: String, _ s: String, _ fg: Color, _ bg: Color) -> some View {
        Label(t, systemImage: s).font(.system(size: 13, weight: .semibold)).foregroundStyle(fg)
            .padding(.horizontal, 10).padding(.vertical, 7)
            .background(bg, in: .rect(cornerRadius: 10))
    }
}

/// "You're in": the mascot in a round badge with a tick, one line, one button.
struct JoinedView: View {
    var trip: InviteTrip
    var role: Role
    var open: () -> Void
    @State private var cheer = 0
    @State private var shown = false

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 40)
            ZStack(alignment: .bottomTrailing) {
                Circle().fill(RadialGradient(colors: [Color(hex: 0xDCEBFF), Color(hex: 0xCFE3FD)], center: .center, startRadius: 0, endRadius: 80))
                    .frame(width: 160, height: 160)
                    .overlay(PlaneMascot(mood: .cheer, cheer: cheer, size: 124).offset(y: -4))
                Image(systemName: "checkmark").font(.system(size: 20, weight: .heavy)).foregroundStyle(.white)
                    .frame(width: 46, height: 46)
                    .background(Theme.green, in: .circle)
                    .overlay(Circle().stroke(OnboardingView.background, lineWidth: 4))
                    .scaleEffect(shown ? 1 : 0.2).opacity(shown ? 1 : 0)
                    .offset(x: -4, y: -8)
            }
            VStack(spacing: 10) {
                Text("You're in").font(.system(size: 31, weight: .bold)).kerning(-0.6).foregroundStyle(Theme.ink)
                    .accessibilityIdentifier("joinedTitle")
                Text(line).font(Theme.body).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 34)
            Spacer()
            SkyButton(title: String(localized: "Open trip"), symbol: "airplane", action: open)
                .accessibilityIdentifier("joinOpenTrip")
        }
        .padding(.horizontal, 24).padding(.bottom, 24)
        .sensoryFeedback(.success, trigger: shown)
        .onAppear {
            withAnimation(Motion.settle.delay(0.25)) { shown = true }
            Task { try? await Task.sleep(nanoseconds: 300_000_000); cheer += 1 }
        }
    }

    var line: String {
        let owner = trip.ownerName ?? ""
        let what = role == .viewer ? String(localized: "You can follow the plans and keep your own items.") : owner.isEmpty ? String(localized: "You can edit the plans too.") : String(localized: "You can edit plans with \(owner).")
        return String(localized: "\(trip.title) is now in your trips.\n\(what)")
    }
}

private func squareButton(_ symbol: String, filled: Bool) -> some View {
    Image(systemName: symbol).font(.system(size: 16, weight: .semibold))
        .foregroundStyle(filled ? .white : Theme.ink)
        .frame(width: 44, height: 44)
        .background(filled ? Theme.ink : .white, in: .rect(cornerRadius: 14))
        .shadow(color: .black.opacity(filled ? 0.18 : 0.06), radius: 10, y: 4)
}

// MARK: - Owner: invite with a code

struct ShareCodeView: View {
    @Environment(TripModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var code: ShareCode?
    @State private var loaded = false
    @State private var newRole: Role = .viewer
    @State private var copied = false
    @State private var confirmNew = false
    @State private var confirmOff = false
    @State private var busy = false
    @State private var cheer = 0
    /// Off when this screen was opened from who's going.
    var showsPeopleLink = true
    var onLeft: (() -> Void)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ShareHero(mood: busy ? .fly : .idle, cheer: cheer)
                ShareHeader(title: String(localized: "Invite to \(model.trip?.title ?? String(localized: "this trip"))"),
                            subtitle: code == nil && loaded ? String(localized: "Make a code anyone can use to join. It works for 7 days, for as many people as you like.")
                                                             : String(localized: "Anyone with this code can join. It works for 7 days, for as many people as you like."))
                ErrorBanner(message: Bindable(model).error).padding(.top, 12)
                CodeBoxes(code: code?.code ?? "")
                    .redacted(reason: loaded ? [] : .placeholder)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(code.map { ShareCodes.display($0.code) } ?? String(localized: "No code"))
                    .accessibilityIdentifier("shareCode")
                    .padding(.top, 24)
                    .opacity(code == nil && loaded ? 0.5 : 1)
                RoleSwitch(role: code?.role ?? newRole) { r in
                    if code != nil { Task { await setCodeRole(r) } } else { withAnimation(Motion.follow) { newRole = r } }
                }
                .padding(.top, 18)
                if code != nil {
                    Text("Changing access applies to people who join from now on.").font(Theme.small).foregroundStyle(Theme.muted)
                        .multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.top, 8)
                }

                if let code {
                    SkyButton(title: String(localized: "Send on WhatsApp"), symbol: "message.fill", color: Theme.green) { openURL(whatsApp(code)) }
                        .accessibilityIdentifier("shareWhatsApp")
                        .padding(.top, 20)
                    HStack(spacing: 12) {
                        Button {
                            UIPasteboard.general.string = code.link
                            withAnimation { copied = true }
                            Task { try? await Task.sleep(nanoseconds: 1_800_000_000); withAnimation { copied = false } }
                        } label: { GhostLabel(title: copied ? String(localized: "Copied") : String(localized: "Copy link"), symbol: copied ? "checkmark" : "link") }
                        .buttonStyle(.press)
                        .sensoryFeedback(.success, trigger: copied) { _, new in new }
                        .accessibilityIdentifier("copyLink")
                        ShareLink(item: URL(string: code.link) ?? URL(string: AppModel.defaultServer)!, message: Text(message(code))) {
                            GhostLabel(title: String(localized: "More"), symbol: "square.and.arrow.up")
                        }
                        .buttonStyle(.press)
                    }
                    .padding(.top, 12)
                    HStack(spacing: 6) {
                        Text("Ends \(ends(code.expiresAt)) ·").foregroundStyle(Theme.muted)
                        Button("New code") { confirmNew = true }.foregroundStyle(Theme.blue)
                            .accessibilityIdentifier("newCode")
                        Text(verbatim: "·").foregroundStyle(Theme.muted)
                        Button("Turn off") { confirmOff = true }.foregroundStyle(Theme.red)
                            .accessibilityIdentifier("turnOffCode")
                    }
                    .font(.system(size: 15, weight: .semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 18)
                } else if loaded {
                    SkyButton(title: String(localized: "Make a code"), symbol: "key.horizontal.fill", busy: busy) { Task { await makeCode(newRole) } }
                        .accessibilityIdentifier("makeCode")
                        .padding(.top, 20)
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 32)
        }
        .background { ShareSky() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .toolbar {
            if showsPeopleLink { ToolbarItem(placement: .topBarLeading) {
                NavigationLink { PeopleView(showsCodeLink: false, onLeft: onLeft) } label: { Image(systemName: "person.2") }
                    .accessibilityLabel("Who's going").accessibilityIdentifier("openPeople")
            } }
        }
        .task {
            do { code = try await model.service.shareCode(trip: model.id); newRole = code?.role ?? .viewer } catch { model.error = error.localizedDescription }
            withAnimation { loaded = true }
        }
        .confirmationDialog("Turn off the invite code?", isPresented: $confirmOff, titleVisibility: .visible) {
            Button("Turn off", role: .destructive) { Task { if await model.run({ try await model.service.revokeShareCode(trip: model.id) }) { withAnimation(Theme.spring) { code = nil } } } }
        } message: { Text("Nobody else can join with it. People already on the trip stay.") }
        .confirmationDialog("Make a new code?", isPresented: $confirmNew, titleVisibility: .visible) {
            Button("New code", role: .destructive) { if let c = code { Task { await makeCode(c.role) } } }
        } message: { Text("The current code and link stop working. People already on the trip stay.") }
    }

    func message(_ c: ShareCode) -> String {
        String(localized: "Join \"\(model.trip?.title ?? String(localized: "our trip"))\" on Tripola: \(c.link)\nOr open Tripola and enter the code \(ShareCodes.display(c.code)). It works for 7 days.")
    }
    func whatsApp(_ c: ShareCode) -> URL {
        var u = URLComponents(string: "https://wa.me/")!
        u.queryItems = [URLQueryItem(name: "text", value: message(c))]
        return u.url!
    }
    func ends(_ iso: String) -> String {
        guard let d = ISO8601DateFormatter.withFraction.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return String(localized: "in 7 days") }
        return d.formatted(.dateTime.day().month(.abbreviated))
    }
    func makeCode(_ r: Role) async {
        busy = true; defer { busy = false }
        if await model.run({ let c = try await model.service.newShareCode(trip: model.id, role: r); withAnimation(Theme.spring) { code = c } }) { cheer += 1 }
    }
    func setCodeRole(_ r: Role) async {
        await model.run { let c = try await model.service.setShareRole(trip: model.id, role: r); withAnimation(Motion.follow) { code = c } }
    }
}

/// View only or Can edit, with what each one means underneath.
struct RoleSwitch: View {
    var role: Role
    var set: (Role) -> Void
    @Namespace private var ns

    var body: some View {
        HStack(spacing: 0) {
            option(.viewer, String(localized: "View only"), String(localized: "tick & add own items"))
            option(.editor, String(localized: "Can edit"), String(localized: "change the plans"))
        }
        .padding(4)
        .background(Color(hex: 0xE6EAF1), in: .rect(cornerRadius: 14))
        .accessibilityIdentifier("codeRole")
        .sensoryFeedback(.selection, trigger: role)
    }

    func option(_ r: Role, _ title: String, _ sub: String) -> some View {
        let on = role == r
        return Button { set(r) } label: {
            VStack(spacing: 1) {
                Text(title).font(.system(size: 15, weight: .semibold)).foregroundStyle(on ? Theme.ink : Theme.muted)
                Text(sub).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Theme.muted.opacity(0.8))
            }
            .frame(maxWidth: .infinity).padding(.vertical, 9)
            .background {
                if on { RoundedRectangle(cornerRadius: 11).fill(.white).shadow(color: .black.opacity(0.08), radius: 4, y: 2).matchedGeometryEffect(id: "on", in: ns) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: - Who's going

struct PeopleView: View {
    @Environment(TripModel.self) private var model
    @State private var code: ShareCode?
    @State private var email = ""
    @State private var inviteRole: Role = .viewer
    @State private var busy = false
    @State private var meId: Int?
    @State private var confirmLeave = false
    @State private var handOver: Member?
    @State private var removing: Member?
    /// nil offline, or on a server without them: then nothing about guests shows.
    @State private var guests: GuestList?
    @FocusState private var emailFocused: Bool
    /// Off when this screen was opened from the code screen itself.
    var showsCodeLink = true
    var onLeft: (() -> Void)?

    var body: some View {
        let members = model.full?.members ?? []
        let invites = model.full?.invites ?? []
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ShareHeader(title: String(localized: "Who's going"), subtitle: subtitle).padding(.top, 8)
                ErrorBanner(message: Bindable(model).error).padding(.top, 12)

                if model.isOwner {
                    inviteRow.padding(.top, 20)
                } else if model.trip != nil {
                    accessCard.padding(.top, 20)
                }

                Text(invites.isEmpty ? "On this trip · \(members.count)" : "On this trip · \(members.count) · \(invites.count) invited")
                    .font(.system(size: 13, weight: .bold)).kerning(0.4).textCase(.uppercase)
                    .foregroundStyle(Theme.muted.opacity(0.8))
                    .padding(.top, 22).padding(.leading, 4)
                VStack(spacing: 0) {
                    ForEach(Array(members.enumerated()), id: \.element.id) { i, m in
                        if i > 0 { Divider().padding(.leading, 64) }
                        memberRow(m)
                    }
                    ForEach(invites) { inv in
                        Divider().padding(.leading, 64)
                        inviteRow(inv)
                    }
                }
                .background(.white, in: .rect(cornerRadius: 20))
                .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.line))
                .padding(.top, 10)

                if model.isOwner && showsCodeLink {
                    NavigationLink { ShareCodeView(showsPeopleLink: false, onLeft: onLeft) } label: { codeRow }
                        .buttonStyle(.press)
                        .accessibilityIdentifier("openCode")
                        .padding(.top, 16)
                }

                if model.isOwner {
                    Text("Tap someone's access to change it, make them owner or remove them.")
                        .font(Theme.small).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity).padding(.top, 22)
                    if let list = Binding($guests) { GuestsSection(list: list).padding(.top, 26) }
                } else if model.trip != nil {
                    Button("Leave trip") { confirmLeave = true }
                        .font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.red)
                        .frame(maxWidth: .infinity).padding(.top, 26)
                        .accessibilityIdentifier("leaveTrip")
                    Text("Your private items on this trip are deleted. You can join again with a new code.")
                        .font(.system(size: 13)).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                        .frame(maxWidth: .infinity).padding(.top, 6)
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .background { ShareSky() }
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
        .task {
            meId = try? await model.service.me().user.id
            if model.isOwner && showsCodeLink { code = try? await model.service.shareCode(trip: model.id) }
            if model.isOwner { guests = try? await model.service.guests(trip: model.id) }
        }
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

    var subtitle: String {
        if model.isOwner { return String(localized: "Invite someone who already uses Tripola. They get a card to accept.") }
        let whose = model.ownerName.isEmpty ? String(localized: "A shared trip.") : String(localized: "\(model.ownerName)'s trip.")
        return model.canEdit ? String(localized: "\(whose) You can change the plans, the checklist and shopping.") : String(localized: "\(whose) You can view it, tick things off and add your own items.")
    }

    // MARK: Owner: invite by email

    var inviteRow: some View {
        HStack(spacing: 10) {
            TextField("Their email", text: $email)
                .keyboardType(.emailAddress).textInputAutocapitalization(.never).autocorrectionDisabled()
                .focused($emailFocused)
                .submitLabel(.send)
                .onSubmit { Task { await invite() } }
                .padding(.horizontal, 16).frame(height: 52)
                .background(emailFocused ? Color.white : Color(hex: 0xE9EDF4), in: .rect(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).stroke(emailFocused ? Theme.blue : .clear, lineWidth: 1.5))
                .accessibilityIdentifier("inviteEmail")
            Menu {
                Picker("Joins as", selection: $inviteRole) {
                    Text("View only").tag(Role.viewer)
                    Text("Can edit").tag(Role.editor)
                }
            } label: {
                HStack(spacing: 5) {
                    Text(ShareCodes.label(inviteRole))
                    Image(systemName: "chevron.down").font(.system(size: 11, weight: .bold)).foregroundStyle(Theme.muted)
                }
                .font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                .padding(.horizontal, 14).frame(height: 52)
                .background(.white, in: .rect(cornerRadius: 16))
                .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(Theme.line))
            }
            .accessibilityIdentifier("inviteRole")
            Button { Task { await invite() } } label: {
                Group { if busy { ProgressView().tint(.white) } else { Image(systemName: "paperplane.fill") } }
                    .font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                    .frame(width: 52, height: 52)
                    .background(email.contains("@") ? Theme.blue : Color(hex: 0x93C0FB), in: .rect(cornerRadius: 16))
            }
            .buttonStyle(PressStyle(scale: 0.92))
            .disabled(!email.contains("@") || busy)
            .accessibilityLabel("Invite")
            .accessibilityIdentifier("sendInvite")
        }
    }

    func invite() async {
        guard email.contains("@") else { return }
        busy = true; defer { busy = false }
        await model.run {
            let sent = try await model.service.inviteMember(trip: model.id, email: email, role: inviteRole)
            withAnimation(Theme.spring) { model.full?.invites = sent }
            email = ""; emailFocused = false
        }
    }

    var codeRow: some View {
        HStack(spacing: 12) {
            Image(systemName: "key.horizontal.fill").font(.system(size: 18)).foregroundStyle(Theme.blue)
                .frame(width: 42, height: 42).background(Theme.soft, in: .rect(cornerRadius: 12))
            VStack(alignment: .leading, spacing: 2) {
                Text("Invite code").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(code.map { "\(ShareCodes.display($0.code)) · \(ShareCodes.label($0.role))" } ?? String(localized: "Share by link or WhatsApp"))
                    .font(.system(size: 13.5)).foregroundStyle(Theme.muted)
            }
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted.opacity(0.6))
        }
        .card(radius: 20, padding: 14)
    }

    // MARK: Viewer or editor: your access

    var accessCard: some View {
        HStack(spacing: 12) {
            Image(systemName: model.canEdit ? "pencil" : "eye").font(.system(size: 19, weight: .medium)).foregroundStyle(Color(hex: 0x2B4A7A))
                .frame(width: 44, height: 44).background(Color(hex: 0xEEF3FB), in: .rect(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 2) {
                Text("You: \(model.canEdit ? String(localized: "Can edit") : String(localized: "View only"))").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                Text(model.canEdit ? String(localized: "Only \(model.ownerName.isEmpty ? String(localized: "the owner") : model.ownerName) can share the trip and change who's in")
                                   : String(localized: "Your ticks and \"Only you\" items are yours alone"))
                    .font(.system(size: 13.5)).foregroundStyle(Theme.muted)
            }
        }
        .card(radius: 20, padding: 14)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("yourAccess")
    }

    // MARK: Rows

    func memberRow(_ m: Member) -> some View {
        HStack(spacing: 12) {
            Avatars(members: [m])
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(m.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                    if m.id == meId { Text("(you)").font(.system(size: 16)).foregroundStyle(Theme.muted.opacity(0.7)) }
                }
                Text(model.isOwner ? m.email : ShareCodes.label(m.role)).font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 6)
            if model.isOwner && m.role != .owner {
                Menu {
                    Picker("Access", selection: Binding(get: { m.role }, set: { r in Task { await setRole(m, r) } })) {
                        Text("View only").tag(Role.viewer)
                        Text("Can edit").tag(Role.editor)
                    }
                    Divider()
                    Button("Make owner", systemImage: "crown") { handOver = m }
                    Button("Remove from trip", systemImage: "person.badge.minus", role: .destructive) { removing = m }
                } label: {
                    rolePill(m.role, chevron: true)
                }
                .accessibilityIdentifier("member-\(m.id)")
            } else {
                rolePill(m.role, chevron: false)
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }

    func inviteRow(_ i: SentInvite) -> some View {
        HStack(spacing: 12) {
            Avatars(names: [i.name.isEmpty ? i.email : i.name]).saturation(0).opacity(0.6)
            VStack(alignment: .leading, spacing: 2) {
                Text(i.name.isEmpty ? i.email : i.name).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink)
                Text("Invited · \(ShareCodes.label(i.role).lowercased()) once they accept").font(.system(size: 13)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            Spacer(minLength: 6)
            Text("Invited").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color(hex: 0xB26A00))
                .padding(.horizontal, 9).padding(.vertical, 6).background(Color(hex: 0xFFF4E0), in: .rect(cornerRadius: 9))
            if model.isOwner {
                Button {
                    Task { await model.run { let left = try await model.service.cancelInvite(trip: model.id, invite: i.id); withAnimation { model.full?.invites = left } } }
                } label: { Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.muted).frame(width: 28, height: 28) }
                .buttonStyle(.plain)
                .accessibilityLabel("Cancel invite")
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
    }

    func rolePill(_ r: Role, chevron: Bool) -> some View {
        HStack(spacing: 4) {
            Text(ShareCodes.label(r))
            if chevron { Image(systemName: "chevron.down").font(.system(size: 10, weight: .bold)) }
        }
        .font(.system(size: 13, weight: .semibold))
        .foregroundStyle(r == .owner ? Theme.blue : Theme.muted)
        .padding(.horizontal, 9).padding(.vertical, 6)
        .background(r == .owner ? Theme.soft : Color(hex: 0xEEF1F6), in: .rect(cornerRadius: 9))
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
        let access = viewer ? String(localized: "View only") : String(localized: "Can edit")
        HStack(spacing: 6) {
            Image(systemName: viewer ? "eye" : "pencil")
            Text(model.ownerName.isEmpty ? access : String(localized: "\(access) · \(model.ownerName)'s trip"))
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
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var raw = ""
    @State private var preview: JoinPreview?
    @State private var cardShown = false
    @State private var failed = false
    @State private var error: String?
    @State private var shakes = 0
    @State private var busy = false
    @State private var mood: PlaneMascot.Mood = .idle
    @State private var flight = 0
    @State private var cheer = 0
    @State private var done: JoinResult?
    @FocusState private var focused: Bool

    var code: String { String(ShareCodes.clean(raw).prefix(8)) }

    var body: some View {
        NavigationStack {
            Group {
                if let done, let p = preview {
                    JoinedView(trip: p.trip, role: done.role) { dismiss(); joined(done.tripId) }
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else {
                    entry
                }
            }
            .background { ShareSky() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbar {
                if done == nil {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel", systemImage: "xmark") { dismiss() }.accessibilityIdentifier("joinCancel")
                    }
                }
            }
            .onAppear {
                if !initialCode.isEmpty { raw = initialCode } else { focused = true }
            }
        }
        .presentationDetents([.large])
        .sensoryFeedback(.success, trigger: flight)
        .sensoryFeedback(.error, trigger: shakes)
    }

    var entry: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                ShareHero(mood: mood, cheer: cheer, flight: flight, tint: failed ? Theme.red : Theme.blue)
                ShareHeader(title: String(localized: "Join a trip"), subtitle: String(localized: "Type the 8-character code someone sent you, or paste their link."))
                ZStack {
                    CodeBoxes(code: code, focused: focused && preview == nil, failed: failed)
                        .modifier(Shake(trigger: shakes))
                        .accessibilityHidden(true)
                    // One invisible field takes the typing and pasting; the boxes only show it. No placeholder: it would show
                    // through the clear text in the first box. VoiceOver reads the label instead.
                    TextField(String(), text: $raw)
                        .keyboardType(.asciiCapable)
                        .textInputAutocapitalization(.characters).autocorrectionDisabled()
                        .textContentType(.oneTimeCode)
                        .foregroundStyle(.clear).tint(.clear)
                        .frame(maxWidth: .infinity).frame(height: 54)
                        .focused($focused)
                        .submitLabel(.go)
                        .onSubmit { Task { await primary() } }
                        .accessibilityLabel("Invite code")
                        .accessibilityValue(ShareCodes.display(code))
                        .accessibilityIdentifier("joinCode")
                }
                .padding(.top, 24)
                .onChange(of: raw) { _, v in
                    let c = String(ShareCodes.clean(v).prefix(8))
                    if v != c { raw = c; return }
                    if preview != nil || failed || error != nil {
                        withAnimation(Motion.soft) { preview = nil; cardShown = false; failed = false; error = nil }
                    }
                    if ShareCodes.looksValid(c) { Task { await look() } }
                }

                if let error {
                    Text(error).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.red)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 10)
                        .transition(.opacity)
                        .accessibilityIdentifier("joinError")
                } else if preview == nil {
                    HStack {
                        Text("Letters and numbers only").foregroundStyle(Theme.muted)
                        Spacer()
                        PasteButton(payloadType: String.self) { items in
                            if let s = items.first { Task { @MainActor in raw = s } }
                        }
                        .labelStyle(.titleOnly)
                        .buttonBorderShape(.capsule)
                        .tint(Theme.blue)
                        .controlSize(.small)
                        .accessibilityIdentifier("pasteLink")
                    }
                    .font(.system(size: 14))
                    .padding(.top, 12)
                }

                if let p = preview, cardShown {
                    TripPeek(trip: p.trip, role: p.role, already: p.memberRole)
                        .padding(.top, 22)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                SkyButton(title: buttonTitle, symbol: "airplane", enabled: preview != nil ? cardShown : ShareCodes.looksValid(code) && !failed, busy: busy) {
                    Task { await primary() }
                }
                .accessibilityIdentifier("joinGo")
                .padding(.top, 20)

                if preview == nil {
                    Text(failed ? "Ask the owner for a new code." : "No code? Ask the trip owner to send one.")
                        .font(.system(size: 15)).foregroundStyle(Theme.muted)
                        .frame(maxWidth: .infinity).padding(.top, 20)
                }
                if failed {
                    VStack(spacing: 12) {
                        PasteButton(payloadType: String.self) { items in
                            if let s = items.first { Task { @MainActor in raw = s } }
                        }
                        .buttonBorderShape(.capsule).tint(Theme.blue)
                        Button("Your trips") { dismiss() }.font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.blue)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("joinBack")
                    }
                    .frame(maxWidth: .infinity).padding(.top, 14)
                }
            }
            .padding(.horizontal, 24).padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    var buttonTitle: String {
        guard let p = preview else { return String(localized: "Check code") }
        return p.memberRole != nil ? String(localized: "Open trip") : String(localized: "Join trip")
    }

    func primary() async {
        if preview == nil { await look() } else if cardShown { await join() }
    }

    func look() async {
        guard ShareCodes.looksValid(code), !busy, preview == nil else { return }
        let asked = code
        busy = true; defer { busy = false }
        do {
            let p = try await service.joinPreview(code: asked)
            guard asked == code else { return }
            focused = false
            preview = p
            // The plane does a lap of the sky, then the trip slides in under the code.
            mood = .fly
            flight += 1
            try? await Task.sleep(nanoseconds: reduceMotion ? 150_000_000 : 1_900_000_000)
            mood = .cheer; cheer += 1
            withAnimation(Motion.soft) { cardShown = true }
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            if mood == .cheer { mood = .idle }
        } catch {
            guard asked == code else { return }
            let gone = (error as? APIError).map { [400, 403, 404, 410].contains($0.status) } ?? false
            withAnimation(Motion.settle) {
                failed = gone
                self.error = gone ? String(localized: "That code doesn't work. It may have ended or been turned off.") : error.localizedDescription
            }
            shakes += 1
        }
    }

    func join() async {
        guard let p = preview else { return }
        busy = true; defer { busy = false }
        do {
            let r = try await service.join(code: code)
            if p.memberRole != nil { dismiss(); joined(r.tripId); return }
            withAnimation(Motion.soft) { done = r }
        } catch { withAnimation { self.error = error.localizedDescription } }
    }
}

// MARK: - Invites waiting on the trips page

/// The card on the trips page. Tapping it opens the invite in full.
struct InviteCard: View {
    var invite: PendingInvite
    var open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack(spacing: 14) {
                RoundedRectangle(cornerRadius: 14).fill(Covers.gradient(seed: invite.trip.id))
                    .overlay(Image(systemName: "envelope.open.fill").font(.system(size: 20)).foregroundStyle(.white))
                    .frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 3) {
                    Text("\(invite.invitedBy.isEmpty ? String(localized: "Someone") : invite.invitedBy) invited you").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.blue)
                    Text(invite.trip.title).font(Theme.title).foregroundStyle(Theme.ink)
                    Text([Fmt.range(invite.trip.startDate, invite.trip.endDate), ShareCodes.label(invite.role)].filter { !$0.isEmpty }.joined(separator: " · "))
                        .font(Theme.small).foregroundStyle(Theme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted.opacity(0.6))
            }
            .card(radius: Theme.rLg)
        }
        .buttonStyle(.press)
        .accessibilityIdentifier("invite-\(invite.id)")
    }
}

/// "Rosa invited you": the trip, what you'll be able to do, Accept or Decline.
struct InviteSheet: View {
    var invite: PendingInvite
    var service: any TravelService
    /// The invite was answered: the trip id when accepted and opened, nil when declined.
    var answered: (Int?) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var error: String?
    @State private var done: JoinResult?
    @State private var cheer = 0
    /// UX 09B: the owner cancelled it, or it was already answered elsewhere.
    @State private var gone = false

    var body: some View {
        NavigationStack {
            Group {
                if let done {
                    JoinedView(trip: invite.trip, role: done.role) { dismiss(); answered(done.tripId) }
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                } else if gone {
                    // No trip details here: the invite doesn't give access any more.
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ShareHero(mood: .idle, cheer: 0, tint: Theme.red)
                            ShareHeader(title: String(localized: "This invite no longer works"),
                                        subtitle: String(localized: "Ask the trip owner to invite you again."))
                            SkyButton(title: String(localized: "Your trips"), busy: false) { dismiss() }
                                .accessibilityIdentifier("inviteGone")
                                .padding(.top, 20)
                        }
                        .padding(.horizontal, 24).padding(.bottom, 32)
                    }
                    .onDisappear { answered(nil) }
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 0) {
                            ShareHero(mood: .wave, cheer: cheer)
                            ShareHeader(title: String(localized: "\(invite.invitedBy.isEmpty ? String(localized: "Someone") : invite.invitedBy) invited you"),
                                        subtitle: String(localized: "Join the trip to see the days, bookings and checklist together."))
                            TripPeek(trip: invite.trip, role: invite.role, showOwner: false).padding(.top, 22)
                            if let error {
                                Text(error).font(Theme.small).foregroundStyle(Theme.red).padding(.top, 12)
                            }
                            SkyButton(title: String(localized: "Accept invite"), busy: busy) { Task { await accept() } }
                                .accessibilityIdentifier("acceptInvite-\(invite.id)")
                                .padding(.top, 20)
                            Button("Decline") { Task { await decline() } }
                                .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.muted)
                                .frame(maxWidth: .infinity).padding(.top, 16)
                                .accessibilityIdentifier("declineInvite-\(invite.id)")
                        }
                        .padding(.horizontal, 24).padding(.bottom, 32)
                    }
                }
            }
            .background { ShareSky() }
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackgroundVisibility(.hidden, for: .navigationBar)
            .toolbar {
                if done == nil {
                    ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                }
            }
            .onAppear { Task { try? await Task.sleep(nanoseconds: 400_000_000); cheer += 1 } }
        }
        .presentationDetents([.large])
    }

    func accept() async {
        busy = true; defer { busy = false }
        do { let r = try await service.acceptInvite(invite.id); withAnimation(Motion.soft) { done = r } }
        catch { fail(error) }
    }
    func decline() async {
        busy = true; defer { busy = false }
        do { _ = try await service.declineInvite(invite.id); dismiss(); answered(nil) }
        catch { fail(error) }
    }
    private func fail(_ error: Error) {
        withAnimation(Motion.soft) {
            if (error as? APIError)?.status == 404 { gone = true } else { self.error = error.localizedDescription }
        }
    }
}
