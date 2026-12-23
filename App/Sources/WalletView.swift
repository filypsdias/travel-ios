import SwiftUI
import UIKit
import CoreImage.CIFilterBuiltins
import TravelKit

// The trips list as a travel wallet: every trip is a coloured pass tucked into a stitched leather pocket,
// the next trip at the front. Tapping a pass pulls it out as a boarding pass; the rest fold into a stack.

enum Wallet {
    static let passHeight: CGFloat = 210
    static let peek: CGFloat = 56
    static let frontPeek: CGFloat = 104
    static let avatarColors: [Color] = [Color(hex: 0x0A84FF), Color(hex: 0xFF9F0A), Color(hex: 0x34C759), Color(hex: 0xBF5AF2)]
    static let label = Color(hex: 0x98A2B3)
    static let warn = Color(hex: 0xFF9F0A)

    static func isPast(_ t: TripSummary, today: String = Fmt.today()) -> Bool { (t.endDate ?? t.startDate ?? "9999") < today }

    /// Front to back: upcoming trips soonest first, then past trips newest first.
    static func order(_ trips: [TripSummary]) -> [TripSummary] {
        let today = Fmt.today()
        let upcoming = trips.filter { !isPast($0, today: today) }.sorted { ($0.startDate ?? "~") < ($1.startDate ?? "~") }
        let past = trips.filter { isPast($0, today: today) }.sorted { ($0.startDate ?? "") > ($1.startDate ?? "") }
        return upcoming + past
    }

    /// From this many trips the wallet offers a search.
    static let searchFrom = 4

    /// Trips whose dates include today. A trip without dates is never one of them.
    static func happening(_ trips: [TripSummary], today: String = Fmt.today()) -> [TripSummary] {
        trips.filter { t in
            guard let start = t.startDate else { return false }
            return start <= today && today <= (t.endDate ?? start)
        }
    }

    /// Matches the trip's name or cities, ignoring case and accents. An empty search matches everything.
    static func matches(_ t: TripSummary, _ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return q.isEmpty || [t.title, t.destinations ?? "", t.passRoute.toCity ?? ""].contains { $0.localizedStandardContains(q) }
    }

    static var monthYear: DateFormatter { Fmt.formatter(template: "MMMyyyy") }

    /// The pass's small line: dates, past, or whose trip it is.
    static func meta(_ t: TripSummary) -> String {
        let month = Fmt.date(t.startDate).map { monthYear.string(from: $0) } ?? Fmt.monthYear(t.month)
        if isPast(t) { return [month, String(localized: "Past")].filter { !$0.isEmpty }.joined(separator: " · ") }
        if let r = t.role, r != .owner {
            let owner = t.members?.first.map { String(localized: "\($0)'s trip") } ?? ShareCodes.label(r)
            return [month, owner].filter { !$0.isEmpty }.joined(separator: " · ")
        }
        let range = Fmt.tripDates(t.startDate, t.endDate, month: t.month)
        return range.isEmpty ? (t.destinations ?? "") : range
    }

    /// Where the trip goes, for "86 days to Lisbon".
    static func place(_ t: TripSummary) -> String { t.passRoute.toCity ?? t.destinations ?? t.title }

    static func docs(_ t: TripSummary) -> Int { (t.docWarnings?.bad ?? 0) + (t.docWarnings?.warn ?? 0) }

    static func greeting(_ name: String, now: Date = Date()) -> String {
        let h = Calendar.current.component(.hour, from: now)
        let hello = h < 12 ? String(localized: "Good morning") : h < 18 ? String(localized: "Good afternoon") : String(localized: "Good evening")
        let first = name.split(separator: " ").first.map(String.init) ?? ""
        return first.isEmpty ? hello : "\(hello), \(first)"
    }

    static func initials(_ name: String) -> String {
        String(name.split(separator: " ").prefix(1).compactMap(\.first)).uppercased()
    }
}

extension View {
    /// Matched geometry, skipped when Reduce Motion is on (the screens crossfade instead).
    @ViewBuilder func walletMatch(_ id: Int, in ns: Namespace.ID, enabled: Bool) -> some View {
        if enabled { matchedGeometryEffect(id: id, in: ns) } else { self }
    }
}

// MARK: - Pieces

/// The sky behind the header: blue fading into the page, with a dotted flight path.
struct WalletSky: View {
    var height: CGFloat = 300
    var body: some View {
        LinearGradient(stops: [.init(color: Color(hex: 0x2F8BFF), location: 0), .init(color: Color(hex: 0x5FB2FF), location: 0.58),
                               .init(color: Theme.paper, location: 1)], startPoint: .top, endPoint: .bottom)
            .overlay {
                GeometryReader { g in
                    let w = g.size.width, h = g.size.height
                    Path { p in
                        p.move(to: CGPoint(x: -10, y: h * 0.77))
                        p.addCurve(to: CGPoint(x: w * 0.67, y: h * 0.4), control1: CGPoint(x: w * 0.23, y: h * 0.63), control2: CGPoint(x: w * 0.51, y: h * 0.7))
                        p.addCurve(to: CGPoint(x: w + 20, y: h * 0.1), control1: CGPoint(x: w * 0.82, y: h * 0.1), control2: CGPoint(x: w * 0.92, y: h * 0.17))
                    }
                    .stroke(.white.opacity(0.7), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [2, 8]))
                }
            }
            .frame(height: height)
            .frame(maxHeight: .infinity, alignment: .top)
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }
}

struct WalletAvatars: View {
    var names: [String]
    var size: CGFloat = 24
    var body: some View {
        HStack(spacing: -7) {
            ForEach(Array(names.prefix(4).enumerated()), id: \.offset) { i, n in
                Text(Wallet.initials(n)).font(.system(size: size * 0.42, weight: .bold)).foregroundStyle(.white)
                    .frame(width: size, height: size)
                    .background(Wallet.avatarColors[i % Wallet.avatarColors.count], in: .circle)
                    .overlay(Circle().strokeBorder(.white.opacity(0.9), lineWidth: 2))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(names.joined(separator: ", "))
    }
}

/// One coloured pass. The front one wears its cover photo; the others a gradient of their own.
struct WalletPass: View {
    var trip: TripSummary
    var service: any TravelService
    var photo = false
    var compact = false
    var showRoute = false

    var body: some View {
        ZStack(alignment: .topLeading) {
            if photo {
                CoverImage(title: trip.title, destinations: trip.destinations, cover: trip.cover, seed: trip.id, service: service)
                    .clipped()
                    .overlay(LinearGradient(colors: [Color(red: 10 / 255, green: 50 / 255, blue: 120 / 255).opacity(0.75),
                                                     Color(red: 10 / 255, green: 50 / 255, blue: 120 / 255).opacity(0.25)], startPoint: .top, endPoint: .bottom))
            } else {
                Covers.gradient(seed: trip.id)
            }
            HStack(alignment: .top, spacing: 8) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(trip.title).font(.system(size: compact ? 15 : 17, weight: .heavy)).lineLimit(1)
                    if !compact { Text(Wallet.meta(trip)).font(.system(size: 12, weight: .semibold)).opacity(0.85).lineLimit(1) }
                }
                Spacer(minLength: 4)
                iata.font(.system(size: compact ? 13 : 15, weight: .heavy)).tracking(0.6).lineLimit(1)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .padding(.top, compact ? 10 : 14)
        }
        .clipShape(.rect(cornerRadius: 20))
        .shadow(color: Theme.ink.opacity(0.3), radius: 7, y: -3)
    }

    var iata: Text {
        let r = trip.passRoute
        guard let to = r.to else { return Text(r.from) }
        return showRoute ? Text("\(r.from) \(Image(systemName: "airplane")) \(to)") : Text(to)
    }
}

/// The dark stitched pocket in front of the passes: the countdown to the next trip and what's left to do.
struct WalletPocket: View {
    var next: TripSummary?
    var trips: [TripSummary]

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            RoundedRectangle(cornerRadius: 30)
                .fill(RadialGradient(colors: [Color(hex: 0x2B2F38), Color(hex: 0x16181D)], center: UnitPoint(x: 0.3, y: 0), startRadius: 0, endRadius: 360))
                .shadow(color: Theme.ink.opacity(0.55), radius: 22, y: 18)
            RoundedRectangle(cornerRadius: 23)
                .strokeBorder(.white.opacity(0.16), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .padding(9)
            content.padding(.horizontal, 26).padding(.bottom, 24)
        }
        .frame(height: 214)
        .overlay(alignment: .top) {
            UnevenRoundedRectangle(topLeadingRadius: 22, topTrailingRadius: 22)
                .fill(Color(hex: 0x22252C))
                .frame(height: 40)
                .padding(.horizontal, 64)
                .offset(y: -18)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("walletPocket")
    }

    var upcoming: [TripSummary] { trips.filter { !Wallet.isPast($0) } }

    var content: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(next == nil ? "No trip planned" : "Next trip").textCase(.uppercase)
                .font(.system(size: 11, weight: .semibold)).tracking(0.7).foregroundStyle(Wallet.label)
            HStack(alignment: .lastTextBaseline) {
                countdown
                Spacer(minLength: 8)
                if let people = next?.people, !people.isEmpty { PeopleAvatars(people: people, size: 24) }
                else if let names = next?.members, !names.isEmpty { WalletAvatars(names: names) }
            }
            .padding(.top, 6)
            HStack(spacing: 8) {
                let tripCount: Int = trips.count
                let todoCount: Int = upcoming.reduce(0) { $0 + ($1.todoOpen ?? 0) }
                let docCount: Int = upcoming.reduce(0) { $0 + Wallet.docs($1) }
                chip(tripCount, String(localized: "\(tripCount) trips"))
                chip(todoCount, String(localized: "\(todoCount) to-dos"), warn: true)
                chip(docCount, String(localized: "\(docCount) docs to check"))
            }
            .padding(.top, 14)
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder var countdown: some View {
        if let next {
            let d = Fmt.daysUntil(next.startDate) ?? 0
            let big = d > 0 ? "\(d)" : String(localized: "Now")
            let small = d > 1 ? String(localized: "days to \(Wallet.place(next))") : d == 1 ? String(localized: "day to \(Wallet.place(next))") : String(localized: "in \(Wallet.place(next))")
            Text("\(Text(big).font(.system(size: 40, weight: .heavy)).tracking(-1.2)) \(Text(small).font(.system(size: 15, weight: .semibold)).foregroundStyle(Wallet.label))")
                .lineLimit(1).minimumScaleFactor(0.6)
                .accessibilityIdentifier("walletCountdown")
        } else {
            Text("Where to next?").font(.system(size: 28, weight: .heavy))
        }
    }

    @ViewBuilder func chip(_ n: Int, _ text: String, warn: Bool = false) -> some View {
        if n > 0 {
            Text(text).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                .foregroundStyle(warn ? Color(hex: 0xFFB340) : Color(hex: 0xE4E7EC))
                .padding(.horizontal, 11).frame(height: 28)
                .background(warn ? Wallet.warn.opacity(0.15) : .white.opacity(0.08), in: .capsule)
        }
    }
}

/// Passes stacked back to front, then the pocket over the front one. Each pass's button covers only the strip
/// that shows, so a tap lands on the pass you see.
struct WalletStack: View {
    var passes: [TripSummary]
    var trips: [TripSummary]
    var service: any TravelService
    var ns: Namespace.ID
    var matched: Bool
    var tap: (TripSummary) -> Void

    var body: some View {
        VStack(spacing: 0) {
            let backToFront = Array(passes.reversed())
            ForEach(backToFront) { t in
                let front = t.id == backToFront.last?.id
                Button { tap(t) } label: {
                    Color.clear
                        .frame(height: front ? Wallet.frontPeek : Wallet.peek)
                        .overlay(alignment: .top) {
                            WalletPass(trip: t, service: service, photo: front, showRoute: front)
                                .walletMatch(t.id, in: ns, enabled: matched)
                                .frame(height: Wallet.passHeight)
                                .allowsHitTesting(false) // the front pass's photo overflows its peek; taps belong to the visible strip
                        }
                        .contentShape(.rect)
                }
                .buttonStyle(.press)
                .padding(.horizontal, 12)
                .accessibilityLabel("\(t.title), \(Wallet.meta(t))")
                .accessibilityIdentifier("trip-\(t.id)")
            }
            WalletPocket(next: passes.first { !Wallet.isPast($0) }, trips: trips)
        }
    }
}

// MARK: - Boarding pass

/// The pass pulled out: photo band, route with the plane, the trip's numbers and its invite code.
struct BoardingPass: View {
    var trip: TripSummary
    var isNext: Bool
    var service: any TravelService
    var code: ShareCode?
    var share: () -> Void
    var open: () -> Void
    /// Past trips open their end-of-trip review from the pass.
    var review: (() -> Void)? = nil

    var body: some View {
        VStack(spacing: 0) {
            band
            route.padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 14)
            Perforation()
            facts.padding(.horizontal, 20).padding(.vertical, 14)
            Perforation()
            footer.padding(.horizontal, 20).padding(.top, 14).padding(.bottom, 18)
        }
        .background(.white)
        .clipShape(.rect(cornerRadius: 26))
        .shadow(color: Theme.ink.opacity(0.35), radius: 30, y: 18)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("boardingPass")
    }

    var pill: String {
        let d = Fmt.daysUntil(trip.startDate)
        if Wallet.isPast(trip) { return String(localized: "Past trip") }
        if let d, d <= 0 { return String(localized: "Happening now") }
        let inDays = d.map { $0 == 1 ? String(localized: "tomorrow") : String(localized: "in \($0) days") } ?? ""
        if isNext { return [String(localized: "Next trip"), inDays].filter { !$0.isEmpty }.joined(separator: " · ") }
        return inDays.prefix(1).uppercased() + String(inDays.dropFirst())
    }

    var band: some View {
        CoverImage(title: trip.title, destinations: trip.destinations, cover: trip.cover, seed: trip.id, service: service)
            .overlay(LinearGradient(colors: [Color(red: 10 / 255, green: 30 / 255, blue: 80 / 255).opacity(0.15),
                                             Color(red: 10 / 255, green: 30 / 255, blue: 80 / 255).opacity(0.55)], startPoint: .top, endPoint: .bottom))
            .frame(height: 150)
            .clipped()
            .overlay(alignment: .topLeading) {
                if !pill.isEmpty {
                    Text(pill).font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.ink)
                        .padding(.horizontal, 11).frame(height: 28)
                        .background(.white.opacity(0.9), in: .capsule)
                        .padding(14)
                        .accessibilityIdentifier("passCountdown")
                }
            }
            .overlay(alignment: .topTrailing) {
                if let people = trip.people, !people.isEmpty { PeopleAvatars(people: people, size: 24).padding(14) }
                else if let names = trip.members, !names.isEmpty { WalletAvatars(names: names).padding(14) }
            }
            .overlay(alignment: .bottomLeading) {
                Text(trip.title).font(.system(size: 26, weight: .heavy)).tracking(-0.5).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.7)
                    .padding(.horizontal, 18).padding(.bottom, 14)
                    .accessibilityIdentifier("passTitle")
            }
    }

    var route: some View {
        let r = trip.passRoute
        return HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text(r.from).font(.system(size: 36, weight: .heavy)).tracking(-0.7)
                Text(r.fromCity ?? "").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted).lineLimit(1)
            }
            RouteArc().frame(maxWidth: .infinity)
            VStack(alignment: .trailing, spacing: 1) {
                Text(r.to ?? "—").font(.system(size: 36, weight: .heavy)).tracking(-0.7)
                Text(trip.destinations?.replacingOccurrences(of: ", ", with: " · ") ?? r.toCity ?? "")
                    .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted).lineLimit(1)
            }
        }
        .foregroundStyle(Theme.ink)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("From \(r.fromCity ?? r.from) to \(r.toCity ?? r.to ?? "")")
        .accessibilityIdentifier("passRoute")
    }

    var facts: some View {
        let days = Fmt.days(from: trip.startDate, to: trip.endDate).count
        let todo = trip.todoOpen ?? 0, docs = Wallet.docs(trip)
        return Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 12) {
            GridRow {
                fact("Depart", Fmt.weekdayDate(trip.startDate).nonEmpty ?? "—")
                fact("Return", Fmt.weekdayDate(trip.endDate).nonEmpty ?? "—")
                fact("Days", days > 0 ? "\(days)" : "—")
            }
            GridRow {
                fact("Plans", trip.bookedCount.map { String(localized: "\($0) booked") } ?? String(localized: "\(trip.itemCount ?? 0) saved"))
                fact("To-dos", todo > 0 ? String(localized: "\(todo) left") : String(localized: "All done"), warn: todo > 0)
                fact("Docs", docs > 0 ? String(localized: "\(docs) to check") : String(localized: "All good"), warn: docs > 0)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    func fact(_ k: LocalizedStringKey, _ v: String, warn: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(k).textCase(.uppercase).font(.system(size: 11, weight: .semibold)).tracking(0.6).foregroundStyle(Wallet.label)
            Text(v).font(.system(size: 14, weight: .bold)).foregroundStyle(warn ? Wallet.warn : Theme.ink).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    var footer: some View {
        HStack(spacing: 14) {
            if Wallet.isPast(trip), let review {
                Button(action: review) {
                    Label("Review", systemImage: "sparkles").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.blue).padding(.horizontal, 14).frame(height: 40)
                        .background(Theme.soft, in: .capsule)
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("passReview")
            } else if trip.role == .owner, let code {
                QRCode(text: code.link).frame(width: 62, height: 62)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Invite code").font(.system(size: 14, weight: .bold)).foregroundStyle(Theme.ink)
                    Text(ShareCodes.display(code.code)).font(.system(size: 12.5, weight: .bold)).tracking(1).foregroundStyle(Theme.ink)
                        .accessibilityIdentifier("passCode")
                }
                .onTapGesture(perform: share)
            } else if trip.role == .owner {
                Button(action: share) {
                    Label("Share", systemImage: "person.crop.circle.badge.plus").font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(Theme.blue).padding(.horizontal, 14).frame(height: 40)
                        .background(Theme.soft, in: .capsule)
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("passShare")
            } else if let r = trip.role {
                Label(ShareCodes.label(r), systemImage: r == .viewer ? "eye" : "pencil").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 0)
            Button(action: open) {
                Text("Open trip ›").font(.system(size: 14, weight: .semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 16).frame(height: 40)
                    .background(Theme.blue, in: .capsule)
            }
            .buttonStyle(.press)
            .accessibilityIdentifier("openTrip")
        }
    }
}

/// The dashed tear line with a notch cut out on each side.
struct Perforation: View {
    var body: some View {
        Line().stroke(Color(hex: 0xE4E7EC), style: StrokeStyle(lineWidth: 2, dash: [6, 5]))
            .frame(height: 2)
            .padding(.horizontal, 16)
            .overlay(alignment: .leading) { Circle().fill(Theme.paper).frame(width: 22, height: 22).offset(x: -11) }
            .overlay(alignment: .trailing) { Circle().fill(Theme.paper).frame(width: 22, height: 22).offset(x: 11) }
            .accessibilityHidden(true)
    }
    struct Line: Shape {
        func path(in r: CGRect) -> Path { Path { p in p.move(to: CGPoint(x: r.minX, y: r.midY)); p.addLine(to: CGPoint(x: r.maxX, y: r.midY)) } }
    }
}

/// A dotted arc between the airports, with the plane flying along it.
struct RouteArc: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var t: CGFloat = 0.58
    var body: some View {
        GeometryReader { g in
            let w = g.size.width, h = g.size.height
            let a = CGPoint(x: 2, y: h - 4), c = CGPoint(x: w / 2, y: -h * 0.2), b = CGPoint(x: w - 2, y: h - 4)
            ZStack {
                Path { p in p.move(to: a); p.addQuadCurve(to: b, control: c) }
                    .stroke(Color(hex: 0xCFD8E3), style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 5]))
                PlaneMascot(mood: .fly, size: 40)
                    .modifier(AlongArc(t: t, a: a, c: c, b: b))
            }
        }
        .frame(height: 44)
        .accessibilityHidden(true)
        .onAppear {
            guard !reduceMotion else { return }
            t = 0.05
            withAnimation(.easeOut(duration: 1.4).delay(0.25)) { t = 0.58 }
        }
    }
}

/// Places a view at fraction `t` of a quadratic curve, tilted along it.
struct AlongArc: ViewModifier, Animatable {
    var t: CGFloat
    var a: CGPoint, c: CGPoint, b: CGPoint
    var animatableData: CGFloat { get { t } set { t = newValue } }
    func body(content: Content) -> some View {
        let u = 1 - t
        let p = CGPoint(x: u * u * a.x + 2 * u * t * c.x + t * t * b.x, y: u * u * a.y + 2 * u * t * c.y + t * t * b.y)
        let dx = 2 * u * (c.x - a.x) + 2 * t * (b.x - c.x), dy = 2 * u * (c.y - a.y) + 2 * t * (b.y - c.y)
        return content.rotationEffect(.radians(Double(atan2(dy, dx))) + .degrees(6)).position(p)
    }
}

/// The join link as a QR code, drawn crisp.
struct QRCode: View {
    var text: String
    var body: some View {
        Group {
            if let img = Self.image(text) {
                Image(uiImage: img).interpolation(.none).resizable().scaledToFit()
            } else {
                Image(systemName: "qrcode").resizable().scaledToFit().foregroundStyle(Theme.ink)
            }
        }
        .padding(5)
        .background(.white, in: .rect(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color(hex: 0xE4E7EC)))
        .accessibilityLabel("QR code to join the trip")
        .accessibilityIdentifier("passQR")
    }

    static func image(_ text: String) -> UIImage? {
        let f = CIFilter.qrCodeGenerator()
        f.message = Data(text.utf8)
        f.correctionLevel = "M"
        guard let out = f.outputImage, let cg = CIContext().createCGImage(out, from: out.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

/// The pulled-out pass, with every other trip below it as a full-width pass strip to switch to. It scrolls when
/// there are many trips; pulling down past the top puts the pass back.
struct BoardingPassScreen: View {
    var trip: TripSummary
    var ordered: [TripSummary]
    var service: any TravelService
    var ns: Namespace.ID
    var matched: Bool
    var codeVersion: Int
    var back: () -> Void
    var open: () -> Void
    var share: () -> Void
    var switchTo: (TripSummary) -> Void
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var code: ShareCode?
    @State private var reviewing = false
    /// The pass the pager rests on; follows `trip`, and a swipe moves it first.
    @State private var visible: Int?
    @State private var paging = false
    /// False until the pager has been moved to the tapped pass. Its first layout reports the first pass as visible
    /// (a starting scroll position isn't applied before layout), which must not switch the open trip.
    @State private var placed = false

    init(trip: TripSummary, ordered: [TripSummary], service: any TravelService, ns: Namespace.ID, matched: Bool, codeVersion: Int,
         back: @escaping () -> Void, open: @escaping () -> Void, share: @escaping () -> Void, switchTo: @escaping (TripSummary) -> Void) {
        self.trip = trip
        self.ordered = ordered
        self.service = service
        self.ns = ns
        self.matched = matched
        self.codeVersion = codeVersion
        self.back = back
        self.open = open
        self.share = share
        self.switchTo = switchTo
        _visible = State(initialValue: trip.id)
    }

    static let pullToPutBack: CGFloat = 110
    /// Side margin of the pager; the neighbours peek by this minus `pageSpacing`.
    static let pageMargin: CGFloat = 24
    static let pageSpacing: CGFloat = 12
    static let tabHeight: CGFloat = 44
    static let maxTabs = 3
    static let maxDots = 9

    var others: [TripSummary] { ordered.filter { $0.id != trip.id } }
    var tabs: [TripSummary] { Array(others.prefix(Self.maxTabs)) }
    var index: Int { ordered.firstIndex { $0.id == trip.id } ?? 0 }
    var nextId: Int? { ordered.first { !Wallet.isPast($0) }?.id }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                // Plain (non-interactive) glass: interactive glass inside a Button can take the touch on a device, so the
                // tap never reached `back`. The whole 44 pt capsule is the target.
                Button(action: back) {
                    Label("Wallet", systemImage: "chevron.left").font(.system(size: 15, weight: .semibold)).foregroundStyle(.white)
                        .padding(.leading, 12).padding(.trailing, 16).frame(minHeight: 44)
                        .glassEffect(.regular.tint(Theme.blue.opacity(0.35)), in: .capsule)
                        .contentShape(.capsule)
                }
                .buttonStyle(.press)
                .accessibilityIdentifier("walletBack")
                Spacer()
            }
            .padding(.horizontal, 22).padding(.top, 8)

            ScrollView {
                VStack(spacing: 0) {
                    pager.padding(.top, 22)
                    if ordered.count > 1 { dots.padding(.top, 14) }
                }
                .padding(.bottom, 24)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.always)
            .onScrollPhaseChange { old, _, context in
                let g = context.geometry
                if old == .interacting, -(g.contentOffset.y + g.contentInsets.top) > Self.pullToPutBack { back() }
            }
            .accessibilityIdentifier("passScroll")
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !others.isEmpty { pocket }
        }
        .sheet(isPresented: $reviewing) {
            ReviewView(tripId: trip.id, title: trip.title, destinations: trip.destinations, cover: trip.cover, canEdit: trip.role != .viewer, service: service)
        }
        .task(id: "\(trip.id)-\(codeVersion)") {
            code = trip.role == .owner ? (try? await service.shareCode(trip: trip.id)) ?? nil : nil
        }
    }

    // MARK: Pager

    /// Every pass side by side in wallet order; the open one in the middle, its neighbours peeking at the edges.
    var pager: some View {
        ScrollViewReader { proxy in
        ScrollView(.horizontal) {
            HStack(alignment: .top, spacing: Self.pageSpacing) {
                ForEach(ordered) { t in
                    let current = t.id == trip.id
                    BoardingPass(trip: t, isNext: t.id == nextId, service: service, code: current ? code : nil, share: share, open: open,
                                 review: { reviewing = true })
                        .walletMatch(t.id, in: ns, enabled: matched)
                        .allowsHitTesting(current)
                        .accessibilityHidden(!current)
                        .overlay {
                            // A peeking neighbour flips to its trip when tapped.
                            if !current {
                                Color.clear.contentShape(.rect).onTapGesture { switchTo(t) }.accessibilityHidden(true)
                            }
                        }
                        .containerRelativeFrame(.horizontal)
                        .id(t.id)
                }
            }
            .scrollTargetLayout()
        }
        .contentMargins(.horizontal, Self.pageMargin, for: .scrollContent)
        .scrollTargetBehavior(.viewAligned)
        .scrollPosition(id: $visible)
        .scrollClipDisabled()
        .scrollIndicators(.hidden)
        .onScrollPhaseChange { _, phase in
            paging = phase != .idle
            if phase == .idle { settle() }
        }
        .onChange(of: visible) { if !paging { settle() } }
        .onChange(of: trip.id) { _, id in
            guard visible != id else { return }
            withAnimation(reduceMotion ? nil : Animation.spring(response: 0.42, dampingFraction: 0.86)) { visible = id }
        }
        .accessibilityScrollAction { edge in
            switch edge {
            case .leading: step(-1)
            case .trailing: step(1)
            default: break
            }
        }
        .accessibilityIdentifier("passPager")
        .onAppear {
            // Start on the pass that was tapped, not the first one.
            var t = Transaction(); t.disablesAnimations = true
            withTransaction(t) { proxy.scrollTo(trip.id, anchor: .center); visible = trip.id }
            Task { try? await Task.sleep(for: .milliseconds(400)); placed = true }
        }
        }
    }

    /// The pager came to rest on another pass: that trip is now the open one.
    func settle() {
        guard placed, let visible, visible != trip.id, let t = ordered.first(where: { $0.id == visible }) else { return }
        switchTo(t)
    }

    func step(_ by: Int) {
        let i = index + by
        guard ordered.indices.contains(i) else { return }
        switchTo(ordered[i])
    }

    /// Page dots: the open pass is a wide blue capsule; long wallets show a window around it.
    var dots: some View {
        let count = ordered.count
        let lower = max(0, min(index - Self.maxDots / 2, count - Self.maxDots))
        let upper = min(count, lower + Self.maxDots)
        return HStack(spacing: 6) {
            ForEach(lower..<upper, id: \.self) { i in
                Capsule()
                    .fill(i == index ? Theme.blue : Wallet.label.opacity(0.45))
                    .frame(width: i == index ? 18 : 6, height: 6)
            }
        }
        .animation(reduceMotion ? nil : Theme.spring, value: index)
        .accessibilityHidden(true)
    }

    // MARK: Pocket

    /// The tops of up to three other trips sticking out of the dark wallet pocket.
    var pocket: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                Color.clear.frame(height: Self.tabHeight * CGFloat(tabs.count))
                ForEach(Array(tabs.enumerated()), id: \.element.id) { i, t in
                    Button { switchTo(t) } label: {
                        Color.clear.frame(height: Self.tabHeight)
                            .overlay(alignment: .top) {
                                WalletPass(trip: t, service: service, compact: true)
                                    .frame(height: Self.tabHeight * 2)
                                    .allowsHitTesting(false)
                            }
                            .contentShape(.rect)
                    }
                    .buttonStyle(.press)
                    .padding(.top, Self.tabHeight * CGFloat(i))
                    .zIndex(Double(i))
                    .transition(reduceMotion ? AnyTransition.opacity : AnyTransition.move(edge: .bottom).combined(with: .opacity))
                    .accessibilityLabel("Switch to \(t.title)")
                    .accessibilityIdentifier("tab-\(t.id)")
                }
            }
            .padding(.horizontal, 30)

            Button(action: back) { pocketFace }
                .buttonStyle(.press)
                .zIndex(10)
                .padding(.top, -10)
                .accessibilityLabel("Show all trips")
                .accessibilityIdentifier("passPocket")
        }
        .padding(.horizontal, 14)
        .padding(.bottom, 4)
        .animation(reduceMotion ? Animation.easeInOut(duration: 0.2) : Theme.spring, value: tabs.map(\.id))
    }

    var pocketFace: some View {
        let more = others.count - tabs.count
        // The face hugs its text: shapes go behind it, so the pocket never grows into the space above (it sits in a safe-area inset).
        return HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your wallet").textCase(.uppercase)
                    .font(.system(size: 11, weight: .semibold)).tracking(0.7).foregroundStyle(Wallet.label)
                Group {
                    if more > 0 { Text("+\(more) more trips") } else { Text("\(ordered.count) trips") }
                }
                .font(.system(size: 20, weight: .heavy)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                Text("Tap a tab · tap here for the whole wallet")
                    .font(.system(size: 12)).foregroundStyle(Wallet.label).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.up").font(.system(size: 15, weight: .bold)).foregroundStyle(Wallet.label)
        }
        .padding(.horizontal, 26).padding(.vertical, 22)
        .frame(minHeight: 112)
        .fixedSize(horizontal: false, vertical: true)
        .background {
            ZStack {
                RoundedRectangle(cornerRadius: 30)
                    .fill(RadialGradient(colors: [Color(hex: 0x2B2F38), Color(hex: 0x16181D)], center: UnitPoint(x: 0.3, y: 0), startRadius: 0, endRadius: 360))
                    .shadow(color: Theme.ink.opacity(0.55), radius: 22, y: 18)
                RoundedRectangle(cornerRadius: 23)
                    .strokeBorder(.white.opacity(0.16), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .padding(9)
            }
        }
        .contentShape(.rect(cornerRadius: 30))
    }
}

/// The owner's invite code screen opened straight from the boarding pass.
struct PassShareSheet: View {
    @State var model: TripModel
    var done: () -> Void
    var left: () -> Void
    var body: some View {
        NavigationStack {
            Group {
                if model.full == nil { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
                else { ShareCodeView(onLeft: left) }
            }
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: done).accessibilityIdentifier("closeShare") } }
        }
        .environment(model)
        .task { await model.load() }
        .presentationDetents([.large])
    }
}

extension String {
    var nonEmpty: String? { isEmpty ? nil : self }
}

/// A trip in a list: name, dates and, for someone else's trip, whose it is.
struct TripChoiceRow: View {
    var trip: TripSummary

    var detail: String {
        let dates = Fmt.tripDates(trip.startDate, trip.endDate, month: trip.month)
        let owner = trip.role == .owner ? "" : trip.members?.first.map { String(localized: "\($0)'s trip") } ?? ""
        return [dates, owner].filter { !$0.isEmpty }.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 12) {
            RoundedRectangle(cornerRadius: 10).fill(Covers.gradient(seed: trip.id)).frame(width: 36, height: 36)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(trip.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink).lineLimit(2)
                if !detail.isEmpty { Text(detail).font(Theme.small).foregroundStyle(Theme.muted) }
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
        }
        .frame(minHeight: 44)
        .padding(12)
        .background(.white, in: .rect(cornerRadius: 18))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Search the trips already on this iPhone by name or city, current and past apart. Works offline.
struct FindTripSheet: View {
    var trips: [TripSummary]
    var pick: (TripSummary) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    var body: some View {
        NavigationStack {
            let found = trips.filter { Wallet.matches($0, query) }
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    if found.isEmpty { EmptyState(symbol: "magnifyingglass", title: "No trips found", text: "Try another name or city.") }
                    section("Current and upcoming", found.filter { !Wallet.isPast($0) })
                    section("Past", found.filter { Wallet.isPast($0) })
                }
                .padding(20)
            }
            .screenBackground()
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: Text("Trip name or city"))
            .autocorrectionDisabled()
            .navigationTitle("Find a trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        }
    }

    @ViewBuilder func section(_ title: LocalizedStringKey, _ list: [TripSummary]) -> some View {
        if !list.isEmpty {
            Text(title).textCase(.uppercase).font(.system(size: 12.5, weight: .semibold)).tracking(0.7).foregroundStyle(Theme.muted)
                .padding(.top, 8)
            ForEach(list) { t in
                Button { pick(t) } label: { TripChoiceRow(trip: t) }
                    .buttonStyle(.press)
                    .accessibilityIdentifier("found-\(t.id)")
            }
        }
    }
}
