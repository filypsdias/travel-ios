import SwiftUI
import TravelKit

/// The drawer behind the profile picture on the trips list: who is signed in, the profile, settings and help, the ways to
/// start a trip, and signing out. It slides in from the left; a tap beside it, a swipe back or Close puts it away.
struct AccountDrawer: View {
    enum Choice { case profile, settings, intro, signOut, start(StartChoice) }

    var service: any TravelService
    var close: () -> Void
    var pick: (Choice) -> Void
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    @State private var drag: CGFloat = 0

    var body: some View {
        GeometryReader { g in
            let width = min(340, g.size.width * 0.86)
            ZStack(alignment: .leading) {
                Color.black.opacity(shown || reduceMotion ? 0.38 * (1 + drag / width) : 0)
                    .ignoresSafeArea()
                    .contentShape(.rect)
                    .onTapGesture(perform: leave)
                    .accessibilityHidden(true)
                panel
                    .frame(width: width)
                    .frame(maxHeight: .infinity)
                    .background {
                        UnevenRoundedRectangle(bottomTrailingRadius: 28, topTrailingRadius: 28).fill(Theme.paper)
                            .shadow(color: .black.opacity(0.18), radius: 24, x: 6)
                            .ignoresSafeArea()
                    }
                    .offset(x: (shown || reduceMotion ? 0 : -width - 40) + drag)
            }
            .simultaneousGesture(
                DragGesture(minimumDistance: 16)
                    .onChanged { v in if abs(v.translation.width) > abs(v.translation.height) || drag != 0 { drag = max(-width, min(0, v.translation.width)) } }
                    .onEnded { v in
                        if drag < -width / 3 || (drag < 0 && v.predictedEndTranslation.width < -width * 0.6) { leave() }
                        else { withAnimation(Theme.spring) { drag = 0 } }
                    }
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape, leave)
        .accessibilityIdentifier("accountDrawer")
        .onAppear { withAnimation(Theme.spring) { shown = true } }
    }

    /// Slides out first, then goes.
    private func leave() {
        guard !reduceMotion else { close(); return }
        withAnimation(.easeOut(duration: 0.22)) { shown = false } completion: { close() }
    }

    private var panel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                who
                group {
                    row("Profile and photo", "Name, picture and travel preferences", "person.crop.circle", id: "openProfile") { pick(.profile) }
                    line
                    row("Settings and data", "Language, notifications and privacy", "gearshape", id: "openAccount") { pick(.settings) }
                    line
                    row("Help and intro", "Replay the introduction", "questionmark.circle", id: "openHelp") { pick(.intro) }
                }
                group {
                    row("Plan a trip with AI", nil, "sparkles", id: "drawerPlan") { pick(.start(.ai)) }
                    line
                    row("Add a trip yourself", nil, "square.and.pencil", id: "drawerAdd") { pick(.start(.manual)) }
                    line
                    row("Join a trip with a code", nil, "key.horizontal", id: "drawerJoin") { pick(.start(.join)) }
                }
                group {
                    if service.isDemo { row("Leave the demo", nil, "rectangle.portrait.and.arrow.right", color: Theme.red, id: "walletSignOut") { pick(.signOut) } }
                    else { row("Sign out", "On this iPhone only", "rectangle.portrait.and.arrow.right", color: Theme.red, id: "walletSignOut") { pick(.signOut) } }
                }
            }
            .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 24)
        }
        .scrollBounceBehavior(.basedOnSize)
        .scrollIndicators(.hidden)
    }

    private var who: some View {
        HStack(spacing: 12) {
            Group {
                if let picture = app.userPicture, picture.kind != "initials" { PersonAvatar(picture: picture, name: app.userName, size: 52) }
                else {
                    Group {
                        if app.userName.isEmpty { Image(systemName: "person.fill").font(.system(size: 21, weight: .semibold)) }
                        else { Text(Wallet.initials(app.userName)).font(.system(size: 20, weight: .bold)) }
                    }
                    .foregroundStyle(.white).frame(width: 52, height: 52).background(Theme.blue, in: .circle)
                }
            }
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Group { if app.userName.isEmpty { Text("Signed in") } else { Text(verbatim: app.userName) } }
                    .font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                Text(service.isDemo ? "Demo trip — nothing is saved" : "Account").font(Theme.small).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            Button(action: leave) {
                Image(systemName: "xmark").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.muted)
                    .frame(width: 32, height: 32).background(Theme.line, in: .circle)
                    .frame(width: 44, height: 44).contentShape(.rect)
            }
            .buttonStyle(.press)
            .accessibilityLabel("Close")
            .accessibilityIdentifier("closeDrawer")
        }
        .padding(.leading, 4)
    }

    private func group<C: View>(@ViewBuilder _ rows: () -> C) -> some View {
        VStack(spacing: 0) { rows() }.card(radius: Theme.rLg, padding: 0)
    }
    private var line: some View { Divider().padding(.leading, 66) }

    private func row(_ title: LocalizedStringKey, _ text: LocalizedStringKey?, _ symbol: String, color: Color = Theme.blue, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(color)
                    .frame(width: 38, height: 38).background(color.opacity(0.12), in: .rect(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.system(size: 16, weight: .semibold)).foregroundStyle(color == Theme.red ? Theme.red : Theme.ink)
                    if let text { Text(text).font(.system(size: 13)).foregroundStyle(Theme.muted) }
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            .frame(minHeight: 58)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Text(title))
        .accessibilityHint(text.map { Text($0) } ?? Text(verbatim: ""))
        .accessibilityIdentifier(id)
    }
}
