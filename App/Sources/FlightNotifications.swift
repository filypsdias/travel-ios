import SwiftUI
import UserNotifications
import BackgroundTasks
import TravelKit

// MARK: - Flight alerts on the iPhone

/// Flight alerts come from the phone reading the server's list of alerts (trip notifications are pushed, see PushCenter): check-in and airport reminders are scheduled on the phone (they fire even offline),
/// and updated / took off / landed / possible delay show when the app checks: every 2 minutes while
/// it's open, and whenever iOS lets it refresh in the background.
@MainActor
enum FlightNotifications {
    static let refreshTask = "com.filypsdias.tripola.flight-alerts"
    static let prefix = "flight-"
    private static let ledgerKey = "flightAlertLedger"

    static func sync(_ service: any TravelService) async {
        guard !service.isDemo else { return }
        let center = UNUserNotificationCenter.current()
        let settings = await center.notificationSettings()
        guard [.authorized, .provisional, .ephemeral].contains(settings.authorizationStatus) else { return }
        guard let feed = try? await service.alertFeed() else { return }
        let plan = AlertPlanner.plan(feed, ledger: ledger, now: Date())
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        for a in plan.schedule {
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, a.date.timeIntervalSinceNow), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: prefix + a.id, content: content(a), trigger: trigger))
        }
        for a in plan.show {
            try? await center.add(UNNotificationRequest(identifier: prefix + "now-" + a.id, content: content(a), trigger: nil))
        }
        ledger = plan.ledger
    }

    /// iOS woke the app in the background: ask for the next wake-up, then check.
    static func refreshInBackground(_ app: AppModel) async {
        scheduleRefresh()
        if let service = app.service { await sync(service) }
    }

    /// iOS decides when; 15 minutes is only the earliest.
    static func scheduleRefresh() {
        let req = BGAppRefreshTaskRequest(identifier: refreshTask)
        req.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        try? BGTaskScheduler.shared.submit(req)
    }

    static func sendTest() async {
        let c = UNMutableNotificationContent()
        c.title = String(localized: "Notifications are on")
        c.body = String(localized: "You'll get your flight alerts here.")
        c.sound = .default
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: prefix + "test", content: c, trigger: UNTimeIntervalNotificationTrigger(timeInterval: 2, repeats: false)))
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: ledgerKey)
    }

    private static func content(_ a: FlightAlert) -> UNMutableNotificationContent {
        let c = UNMutableNotificationContent()
        c.title = a.title
        c.body = a.body
        c.sound = .default
        c.threadIdentifier = "flight-\(a.itemId)"
        c.userInfo = ["tripId": a.tripId, "itemId": a.itemId]
        return c
    }

    private static var ledger: AlertLedger {
        get { UserDefaults.standard.data(forKey: ledgerKey).flatMap { try? JSONDecoder().decode(AlertLedger.self, from: $0) } ?? AlertLedger() }
        set { UserDefaults.standard.set(try? JSONEncoder().encode(newValue), forKey: ledgerKey) }
    }
}

/// Alerts also show while the app is open (iOS hides them by default); tapping one opens its trip.
final class NotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationDelegate()
    func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }
    func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        // Read here: userInfo isn't Sendable, the route is.
        guard let route = PushRoute(userInfo: response.notification.request.content.userInfo) else { return }
        await MainActor.run { PushCenter.shared.route = route }
    }
}

// MARK: - Account → Notifications

/// The same choices as the website's Account → Notifications (they're shared), plus this iPhone's permission.
struct NotificationsView: View {
    var service: any TravelService
    @State private var prefs = NotifyPrefs()
    @State private var saved: NotifyPrefs?
    @State private var options = NotifyOptions.standard
    @State private var status: UNAuthorizationStatus = .notDetermined
    @State private var loaded = false
    @State private var error: String?
    @State private var testSent = false

    var body: some View {
        List {
            Section {
                switch status {
                case .authorized, .provisional, .ephemeral:
                    Label("On for this iPhone", systemImage: "bell.badge.fill").foregroundStyle(Theme.green)
                    Button { Task { await FlightNotifications.sendTest(); testSent = true } } label: {
                        Label(testSent ? "Test sent" : "Send a test", systemImage: testSent ? "checkmark" : "paperplane")
                    }
                    .accessibilityIdentifier("notifyTest")
                case .denied:
                    Label("Notifications are off for Tripola", systemImage: "bell.slash").foregroundStyle(Theme.orange)
                    Button("Open iPhone Settings") {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    }
                default:
                    Button { Task { await turnOn() } } label: { Label("Turn on", systemImage: "bell") }
                        .accessibilityIdentifier("notifyTurnOn")
                }
            } header: {
                Text("This iPhone")
            } footer: {
                Text("Check-in and airport reminders are set on the iPhone, so they arrive even offline. Updates, take-off and landing arrive when Tripola checks: every 2 minutes while it's open, and in the background when iOS allows, which can be late.")
            }
            TripPushSection(service: service)
            Section {
                Toggle("Check in", isOn: $prefs.checkin.on).accessibilityIdentifier("notifyCheckin")
                if prefs.checkin.on {
                    Picker("How early", selection: $prefs.checkin.hours) {
                        ForEach(options.checkin, id: \.self) { Text(Self.hours($0)).tag($0) }
                    }
                }
                Toggle("Go to the airport", isOn: $prefs.leave.on)
                if prefs.leave.on {
                    Picker("How early", selection: $prefs.leave.hours) {
                        ForEach(options.leave, id: \.self) { Text(Self.hours($0)).tag($0) }
                    }
                }
                Toggle("Flight updated", isOn: $prefs.changes)
                Toggle("Took off and landed", isOn: $prefs.live)
                Toggle("Possible delay", isOn: $prefs.delay)
            } header: {
                Text("Flight alerts")
            } footer: {
                Text("\"Flight updated\" goes to the others on the trip when someone changes a flight's time. \"Possible delay\" means the plane isn't in the air 20 minutes after its time. These choices are shared with the website.")
            }
            if let error {
                Label(error, systemImage: "exclamationmark.circle.fill").font(Theme.small).foregroundStyle(Theme.red)
            }
        }
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .disabled(!loaded)
        .task {
            status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
            do {
                let s = try await service.notifySettings()
                prefs = s.prefs
                saved = s.prefs
                if let o = s.options { options = o }
            } catch { self.error = error.localizedDescription }
            loaded = true
        }
        .onChange(of: prefs) { _, new in
            guard loaded, new != saved else { return }
            saved = new
            Task {
                do { _ = try await service.saveNotify(new); error = nil; await FlightNotifications.sync(service) }
                catch { self.error = error.localizedDescription }
            }
        }
    }

    private func turnOn() async {
        await PushCenter.shared.turnOn()
        status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        await FlightNotifications.sync(service)
    }

    static func hours(_ h: Double) -> String {
        h == h.rounded() ? String(localized: "\(Int(h)) hours before") : String(localized: "\(Int(h))½ hours before")
    }
}
