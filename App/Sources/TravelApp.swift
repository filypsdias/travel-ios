import SwiftUI
import UserNotifications
import TravelKit

@main
struct TravelApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @State private var app: AppModel

    init() {
        UNUserNotificationCenter.current().delegate = NotificationDelegate.shared
        // Dates and amounts follow the app's language (and the phone's region); Fmt's own words come from Localizable.
        // Before the model, which reads the language picked in the app.
        AppModel.startLanguage()
        _app = State(initialValue: AppModel())
        Fmt.text = { NSLocalizedString($0, comment: "") }
        AIConsentPrompt.install()
        PlansPrompt.install()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(app)
                .environment(AppLock.shared)
                .tint(Theme.blue)
                .preferredColorScheme(.light)
        }
        .backgroundTask(.appRefresh(FlightNotifications.refreshTask)) { [app] in
            await FlightNotifications.refreshInBackground(app)
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppLock.self) private var lock

    var signedIn: Bool { app.service.map { !$0.isDemo } ?? false }
    var lockShown: Bool { lock.shown(signedIn: signedIn) }
    @Environment(\.scenePhase) private var phase

    var body: some View {
        Group {
            if let service = app.service {
                HomeView(service: service)
                    .transition(.opacity.combined(with: .scale(scale: 1.02)))
            } else if app.languageShown {
                LanguageChoiceView()
                    .transition(.opacity)
            } else if !app.introSeen {
                OnboardingView()
                    .transition(.opacity)
            } else {
                PairView()
                    .transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.45), value: app.service == nil)
        .animation(.smooth(duration: 0.45), value: app.introSeen)
        .animation(.smooth(duration: 0.45), value: app.languageShown)
        // The language picked in the app: Text and dates follow it at once; `.id` rebuilds the screens
        // whose words were read once (String(localized:) in a `let`) when the Account sheet closes.
        .environment(\.locale, Locale(identifier: app.language))
        .id(app.languageEpoch)
        // Face ID lock on top of everything (AppLock), and email links that open the app instead of Safari.
        .overlay { if lockShown { LockScreen().transition(.opacity) } }
        .animation(.smooth(duration: 0.25), value: lockShown)
        .onChange(of: phase, initial: true) { lock.phaseChanged(phase, active: signedIn) }
        .onChange(of: "\(lockShown)-\(phase)", initial: true) { LockWindow.set(lockShown, app: app, lock: lock) }
        // Ask right away when it locks with the app in front (opening it, coming back after a while).
        .task(id: "\(lock.locked)-\(phase)") {
            guard lock.locked, lockShown, phase == .active, !lock.asked else { return }
            lock.asked = true
            try? await Task.sleep(for: .milliseconds(350))
            await lock.unlock()
        }
        .selectsNumbers()
        .onOpenURL { app.open($0) }
        .onContinueUserActivity(NSUserActivityTypeBrowsingWeb) { if let url = $0.webpageURL { app.open(url) } }
        .sheet(item: Bindable(app).link) { LinkSheet(link: $0) }
        .sheet(isPresented: Bindable(app).sharePost) {
            SharePostView(flow: SharePostFlow(service: app.service, shared: [app.sharePostLink])) { app.sharePost = false }
                .environment(\.locale, Locale(identifier: app.language))
        }
        // Flight alerts: check every 2 minutes while open; ask iOS for background checks when leaving.
        // Trip notifications from the server: hand over this iPhone's push token when signed in and allowed.
        // Plans: purchases Apple has and the server doesn't yet, and new ones made elsewhere (PlanStore).
        .task(id: "plans-\(app.service == nil)-\(phase == .active)") {
            PlansPrompt.service = app.service
            guard phase == .active else { return }
            await PlanStore.shared.follow(app.service)
        }
        .task(id: "push-\(app.service == nil)-\(phase == .active)") {
            guard phase == .active else { return }
            await PushCenter.shared.signedIn(app.service)
        }
        .task(id: "\(phase)-\(app.service == nil)") {
            if phase == .background { FlightNotifications.scheduleRefresh() }
            guard phase == .active, let service = app.service else { return }
            while !Task.isCancelled {
                await FlightNotifications.sync(service)
                try? await Task.sleep(for: .seconds(120))
            }
        }
    }
}

/// Who is signed in and how the app talks to the server. The device token lives in the Keychain;
/// `-demo` on launch (UI tests, screen recordings) uses the made-up trip and never touches the network.
@MainActor @Observable
final class AppModel {
    /// The one place the app's server lives (sign-in default and the share-link fallback). Installs that saved
    /// the older travel.filipe-apps.duckdns.org address keep working: the server answers on both names.
    static let defaultServer = "https://tripola.app"

    var service: (any TravelService)?
    var userName: String = ""
    /// The signed-in person's picture (photo, avatar or initials), shown on the account button.
    var userPicture: Picture?
    var server: String = UserDefaults.standard.string(forKey: "server") ?? AppModel.defaultServer
    /// The four-page intro shows once before the first sign-in; the account menu can replay it.
    var introSeen: Bool = UserDefaults.standard.bool(forKey: "introSeen") { didSet { UserDefaults.standard.set(introSeen, forKey: "introSeen") } }
    var replayIntro = false
    /// The language picked in the app (nil: Automatic, the iPhone's), what's in use now, and a counter that
    /// rebuilds the screens after a change. `languageSeen`: the first-launch "Choose your language" was answered.
    var chosenLanguage: String? = AppLanguage.chosen
    var language: String = AppModel.resolvedLanguage
    var languageEpoch = 0
    private var languageChanged = false
    var languageSeen: Bool = UserDefaults.standard.bool(forKey: "languageSeen") { didSet { UserDefaults.standard.set(languageSeen, forKey: "languageSeen") } }
    /// First launch only, before the intro; UI tests skip it unless they pass -chooseLanguage.
    var languageShown: Bool { !languageSeen && (Self.forceLanguageChoice || (!introSeen && !Self.uiTest)) }
    /// Which form the sign-in screen opens on, picked at the end of the intro.
    var authMode: AuthMode = .register
    /// An email link (confirm the address, choose a new password) waiting to be shown.
    var link: AppLink?
    /// UX 09C: an invite code from a tapped link, kept (in memory only) through sign-in until the join screen takes it.
    var pendingJoin: String?
    /// Set when a confirmation link opened in the app worked, so the banner on Home goes away.
    var emailConfirmed = false
    /// UI tests (-demo -sharePost): the share menu's screen, with a made-up post.
    var sharePost = false
    var sharePostLink = ""

    enum AuthMode: String, CaseIterable {
        case register = "Create account", signIn = "Sign in", code = "Code"
        var label: String {
            switch self {
            case .register: String(localized: "Create account")
            case .signIn: String(localized: "Sign in")
            case .code: String(localized: "Code")
            }
        }
    }

    init() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-chooseLanguage") { languageSeen = false }
        if args.contains("-mockAuth") {
            UITestServer.install()
            // UI tests: open an email link as if it was tapped (-openLink https://console.tripola.app/verify?token=…).
            if let i = args.firstIndex(of: "-openLink"), i + 1 < args.count, let url = URL(string: args[i + 1]) {
                link = AppLink(url: url); pendingJoin = AppLink.joinCode(in: url)
            }
        }
        if args.contains("-intro") {
            // UI tests: start signed out on the first intro page.
            introSeen = false
        } else if args.contains("-demo") {
            startDemo(manyTrips: args.contains("-manyTrips"), plans: args.contains("-plans"), priceWatch: args.contains("-priceWatch"), guestTrips: args.contains("-guestTrips"), moneyAlerts: args.contains("-moneyAlerts"), closures: args.contains("-closures"), suggestions: args.contains("-suggestions"), concierge: args.contains("-concierge"), flightPrices: args.contains("-flightPrices"), pricesDown: args.contains("-pricesDown"))
        } else if let token = Keychain.read("device-token"), let url = URL(string: server) {
            service = LiveService(server: url, token: token, cache: .standard())
            userName = UserDefaults.standard.string(forKey: "userName") ?? ""
        }
        sharePost = args.contains("-demo") && args.contains("-sharePost")
        sharePostLink = args.contains("-product") ? "https://shop.example.com/p/travel-pillow" : "https://www.instagram.com/p/\(args.contains("-noCaption") ? "no-caption" : "demo")/"
        Self.syncShareMenu()
    }

    /// Keeps what Share → Tripola needs (SharedLogin) the same as here: sign-in, server, language and app lock.
    static func syncShareMenu() {
        guard !uiTest else { return }
        SharedLogin.save(Keychain.read("device-token").map {
            SharedLogin(token: $0, server: UserDefaults.standard.string(forKey: "server") ?? defaultServer, language: AppLanguage.chosen, locked: UserDefaults.standard.bool(forKey: "appLock"))
        })
    }

    func startDemo(manyTrips: Bool = false, plans: Bool = false, priceWatch: Bool = false, guestTrips: Bool = false, moneyAlerts: Bool = false, closures: Bool = false, suggestions: Bool = false, concierge: Bool = false, flightPrices: Bool = false, pricesDown: Bool = false) {
        introSeen = true
        service = DemoService(manyTrips: manyTrips, plans: plans, priceWatch: priceWatch, guestTrips: guestTrips, moneyAlerts: moneyAlerts, closures: closures, suggestions: suggestions, concierge: concierge, flightPrices: flightPrices, pricesDown: pricesDown)
        userName = "Alex"
    }

    static func serverURL(_ server: String) throws -> (String, URL) {
        var s = server.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { s = defaultServer }
        if !s.hasPrefix("http") { s = "https://" + s }
        while s.hasSuffix("/") { s.removeLast() }
        guard let url = URL(string: s) else { throw APIError(status: 400, message: String(localized: "That server address doesn't look right.")) }
        return (s, url)
    }

    func pair(server: String, code: String, then celebrate: @MainActor () async -> Void = {}) async throws {
        let (s, url) = try Self.serverURL(server)
        let result = try await LiveService.pair(server: url, code: code, deviceName: UIDevice.current.name)
        await celebrate()
        finish(result, s, url)
    }

    func register(server: String, name: String, email: String, password: String, then celebrate: @MainActor () async -> Void = {}) async throws {
        let (s, url) = try Self.serverURL(server)
        let result = try await LiveService.register(server: url, name: name, email: email, password: password, deviceName: UIDevice.current.name)
        await celebrate()
        finish(result, s, url)
    }

    func signIn(server: String, email: String, password: String, then celebrate: @MainActor () async -> Void = {}) async throws {
        let (s, url) = try Self.serverURL(server)
        let result = try await LiveService.signIn(server: url, email: email, password: password, deviceName: UIDevice.current.name)
        await celebrate()
        finish(result, s, url)
    }

    /// Sign in with Apple: the identity token, the raw nonce Apple got the hash of, and the name Apple gives only the first time.
    func signInWithApple(server: String, identityToken: String, authorizationCode: String?, nonce: String, name: String?, then celebrate: @MainActor () async -> Void = {}) async throws {
        let (s, url) = try Self.serverURL(server)
        let result = try await LiveService.signInWithApple(server: url, identityToken: identityToken, authorizationCode: authorizationCode, nonce: nonce, name: name, deviceName: UIDevice.current.name)
        await celebrate()
        finish(result, s, url)
    }

    /// Sign in with Google: Google's ID token and the raw nonce Google got the hash of.
    func signInWithGoogle(server: String, idToken: String, nonce: String, then celebrate: @MainActor () async -> Void = {}) async throws {
        let (s, url) = try Self.serverURL(server)
        let result = try await LiveService.signInWithGoogle(server: url, idToken: idToken, nonce: nonce, deviceName: UIDevice.current.name)
        await celebrate()
        finish(result, s, url)
    }

    /// A new password from a reset link signs this iPhone in with it (the server signed out every other session).
    func resetPassword(token: String, password: String) async throws {
        let (s, url) = try Self.serverURL(server)
        finish(try await LiveService.resetPassword(server: url, token: token, password: password, deviceName: UIDevice.current.name), s, url)
    }

    /// A tapped Tripola link; anything that isn't one of the email links is ignored. Not in the demo.
    func open(_ url: URL) {
        guard !(service?.isDemo ?? false) else { return }
        if let code = AppLink.joinCode(in: url) { pendingJoin = code; return }
        guard let link = AppLink(url: url) else { return }
        self.link = link
    }

    private func finish(_ result: PairResult, _ s: String, _ url: URL) {
        introSeen = true
        languageSeen = true
        Keychain.save("device-token", result.token)
        UserDefaults.standard.set(s, forKey: "server")
        UserDefaults.standard.set(result.user.name, forKey: "userName")
        self.server = s
        userName = result.user.name
        let live = LiveService(server: url, token: result.token, cache: .standard())
        // A chat somebody else left on this iPhone is never opened under this account.
        PlannerModel.forget()
        service = live
        // One language for the account: a pick on this iPhone goes to the server, otherwise the account's is used here.
        if let chosen = chosenLanguage {
            if result.user.lang != chosen { Task { try? await live.setLanguage(chosen) } }
        } else if let lang = result.user.lang, AppLanguage.codes.contains(lang), lang != language {
            apply(lang)
            languageEpoch += 1
        }
        Self.syncShareMenu()
    }

    func signOut() async {
        if let service { await service.signOut() }
        AppLock.shared.signedOut()
        Keychain.delete("device-token")
        Self.syncShareMenu()
        Reminders.clearAll()
        FlightNotifications.clear()
        PlannerModel.forget()
        userPicture = nil
        service = nil
    }

    /// The server already removed the account and its devices: forget the token and go back to the sign-in screen.
    func accountDeleted() async {
        (service as? LiveService)?.cache.clear()
        AppLock.shared.signedOut()
        Keychain.delete("device-token")
        Self.syncShareMenu()
        UserDefaults.standard.removeObject(forKey: "userName")
        Reminders.clearAll()
        FlightNotifications.clear()
        PlannerModel.forget()
        userName = ""
        authMode = .register
        service = nil
    }

    /// Signed out, so this goes straight to the server address on the sign-in screen.
    func forgotPassword(server: String, email: String) async throws {
        try await LiveService.forgotPassword(server: try Self.serverURL(server).1, email: email)
    }
}

extension AppModel {
    static var uiTest: Bool {
        let args = ProcessInfo.processInfo.arguments
        return args.contains("-demo") || args.contains("-intro") || args.contains("-mockAuth")
    }
    static var forceLanguageChoice: Bool { ProcessInfo.processInfo.arguments.contains("-chooseLanguage") }

    /// The iPhone's own languages, remembered while Automatic is on: once a language is picked,
    /// AppleLanguages holds just that one, so Locale.preferredLanguages no longer says what the phone uses.
    static var deviceLanguages: [String] {
        UserDefaults.standard.stringArray(forKey: "deviceLanguages") ?? Locale.preferredLanguages
    }
    static var resolvedLanguage: String { AppLanguage.chosen ?? AppLanguage.match(deviceLanguages) }

    /// At launch, before any screen: UI tests start on Automatic (their -AppleLanguages decides) unless they pass
    /// -keepLanguage; then strings, dates and amounts follow the saved pick.
    static func startLanguage() {
        let args = ProcessInfo.processInfo.arguments
        if uiTest && !args.contains("-keepLanguage") {
            AppLanguage.chosen = nil
            UserDefaults.standard.removeObject(forKey: "AppleLanguages")
        }
        if AppLanguage.chosen == nil { UserDefaults.standard.set(Locale.preferredLanguages, forKey: "deviceLanguages") }
        LanguageBundle.use(AppLanguage.chosen)
        Fmt.locale = AppLanguage.chosen.map { Locale(identifier: $0) } ?? Locale.current
    }

    /// Strings, dates and amounts in `code` from now on, and on the next launch too (AppleLanguages).
    fileprivate func apply(_ code: String?) {
        AppLanguage.chosen = code
        chosenLanguage = code
        if let code { UserDefaults.standard.set([code], forKey: "AppleLanguages") } else { UserDefaults.standard.removeObject(forKey: "AppleLanguages") }
        LanguageBundle.use(code)
        Fmt.locale = code.map { Locale(identifier: $0) } ?? Locale(identifier: AppLanguage.match(Self.deviceLanguages))
        language = Self.resolvedLanguage
        Self.syncShareMenu()
    }

    /// Account → App language. Text switches at once; the rest when the sheet closes. Saved on the account too,
    /// so emails, notifications and the AI answer in it.
    func setLanguage(_ code: String?) {
        guard code != chosenLanguage else { return }
        apply(code)
        languageChanged = true
        if let service { Task { try? await service.setLanguage(code ?? "") } }
    }

    func rebuildForLanguage() {
        guard languageChanged else { return }
        languageChanged = false
        languageEpoch += 1
    }

    /// First launch: tapping a language shows the screen in it right away, before Continue.
    func preview(language code: String) {
        LanguageBundle.use(code)
        language = code
    }

    /// Continue on the first-launch screen. Keeping the iPhone's language leaves it on Automatic.
    func chooseFirstLanguage(_ code: String) {
        apply(code == AppLanguage.match(Self.deviceLanguages) ? nil : code)
        languageSeen = true
        languageEpoch += 1
    }
}

enum Keychain {
    static func save(_ key: String, _ value: String) {
        delete(key)
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecValueData as String: Data(value.utf8), kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly]
        SecItemAdd(q as CFDictionary, nil)
    }
    static func read(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key,
                                kSecReturnData as String: true, kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }
    static func delete(_ key: String) {
        SecItemDelete([kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key] as CFDictionary)
    }
}
