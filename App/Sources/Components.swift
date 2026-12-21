import SwiftUI
import TravelKit
import CoreImage.CIFilterBuiltins
import UserNotifications

// MARK: - Images behind sign-in

@MainActor
final class ImageCache {
    static let shared = ImageCache()
    private let cache = NSCache<NSString, UIImage>()
    func get(_ key: String) -> UIImage? { cache.object(forKey: key as NSString) }
    func set(_ key: String, _ image: UIImage) { cache.setObject(image, forKey: key as NSString) }
}

/// Loads a photo or file through the signed-in service (Bearer token, offline copy).
/// Two other kinds of path: "asset:name" draws one of the app's bundled images (demo mode), and an https address
/// (a Wikimedia Commons preview) is fetched plainly, so the device's sign-in never goes to another site.
struct RemoteImage: View {
    var path: String?
    var service: any TravelService
    var contentMode: ContentMode = .fill
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
                    .transition(.opacity)
            } else {
                Rectangle().fill(Theme.line.opacity(0.6))
            }
        }
        .task(id: path) {
            guard let path else { return }
            if path.hasPrefix("asset:") { image = UIImage(named: String(path.dropFirst(6))); return }
            if let hit = ImageCache.shared.get(path) { image = hit; return }
            if let data = try? await Self.load(path, service), let ui = UIImage(data: data) {
                ImageCache.shared.set(path, ui)
                withAnimation(.easeOut(duration: 0.25)) { image = ui }
            }
        }
    }

    static func load(_ path: String, _ service: any TravelService) async throws -> Data {
        guard path.hasPrefix("https://"), let url = URL(string: path) else { return try await service.file(path) }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.setValue("TravelApp/1.0 (iOS; family trip planner)", forHTTPHeaderField: "User-Agent")
        let (data, res) = try await URLSession.shared.data(for: req)
        guard (res as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return data
    }
}

// MARK: - Destination photos

enum Covers {
    /// Bundled destination photos (see CREDITS.md), picked by words in the trip's destinations.
    static func asset(for text: String) -> String? {
        let t = text.lowercased()
        if t.contains("orlando") || t.contains("disney") { return "cover-orlando" }
        if t.contains("miami") || t.contains("florida") || t.contains("beach") { return "cover-miami" }
        if t.contains("lisbon") || t.contains("lisboa") || t.contains("porto") || t.contains("portugal") { return "cover-lisbon" }
        return nil
    }
    static func gradient(seed: Int) -> LinearGradient {
        let pairs: [(UInt32, UInt32)] = [(0x0A84FF, 0x5AC8FA), (0x7A5AF8, 0x0A84FF), (0x12A594, 0x0A84FF), (0xF5A524, 0xE5484D)]
        let p = pairs[abs(seed) % pairs.count]
        return LinearGradient(colors: [Color(hex: p.0), Color(hex: p.1)], startPoint: .topLeading, endPoint: .bottomTrailing)
    }
}

struct CoverImage: View {
    var title: String
    var destinations: String?
    var cover: PhotoURLs?
    var seed: Int
    var service: any TravelService

    var body: some View {
        Color.clear.overlay {
            if let path = cover?.display ?? cover?.thumb {
                RemoteImage(path: path, service: service)
            } else if let name = Covers.asset(for: (destinations ?? "") + " " + title) {
                Image(name).resizable().scaledToFill()
            } else {
                Covers.gradient(seed: seed)
                    .overlay(Image(systemName: "globe.americas.fill").font(.system(size: 64)).foregroundStyle(.white.opacity(0.35)))
            }
        }
        .clipped()
    }
}

// MARK: - Plane mascot

struct PlaneValues {
    var x: CGFloat = -0.12
    var y: CGFloat = 0.78
    var angle: Double = -18
    var scale: CGFloat = 0.85
}

/// A little plane that flies across a cover photo, banking as it climbs, then waits and comes round again.
struct FlyingPlane: View {
    var size: CGFloat = 24
    var body: some View {
        GeometryReader { g in
            Image(systemName: "airplane")
                .font(.system(size: size, weight: .semibold))
                .foregroundStyle(.white)
                .shadow(color: .black.opacity(0.25), radius: 6, y: 3)
                .keyframeAnimator(initialValue: PlaneValues(), repeating: true) { view, v in
                    view
                        .rotationEffect(.degrees(v.angle))
                        .scaleEffect(v.scale)
                        .position(x: g.size.width * v.x, y: g.size.height * v.y)
                } keyframes: { _ in
                    KeyframeTrack(\.x) {
                        CubicKeyframe(0.45, duration: 1.8)
                        CubicKeyframe(1.15, duration: 2.0)
                        LinearKeyframe(1.15, duration: 4.0)
                    }
                    KeyframeTrack(\.y) {
                        CubicKeyframe(0.42, duration: 1.8)
                        CubicKeyframe(0.18, duration: 2.0)
                        LinearKeyframe(0.18, duration: 4.0)
                    }
                    KeyframeTrack(\.angle) {
                        SpringKeyframe(-28, duration: 1.2)
                        SpringKeyframe(-10, duration: 1.4)
                        SpringKeyframe(-16, duration: 1.2)
                        LinearKeyframe(-16, duration: 4.0)
                    }
                    KeyframeTrack(\.scale) {
                        CubicKeyframe(1.05, duration: 1.8)
                        CubicKeyframe(0.7, duration: 2.0)
                        LinearKeyframe(0.7, duration: 4.0)
                    }
                }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Boarding pass codes

enum CodeImage {
    /// Redraws a pass code natively so it stays sharp at any size.
    static func make(_ text: String?, format: CodeFormat?) -> UIImage? {
        guard let text, !text.isEmpty else { return nil }
        let data = Data(text.utf8)
        let output: CIImage?
        switch format ?? .qr {
        case .aztec:
            let f = CIFilter.aztecCodeGenerator(); f.message = data; f.correctionLevel = 23; output = f.outputImage
        case .pdf417:
            let f = CIFilter.pdf417BarcodeGenerator(); f.message = data; output = f.outputImage
        case .code128:
            let f = CIFilter.code128BarcodeGenerator(); f.message = data; f.quietSpace = 4; output = f.outputImage
        case .qr, .dataMatrix:
            let f = CIFilter.qrCodeGenerator(); f.message = data; f.correctionLevel = "M"; output = f.outputImage
        }
        guard let output else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 12, y: 12))
        guard let cg = CIContext().createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - Offline banner

struct OfflineBanner: View {
    var service: any TravelService
    @State private var offline = false
    var body: some View {
        Group {
            if offline {
                Label("Offline · showing the copy saved on this iPhone", systemImage: "icloud.slash")
                    .font(.system(size: 13, weight: .medium))
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .glassEffect(.regular.tint(Theme.orange.opacity(0.25)), in: .capsule)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .task {
            guard let live = service as? LiveService else { return }
            while !Task.isCancelled {
                let now = live.status.offline
                if now != offline { withAnimation(Theme.spring) { offline = now } }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }
}

// MARK: - Confirm-your-email banner

/// A gentle reminder at the top of Home while the account's email isn't confirmed: Resend, then sent / wait / error.
/// It never blocks anything, and hiding it lasts until the app is next opened. The link in the email opens the
/// app (universal links, see LinkSheet) or, without the app, the website's /verify page; either way it goes away.
struct VerifyBanner: View {
    var service: any TravelService
    @Environment(AppModel.self) private var app
    enum Step: Equatable { case idle, sending, sent, wait(Int), failed }
    @State private var email: String?
    @State private var step = Step.idle
    @State private var hidden = false

    var body: some View {
        Group {
            if let email, !hidden {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top, spacing: 10) {
                        Image(systemName: "envelope.badge").foregroundStyle(Theme.orange).font(.system(size: 17, weight: .semibold))
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Confirm your email").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                            Text("We sent a link to \(email). Open it to confirm your address.")
                                .font(.system(size: 13)).foregroundStyle(Theme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                            note
                        }
                        Spacer(minLength: 0)
                        Button { withAnimation(Theme.spring) { hidden = true } } label: { Image(systemName: "xmark").font(.footnote.weight(.semibold)) }
                            .tint(Theme.muted)
                            .accessibilityLabel("Hide")
                            .accessibilityIdentifier("verifyHide")
                    }
                    Button { Task { await resend() } } label: {
                        HStack(spacing: 6) {
                            if step == .sending { ProgressView().controlSize(.small) }
                            else if step == .sent { Image(systemName: "checkmark") }
                            Text(step == .sending ? LocalizedStringKey("Sending…") : "Resend the link")
                        }
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(Theme.ink)
                    .disabled(step != .idle && step != .failed)
                    .accessibilityIdentifier("verifyResend")
                }
                .padding(14)
                .glassEffect(.regular.tint(Theme.orange.opacity(0.12)), in: .rect(cornerRadius: Theme.rLg))
                .padding(.horizontal, 16).padding(.top, 12)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("verifyBanner")
            }
        }
        .task {
            guard let user = try? await service.me().user, user.emailVerified == false else { return }
            withAnimation(Theme.spring) { email = user.email }
        }
        .onChange(of: app.emailConfirmed) { if app.emailConfirmed { withAnimation(Theme.spring) { email = nil } } }
        .task(id: step) {
            // Count down the wait the server asked for, then let Resend be tapped again.
            guard case .wait(let left) = step else { return }
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled else { return }
            step = left > 1 ? .wait(left - 1) : .idle
        }
    }

    @ViewBuilder var note: some View {
        switch step {
        case .sent: Text("Sent. Check your inbox.").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.green)
        case .wait(let seconds): Text("You can ask again in \(seconds) s.").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.muted).monospacedDigit()
        case .failed: Text("Couldn't send it. Try again in a moment.").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Theme.red)
        default: EmptyView()
        }
    }

    func resend() async {
        withAnimation(Theme.spring) { step = .sending }
        do {
            switch try await service.sendVerifyEmail() {
            case .sent: withAnimation(Theme.spring) { step = .sent }
            case .verified: withAnimation(Theme.spring) { email = nil }
            case .wait(let seconds): withAnimation(Theme.spring) { step = .wait(min(seconds, 86_400)) }
            }
        } catch {
            withAnimation(Theme.spring) { step = .failed }
        }
    }
}

// MARK: - Local reminders for checklist items

enum Reminders {
    static func requestAccess() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])) ?? false
    }

    /// One notification per open checklist item with a reminder date, in the phone's time zone unless the item says otherwise.
    static func sync(tasks: [TripTask], tripTitle: String) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix("task-") }
        let wanted = tasks.filter { !$0.done && $0.remindDate != nil }
        center.removePendingNotificationRequests(withIdentifiers: pending)
        guard !wanted.isEmpty else { return }
        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized || settings.authorizationStatus == .provisional else { return }
        for t in wanted {
            guard let date = fireDate(t), date > Date() else { continue }
            let content = UNMutableNotificationContent()
            content.title = t.title
            content.body = tripTitle
            content.sound = .default
            var cal = Calendar(identifier: .gregorian)
            cal.timeZone = t.remindTz.flatMap(TimeZone.init(identifier:)) ?? Fmt.tz
            let comps = cal.dateComponents([.year, .month, .day, .hour, .minute], from: date)
            let req = UNNotificationRequest(identifier: "task-\(t.id)", content: content, trigger: UNCalendarNotificationTrigger(dateMatching: comps, repeats: false))
            try? await center.add(req)
        }
    }

    static func fireDate(_ t: TripTask) -> Date? {
        guard let d = t.remindDate else { return nil }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = t.remindTz.flatMap(TimeZone.init(identifier:)) ?? Fmt.tz
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f.date(from: "\(d.prefix(10)) \(t.remindTime?.prefix(5) ?? "09:00")")
    }

    static func clearAll() { UNUserNotificationCenter.current().removeAllPendingNotificationRequests() }
}

/// The currency beside a price: the trip's own first, then every other the server accepts, written "US$ · USD"
/// (QA B6 / F-35: never just R$ and US$).
/// QA round D: the usual ones (the trip's, US$ and €) are one tap away as chips named by their symbol;
/// the rest are in the menu after them, which shows the pick when it isn't a chip.
struct CurrencyPicker: View {
    @Binding var selection: String
    /// Only these (expenses: the trip's currency, and dollars on a reais trip, as the server takes them).
    var only: [String]? = nil

    var all: [String] {
        let first = [Fmt.currency, selection].reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        return only ?? (first + Currencies.codes.filter { !first.contains($0) })
    }

    var quick: [String] {
        let all = self.all
        return [Fmt.currency, "USD", "EUR"].reduce(into: [String]()) { if all.contains($1) && !$0.contains($1) { $0.append($1) } }
    }

    /// Dollars say US$ on a chip in every language, so they never read as just "a dollar".
    static func symbol(_ code: String) -> String { code == "USD" ? "US$" : Fmt.currencySymbol(code) }

    var body: some View {
        let all = self.all, quick = self.quick
        HStack(spacing: 6) {
            ForEach(quick, id: \.self) { c in
                Button { selection = c } label: { chip(Self.symbol(c), on: selection == c) }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(Text(verbatim: Self.symbol(c)))
                    .accessibilityAddTraits(selection == c ? [.isSelected] : [])
                    .accessibilityIdentifier("currency-\(c)")
            }
            if all.count > quick.count {
                Menu {
                    Picker("Currency", selection: $selection) {
                        ForEach(all, id: \.self) { c in
                            Text(verbatim: "\(Fmt.currencySymbol(c)) · \(c)").tag(c)
                        }
                    }
                } label: {
                    if quick.contains(selection) {
                        Image(systemName: "ellipsis").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.ink)
                            .frame(width: 36, height: 32).background(Theme.line, in: .capsule)
                    } else {
                        chip(Self.symbol(selection), on: true)
                    }
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("More currencies")
                .accessibilityValue(Text(verbatim: "\(Self.symbol(selection)) · \(selection)"))
                .accessibilityIdentifier("currencyMore")
            }
        }
        .fixedSize()
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("currencyPicker")
    }

    func chip(_ text: String, on: Bool) -> some View {
        Text(verbatim: text)
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(on ? .white : Theme.ink)
            .padding(.horizontal, 10).frame(minWidth: 40, minHeight: 32)
            .background(on ? Theme.blue : Theme.line, in: .capsule)
    }
}

extension View {
    /// QA round D: number pads have no return key. A Done above the keyboard closes it, so nobody swipes
    /// down to hide the keyboard and loses the whole form with it.
    func keyboardDone() -> some View {
        toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
                    .accessibilityIdentifier("keyboardDone")
            }
        }
    }
}
