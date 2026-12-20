import SwiftUI
import ObjectiveC
import TravelKit

/// Makes NSLocalizedString and String(localized:) answer in the language picked in the app, straight away:
/// Bundle.main looks its strings up in that language's .lproj. SwiftUI's Text follows the root's `locale`.
final class LanguageBundle: Bundle {
    nonisolated(unsafe) static var chosen: Bundle?

    override func localizedString(forKey key: String, value: String?, table tableName: String?) -> String {
        if let b = Self.chosen { return b.localizedString(forKey: key, value: value, table: tableName) }
        return super.localizedString(forKey: key, value: value, table: tableName)
    }

    /// nil for Automatic: the phone's own order of languages again.
    static func use(_ code: String?) {
        if object_getClass(Bundle.main) != LanguageBundle.self { object_setClass(Bundle.main, LanguageBundle.self) }
        chosen = code.flatMap { c in
            (Bundle.main.path(forResource: c, ofType: "lproj") ?? (c == "en" ? Bundle.main.path(forResource: "Base", ofType: "lproj") : nil)).flatMap(Bundle.init(path:))
        }
    }

    /// `key` in `code`, read straight from that language's .lproj: String(localized:) can miss the swap above.
    static func string(_ key: String, in code: String) -> String {
        let path = Bundle.main.path(forResource: code, ofType: "lproj") ?? (code == "en" ? Bundle.main.path(forResource: "Base", ofType: "lproj") : nil)
        return path.flatMap(Bundle.init(path:))?.localizedString(forKey: key, value: key, table: nil) ?? key
    }
}

/// One row per language, written in itself, with a tick on the one in use.
struct LanguageList: View {
    /// nil is Automatic (follow the iPhone); `automatic` adds that row.
    var selected: String?
    var automatic: Bool
    var pick: (String?) -> Void

    var body: some View {
        if automatic {
            row(id: "language-auto", selected == nil, pick: { pick(nil) }) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Automatic").foregroundStyle(Theme.ink)
                    Text("Same as your iPhone: \(name(AppLanguage.match(AppModel.deviceLanguages)))").font(.system(size: 13)).foregroundStyle(Theme.muted)
                }
            }
        }
        ForEach(AppLanguage.all) { o in
            row(id: "language-\(o.code)", selected == o.code, pick: { pick(o.code) }) {
                Text(verbatim: o.name).foregroundStyle(Theme.ink)
                    // Read in its own language by VoiceOver.
                    .environment(\.locale, Locale(identifier: o.code))
            }
        }
    }

    func name(_ code: String) -> String { AppLanguage.all.first { $0.code == code }?.name ?? code }

    func row<L: View>(id: String, _ on: Bool, pick: @escaping () -> Void, @ViewBuilder label: () -> L) -> some View {
        Button(action: pick) {
            HStack {
                label()
                Spacer()
                if on { Image(systemName: "checkmark").font(.system(size: 15, weight: .bold)).foregroundStyle(Theme.blue) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
        .accessibilityIdentifier(id)
    }
}

/// First launch, before the intro and the account: "Choose your language", the iPhone's language ticked.
struct LanguageChoiceView: View {
    @Environment(AppModel.self) private var app
    @State private var picked = AppLanguage.match(Locale.preferredLanguages)

    var body: some View {
        VStack(spacing: 0) {
            VStack(spacing: 10) {
                PlaneMascot(mood: .wave, size: 96)
                Wordmark(height: 22)
                Text("Choose your language").font(Theme.display(26)).foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("languageTitle")
                Text("You can change it later in Account.").font(Theme.small).foregroundStyle(Theme.muted)
            }
            .padding(.top, 28).padding(.bottom, 16)
            List {
                LanguageList(selected: picked, automatic: false) { if let c = $0 { withAnimation(Theme.spring) { picked = c; app.preview(language: c) } } }
            }
            .scrollContentBackground(.hidden)
            .accessibilityIdentifier("languageList")
            Button {
                app.chooseFirstLanguage(picked)
            } label: {
                Text("Continue").font(.system(size: 17, weight: .semibold)).frame(maxWidth: .infinity).padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.large)
            .padding(.horizontal, 24).padding(.bottom, 12)
            .accessibilityIdentifier("languageContinue")
        }
        .background(OnboardingView.background.ignoresSafeArea())
        .preferredColorScheme(.light)
    }
}

/// Account → App language: Automatic and the 10 languages. A pick applies at once and is saved on the account,
/// so emails, notifications and the AI's replies come in it too.
struct LanguageSettingsView: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            Section {
                LanguageList(selected: app.chosenLanguage, automatic: true) { code in
                    withAnimation(Theme.spring) { app.setLanguage(code) }
                }
            } footer: {
                Text("Tripola switches right away. Emails, notifications and the AI's replies use this language too.")
            }
        }
        // Read through the swapped bundle and keyed to the language, so this page itself switches at once.
        .navigationTitle(LanguageBundle.string("App language", in: app.language))
        .navigationBarTitleDisplayMode(.inline)
        .environment(\.locale, Locale(identifier: app.language))
        .id(app.language)
    }
}
