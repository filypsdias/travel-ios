import SwiftUI
import MapKit
import TravelKit

/// The end-of-trip review: a calm page to look back on what happened, frozen when it was made, with the AI's summary on top.
/// Opens from a past trip's boarding pass and from Everything once the trip has ended.
struct ReviewView: View {
    var tripId: Int
    var title: String
    var destinations: String?
    var cover: PhotoURLs?
    var canEdit: Bool
    var service: any TravelService
    @Environment(\.dismiss) private var dismiss
    @State private var review: TripReview?
    @State private var error: String?
    @State private var making = false
    @State private var appeared = false
    @State private var asking = false
    @State private var sharing = false
    @State private var again = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    hero
                    if let r = review {
                        if r.status == "none" { empty(r) } else { content(r) }
                        if r.ended {
                            Button { again = true } label: { PlanAgainEntry() }.buttonStyle(.press).accessibilityIdentifier("planAgain")
                        }
                    } else if error == nil {
                        ProgressView().frame(maxWidth: .infinity).padding(60)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.bottom, 32)
            }
            .screenBackground()
            .overlay(alignment: .top) { ErrorBanner(message: $error).padding(.top, 4) }
            .navigationTitle("Trip review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark") }.accessibilityIdentifier("closeReview")
                }
                if let r = review, r.status != "none" {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button { sharing = true } label: { Image(systemName: "square.and.arrow.up") }
                            .accessibilityLabel("Share a copy").accessibilityIdentifier("shareReview")
                    }
                }
            }
            .sheet(isPresented: $asking) {
                if let r = review { ReviewOptions(review: r) { notes, family in Task { await make(notes: notes, family: family) } } }
            }
            .sheet(isPresented: $sharing) { if let r = review { ReviewCopy(review: r, title: title) } }
            .sheet(isPresented: $again) {
                PlanAgainView(tripId: tripId, title: review?.trip?.title ?? title, service: service) { id, section in
                    // Everything over the trips list closes first, then the new trip opens.
                    dismiss()
                    Task {
                        try? await Task.sleep(for: .milliseconds(600))
                        PushCenter.shared.route = .made(id, section: section)
                    }
                }
            }
            .task { await load() }
        }
    }

    func load() async {
        do {
            review = try await service.review(trip: tripId)
            withAnimation(.smooth(duration: 1.1).delay(0.2)) { appeared = true }
        } catch { self.error = error.localizedDescription }
    }

    func make(notes: Bool, family: Bool) async {
        making = true
        defer { making = false }
        do {
            let r = try await service.makeReview(trip: tripId, notes: notes, family: family)
            withAnimation(Theme.spring) { review = r }
            appeared = true
        } catch {
            // The server keeps the review people already had when the new words don't come.
            if review?.ai != nil, (error as? APIError)?.status == 502 { self.error = String(localized: "The new summary couldn't be written. Your previous review is unchanged.") } else { self.error = error.localizedDescription }
        }
    }

    // MARK: - Hero

    var hero: some View {
        let t = review?.trip
        let days = review?.stats?.days ?? 0
        return CoverImage(title: t?.title ?? title, destinations: t?.destinations ?? destinations, cover: cover, seed: tripId, service: service)
            .frame(height: 230)
            .overlay {
                LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .center, endPoint: .bottom)
            }
            .overlay(alignment: .bottomLeading) {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Trip complete", systemImage: "checkmark.seal.fill")
                        .font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 10).frame(height: 26)
                        .background(.black.opacity(0.45), in: .capsule)
                    Text(t?.title ?? title).font(Theme.display(30)).foregroundStyle(.white).lineLimit(2).minimumScaleFactor(0.7)
                    if let t {
                        Text([Fmt.range(t.startDate, t.endDate), days > 0 ? String(localized: "\(days) days") : nil].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 14, weight: .medium)).foregroundStyle(.white.opacity(0.9))
                    }
                }
                .padding(18)
            }
            .clipShape(.rect(cornerRadius: 24))
            .padding(.top, 4)
            .accessibilityIdentifier("reviewHero")
    }

    // MARK: - No review yet

    func empty(_ r: TripReview) -> some View {
        VStack(spacing: 4) {
            EmptyState(symbol: r.ended ? "sparkles" : "calendar.badge.clock",
                       title: r.ended ? "No review yet" : "Not over yet",
                       text: r.ended ? "A look back at the days, places, photos and spending, with a short summary written by AI. It's made once and saved for everyone on the trip."
                                     : "The review is made the day after the trip ends.")
            if r.ended, let a = r.available { ReviewAvailable(available: a).padding(.bottom, 14) }
            if r.ended && canEdit {
                Button { asking = true } label: {
                    HStack(spacing: 8) {
                        if making { ProgressView().tint(.white) } else { Image(systemName: "sparkles") }
                        Text(making ? "Writing…" : "Make the review")
                    }
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Theme.blue, in: .capsule)
                }
                .buttonStyle(.press)
                .disabled(making)
                .accessibilityIdentifier("makeReview")
            }
        }
        .card(radius: Theme.rLg)
    }

    // MARK: - The review

    @ViewBuilder
    func content(_ r: TripReview) -> some View {
        summary(r)
        if let s = r.stats { stats(s) }
        if let route = r.route, !route.isEmpty { routeCard(route, flights: r.flightRoute ?? []) }
        if let days = r.days, !days.isEmpty {
            SectionTitle(title: "Day by day")
            dayList(days, ai: r.ai?.days ?? [])
        }
        if let p = r.photos, !p.top.isEmpty {
            SectionTitle(title: "Photos")
            photoGrid(p)
        }
        if let m = r.money {
            SectionTitle(title: "Spending")
            moneyCard(m)
        }
        if let kids = r.ai?.kids.filter({ !$0.moments.isEmpty }), !kids.isEmpty {
            SectionTitle(title: "The kids' favourites")
            kidsCard(kids)
        }
        Text(snapshotNote(r))
            .font(.system(size: 12)).foregroundStyle(Theme.muted)
            .frame(maxWidth: .infinity).multilineTextAlignment(.center)
            .padding(.top, 8).padding(.horizontal, 12)
    }

    func summary(_ r: TripReview) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label("Summary", systemImage: "sparkles").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.blue)
            if let ai = r.ai {
                Text(ai.summary)
                    .font(.system(size: 18, design: .serif)).lineSpacing(5).foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("reviewSummary")
                if !ai.highlights.isEmpty {
                    ReviewChips(items: ai.highlights)
                }
            } else {
                Text("The summary couldn't be written this time. Everything else below is saved.")
                    .font(Theme.small).foregroundStyle(Theme.muted)
            }
            Divider()
            HStack(spacing: 8) {
                Text(r.ai == nil ? "Facts saved \(Fmt.short(r.generatedAt))" : "Written by AI · \(Fmt.short(r.generatedAt))")
                    .font(.system(size: 12)).foregroundStyle(Theme.muted)
                Spacer(minLength: 0)
                if canEdit && r.ended && (r.regenerationsLeft > 0 || r.ai == nil) {
                    Button { asking = true } label: {
                        HStack(spacing: 5) {
                            if making { ProgressView().controlSize(.mini) } else { Image(systemName: "arrow.clockwise") }
                            Text(r.ai == nil ? "Try again" : "Regenerate")
                        }
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.horizontal, 12).frame(height: 32)
                        .background(Theme.soft, in: .capsule)
                    }
                    .buttonStyle(.press)
                    .disabled(making)
                    .accessibilityIdentifier("regenerateReview")
                }
            }
        }
        .card(radius: Theme.rLg, padding: 18)
    }

    func stats(_ s: TripReview.Stats) -> some View {
        let km = s.kmEst < 10_000 ? s.kmEst.formatted() : s.kmEst.formatted(.number.notation(.compactName).precision(.fractionLength(0...1)))
        let all: [(String, String, Int)] = [
            ("\(s.days)", String(localized: "days"), s.days), ("\(s.cities)", s.cities == 1 ? String(localized: "city") : String(localized: "cities"), s.cities), ("≈\(km)", String(localized: "km"), s.kmEst),
            ("\(s.flights)", s.flights == 1 ? String(localized: "flight") : String(localized: "flights"), s.flights), ("\(s.nights)", s.nights == 1 ? String(localized: "night") : String(localized: "nights"), s.nights),
            ("\(s.places)", String(localized: "places"), s.places), ("\(s.photos)", String(localized: "photos"), s.photos),
        ]
        let shown = all.filter { $0.2 > 0 }
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 4), spacing: 14) {
            ForEach(shown, id: \.1) { stat in
                VStack(spacing: 2) {
                    Text(stat.0).font(.system(size: 20, weight: .bold)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.6)
                    Text(stat.1).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1).minimumScaleFactor(0.8)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .card(radius: Theme.rLg, padding: 16)
        .accessibilityIdentifier("reviewStats")
    }

    func routeCard(_ route: [TripReview.Stop], flights: [String]) -> some View {
        let pinned = route.enumerated().compactMap { i, s in s.lat.flatMap { lat in s.lng.map { (i + 1, s.name, CLLocationCoordinate2D(latitude: lat, longitude: $0)) } } }
        return VStack(alignment: .leading, spacing: 12) {
            if !pinned.isEmpty {
                Map(initialPosition: .automatic, interactionModes: []) {
                    ForEach(pinned, id: \.0) { pin in
                        Annotation(pin.1, coordinate: pin.2) {
                            Text(verbatim: "\(pin.0)").font(.system(size: 12, weight: .bold)).foregroundStyle(.white)
                                .frame(width: 24, height: 24).background(Theme.blue, in: .circle)
                                .overlay(Circle().stroke(.white, lineWidth: 2.5))
                                .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                        }
                    }
                    if pinned.count > 1 {
                        MapPolyline(coordinates: pinned.map(\.2))
                            .stroke(Theme.blue.opacity(0.85), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [2, 7]))
                    }
                }
                .mapStyle(.standard(pointsOfInterest: .excludingAll))
                .allowsHitTesting(false)
                .frame(height: 190)
                .clipShape(.rect(cornerRadius: Theme.rMd))
            }
            VStack(alignment: .leading, spacing: 10) {
                ForEach(Array(route.enumerated()), id: \.offset) { i, s in
                    HStack(spacing: 10) {
                        Text(verbatim: "\(i + 1)").font(.system(size: 12, weight: .bold)).foregroundStyle(Theme.blue)
                            .frame(width: 24, height: 24).background(Theme.soft, in: .circle)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(s.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                            Text([Fmt.range(s.from, s.to), (s.nights ?? 0) > 0 ? String(localized: "\(s.nights!) nights") : nil]
                                .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.system(size: 12)).foregroundStyle(Theme.muted)
                        }
                    }
                }
            }
            if !flights.isEmpty {
                HStack(spacing: 6) {
                    ForEach(flights, id: \.self) { f in
                        Label(f, systemImage: "airplane").font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
                            .padding(.horizontal, 10).frame(height: 28).background(Theme.paper, in: .capsule)
                    }
                }
            }
        }
        .card(radius: Theme.rLg, padding: 12)
        .accessibilityIdentifier("reviewRoute")
    }

    func dayList(_ days: [TripReview.Day], ai: [TripReview.AI.DayLine]) -> some View {
        let lines = Dictionary(ai.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
        return VStack(spacing: 0) {
            ForEach(Array(days.enumerated()), id: \.element.date) { i, d in
                let line = lines[d.date]
                let head = [line?.title, d.title].compactMap { $0 }.first(where: { !$0.isEmpty }) ?? d.place ?? ""
                let rest = line?.line.flatMap { $0.isEmpty ? nil : $0 } ?? d.highlights.filter { $0 != head }.joined(separator: " · ")
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 0) {
                        Text(verbatim: "\(i + 1)").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            .frame(width: 22, height: 22).background(Theme.blue, in: .circle)
                        if i < days.count - 1 { Rectangle().fill(Theme.line).frame(width: 2).frame(maxHeight: .infinity) }
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text([Fmt.weekdayDate(d.date), d.place].compactMap { $0 }.joined(separator: " · "))
                            .font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted)
                        Text(head.isEmpty ? String(localized: "Free day") : head).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                        if !rest.isEmpty { Text(rest).font(.system(size: 13)).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
                    }
                    .padding(.bottom, 16)
                    Spacer(minLength: 0)
                    if let p = d.photoId {
                        RemoteImage(path: service.reviewPhoto(p), service: service)
                            .frame(width: 54, height: 54).clipShape(.rect(cornerRadius: 10))
                    }
                }
            }
        }
        .card(radius: Theme.rLg, padding: 16)
        .accessibilityIdentifier("reviewDays")
    }

    func photoGrid(_ p: TripReview.Photos) -> some View {
        let top = Array(p.top.prefix(6))
        let more = p.count - top.count
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: 3), spacing: 6) {
            ForEach(Array(top.enumerated()), id: \.offset) { i, id in
                Color.clear.aspectRatio(1, contentMode: .fit)
                    .overlay { RemoteImage(path: service.reviewPhoto(id), service: service) }
                    .overlay {
                        if i == top.count - 1 && more > 0 {
                            ZStack { Color.black.opacity(0.45); Text(verbatim: "+\(more)").font(.system(size: 22, weight: .bold)).foregroundStyle(.white) }
                        }
                    }
                    .clipShape(.rect(cornerRadius: 12))
            }
        }
        .accessibilityIdentifier("reviewPhotos")
    }

    func moneyCard(_ m: TripReview.Money) -> some View {
        let budget = m.budget ?? 0
        let frac = budget > 0 ? m.total / budget : 0
        let top = m.byCategory.map(\.spent).max() ?? 1
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Spent").font(Theme.small).foregroundStyle(Theme.muted)
                Text(Fmt.money(m.total, m.currency)).font(Theme.display(28)).foregroundStyle(Theme.ink).lineLimit(1).minimumScaleFactor(0.7)
                Text([budget > 0 ? String(localized: "of \(Fmt.money(budget, m.currency)) budget") : nil, m.perDay.map { String(localized: "\(Fmt.money($0, m.currency)) a day") }]
                    .compactMap { $0 }.joined(separator: " · "))
                    .font(Theme.small).foregroundStyle(Theme.muted)
            }
            if budget > 0 {
                VStack(alignment: .leading, spacing: 6) {
                    GeometryReader { g in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Theme.line)
                            Capsule().fill(frac > 1 ? Theme.red : Theme.green).frame(width: g.size.width * (appeared ? min(1, frac) : 0))
                        }
                    }
                    .frame(height: 10)
                    Text(m.total <= budget ? "\(Fmt.money(budget - m.total, m.currency)) under budget" : "\(Fmt.money(m.total - budget, m.currency)) over budget")
                        .font(.system(size: 13, weight: .semibold)).foregroundStyle(m.total <= budget ? Theme.green : Theme.red)
                }
            }
            if !m.byCategory.isEmpty {
                VStack(spacing: 12) {
                    ForEach(m.byCategory, id: \.id) { c in
                        let (name, symbol) = BudgetView.label(c.id)
                        VStack(alignment: .leading, spacing: 5) {
                            HStack {
                                Label(name, systemImage: symbol).font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
                                Spacer()
                                Text(Fmt.money(c.spent, m.currency)).font(.system(size: 13)).foregroundStyle(Theme.muted)
                            }
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Theme.line)
                                    Capsule().fill(Theme.blue).frame(width: g.size.width * (appeared ? c.spent / max(top, 1) : 0))
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                }
            }
            if m.topExpense != nil || m.topPayer != nil {
                Divider()
                if let e = m.topExpense { fact("Biggest expense", e.title, Fmt.money(e.amount, m.currency)) }
                if m.split, let p = m.topPayer { fact("Paid the most", p.name, Fmt.money(p.paid, m.currency)) }
            }
            if m.split { settle(m) }
        }
        .card(radius: Theme.rLg, padding: 18)
        .accessibilityIdentifier("reviewMoney")
    }

    func fact(_ label: LocalizedStringKey, _ value: String, _ amount: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 1) {
                Text(label).font(.system(size: 12)).foregroundStyle(Theme.muted)
                Text(value).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink).lineLimit(1)
            }
            Spacer()
            Text(amount).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
        }
    }

    @ViewBuilder
    func settle(_ m: TripReview.Money) -> some View {
        if m.settled == true || m.transfers.isEmpty {
            Label(m.settlements > 0 ? "All settled up · \(m.settlements) payments" : "All settled up",
                  systemImage: "checkmark.circle.fill")
                .font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.green)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12).background(Theme.green.opacity(0.1), in: .rect(cornerRadius: 12))
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text("Still to settle").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.orange)
                ForEach(Array(m.transfers.enumerated()), id: \.offset) { _, t in
                    HStack {
                        Text(verbatim: "\(t.from) → \(t.to)").font(.system(size: 14)).foregroundStyle(Theme.ink)
                        Spacer()
                        Text(Fmt.money(t.amount, m.currency)).font(.system(size: 14, weight: .semibold))
                    }
                }
            }
            .padding(12).background(Theme.orange.opacity(0.1), in: .rect(cornerRadius: 12))
        }
    }

    func kidsCard(_ kids: [TripReview.AI.Kid]) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ForEach(Array(kids.enumerated()), id: \.element.name) { i, k in
                HStack(alignment: .top, spacing: 12) {
                    Text(String(k.name.prefix(1))).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                        .frame(width: 36, height: 36).background(Covers.gradient(seed: i + 1), in: .circle)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(k.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                        ReviewChips(items: k.moments)
                    }
                }
            }
        }
        .card(radius: Theme.rLg, padding: 16)
        .accessibilityIdentifier("reviewKids")
    }

    func snapshotNote(_ r: TripReview) -> String {
        String(localized: "Saved on \(Fmt.short(r.generatedAt)). Later changes to the trip don't change this review.")
    }
}

/// Small rounded chips that wrap onto new lines.
struct ReviewChips: View {
    var items: [String]
    var body: some View {
        Flow(spacing: 6) {
            ForEach(items, id: \.self) { s in
                Text(s).font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.ink)
                    .padding(.horizontal, 10).padding(.vertical, 6)
                    .background(Theme.soft, in: .capsule)
            }
        }
    }
}
