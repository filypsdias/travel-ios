import SwiftUI
import UserNotifications
import TravelKit

// MARK: - Trip notifications pushed by the server

/// The server pushes trip countdowns, joins and invites, changes by others and the travel-day morning.
/// The phone hands it its push token (with its time zone and language) once notifications are allowed;
/// asking happens after the first trip is made or joined, or from Account → Notifications, never at launch.
@MainActor @Observable
final class PushCenter {
    static let shared = PushCenter()

    /// A tapped notification waiting for the trips list to open it.
    var route: PushRoute?
    /// Unread notifications in the inbox, for the bell on the trips list.
    var unread = 0
    /// QA F-67: the trip's front page asks first, in the app's own words; iOS asks only after Yes.
    var offer = false
    private(set) var token: String? = UserDefaults.standard.string(forKey: "apnsToken")
    @ObservationIgnored private var service: (any TravelService)?
    @ObservationIgnored private var sent: String?
    private static let askedKey = "pushAsked"

    #if DEBUG
    static let sandbox = true
    #else
    static let sandbox = false
    #endif

    /// Signed in (or out): when notifications are allowed, ask iOS for the token; it comes back to `received`.
    func signedIn(_ service: (any TravelService)?) async {
        self.service = service
        sent = nil
        guard let service, !service.isDemo else { return }
        guard await Self.allowed() else { return }
        UIApplication.shared.registerForRemoteNotifications()
        await send()
    }

    func received(_ data: Data) {
        token = PushToken.hex(data)
        UserDefaults.standard.set(token, forKey: "apnsToken")
        Task { await send() }
    }

    /// Once per token and sign-in; the server keeps it until this iPhone signs out.
    private func send() async {
        guard let token, let service, !service.isDemo else { return }
        let key = token + TimeZone.current.identifier
        guard sent != key else { return }
        do { try await service.registerPush(token: token, sandbox: Self.sandbox, timeZone: TimeZone.current.identifier); sent = key } catch {}
    }

    /// The good moment to ask: a trip was just made or joined. Asks once; after that the switch is in Account → Notifications.
    /// QA F-67: not iOS's question straight away; the card on the trip's front page says why, and Yes asks iOS.
    func askAfterFirstTrip() async {
        guard let service, !service.isDemo, !UserDefaults.standard.bool(forKey: Self.askedKey) else { return }
        guard await UNUserNotificationCenter.current().notificationSettings().authorizationStatus == .notDetermined else { return }
        try? await Task.sleep(for: .seconds(1.2))
        offer = true
    }

    /// The card's Yes: now iOS asks.
    func acceptOffer() async {
        offer = false
        await turnOn()
    }

    /// The card's Not now: not asked again; the switch stays in Account → Notifications.
    func declineOffer() {
        offer = false
        UserDefaults.standard.set(true, forKey: Self.askedKey)
    }

    /// The system question; yes registers this iPhone for pushes.
    @discardableResult
    func turnOn() async -> Bool {
        UserDefaults.standard.set(true, forKey: Self.askedKey)
        let ok = await Reminders.requestAccess()
        if ok, let service { await signedIn(service) }
        return ok
    }

    func open(_ userInfo: [AnyHashable: Any]) {
        if let r = PushRoute(userInfo: userInfo) { route = r }
    }

    static func allowed() async -> Bool {
        [.authorized, .provisional, .ephemeral].contains(await UNUserNotificationCenter.current().notificationSettings().authorizationStatus)
    }
}

/// Only for the push token: iOS hands it to the app delegate.
final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Task { @MainActor in PushCenter.shared.received(deviceToken) }
    }
    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {}
}

/// Account → Notifications → Trips: the four switches, shared by every iPhone on the account.
struct TripPushSection: View {
    var service: any TravelService
    @State private var prefs = PushPrefs()
    @State private var saved: PushPrefs?
    @State private var loaded = false
    @State private var error: String?

    var body: some View {
        Section {
            Toggle("Trip countdown", isOn: $prefs.countdown).accessibilityIdentifier("pushCountdown")
            Toggle("Joins and invites", isOn: $prefs.joins).accessibilityIdentifier("pushJoins")
            Toggle("Trip changes", isOn: $prefs.changes).accessibilityIdentifier("pushChanges")
            Toggle("Day of travel", isOn: $prefs.travelDay).accessibilityIdentifier("pushTravelDay")
            if let error {
                Label(error, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red)
            }
        } header: {
            Text("Trips")
        } footer: {
            Text("Countdown: 30, 7 and 1 days before, at 9:00. Day of travel: at 7:00 with your first flight. Changes made by others come at most every 30 minutes per trip. Changes and joins wait until 7:00 when they happen between 22:00 and 7:00.")
        }
        .disabled(!loaded)
        .task {
            do {
                let s = try await service.pushSettings()
                prefs = s.prefs
                saved = s.prefs
            } catch { self.error = error.localizedDescription }
            loaded = true
        }
        .onChange(of: prefs) { _, new in
            guard loaded, new != saved else { return }
            saved = new
            Task {
                do { _ = try await service.savePush(new); error = nil }
                catch { self.error = error.localizedDescription }
            }
        }
    }
}
