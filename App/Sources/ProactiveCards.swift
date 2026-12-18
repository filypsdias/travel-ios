import SwiftUI
import TravelKit

/// The trip's proactive cards on Today (travel #32): rain or heat on a day with outdoor plans (with an indoor swap),
/// nights or flights not booked yet, and the morning brief. Nothing changes on the trip until someone taps Apply.
struct ProactiveFeed: View {
    @Environment(TripModel.self) private var model
    var go: (TripDestination) -> Void

    var body: some View {
        if !model.cards.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "For your trip")
                ForEach(model.cards) { card in
                    ProactiveCardView(card: card, go: go)
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .padding(.horizontal, 20)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("proactiveCards")
        }
    }
}

struct ProactiveCardView: View {
    @Environment(TripModel.self) private var model
    var card: ProactiveCard
    var go: (TripDestination) -> Void
    @State private var working = false

    var tint: Color {
        switch card.kind {
        case "weather": card.weather?.condition == "heat" ? Theme.orange : Theme.blue
        case "gaps": Theme.orange
        default: Color(hex: 0xF5A524)
        }
    }

    var symbol: String {
        switch card.kind {
        case "weather": Self.symbol(card.weather?.condition)
        case "gaps": card.gaps?.missing == "hotel" ? "bed.double.fill" : "airplane"
        default: "sunrise.fill"
        }
    }

    static func symbol(_ condition: String?) -> String {
        switch condition {
        case "rain": "cloud.rain.fill"
        case "heat": "thermometer.sun.fill"
        case "clear": "sun.max.fill"
        case "cloudy": "cloud.fill"
        case "snow": "cloud.snow.fill"
        case "storm", "thunderstorm": "cloud.bolt.rain.fill"
        default: "cloud.sun.fill"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: symbol).font(.system(size: 18, weight: .semibold)).foregroundStyle(tint)
                    .symbolRenderingMode(.multicolor)
                    .frame(width: 40, height: 40).background(tint.opacity(0.12), in: .rect(cornerRadius: 12))
                VStack(alignment: .leading, spacing: 3) {
                    if let day = card.day { Text(Fmt.weekdayDate(day)).font(Theme.badge).kerning(0.4).textCase(.uppercase).foregroundStyle(tint) }
                    Text(card.title).font(Theme.title).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                    if !card.body.isEmpty { Text(card.body).font(Theme.small).foregroundStyle(Theme.muted).fixedSize(horizontal: false, vertical: true) }
                }
                Spacer(minLength: 0)
                Button { Task { await model.dismiss(card: card) } } label: {
                    Image(systemName: "xmark").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted)
                        .frame(width: 30, height: 30).contentShape(.rect)
                }
                .accessibilityLabel("Dismiss")
                .accessibilityIdentifier("dismissCard-\(card.id)")
            }
            if let w = card.weather { forecast(w) }
            if let m = card.morning { morning(m) }
            if let g = card.gaps { gaps(g) }
            if let a = card.action, a.type == "swap" { swap(a) }
            if let w = card.weather { WeatherAttribution(attribution: w.attribution ?? .apple) }
        }
        .card(radius: Theme.rLg)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("card-\(card.id)")
    }

    func forecast(_ w: ProactiveCard.Weather) -> some View {
        HStack(spacing: 14) {
            if let h = w.highC {
                Label { Text(verbatim: [h, w.lowC].compactMap { $0 }.map { "\(Int($0.rounded()))°" }.joined(separator: " / ")) } icon: { Image(systemName: "thermometer.medium") }
            }
            if let p = w.precipPct {
                Label { Text(verbatim: Fmt.percent(p / 100)) } icon: { Image(systemName: "drop.fill") }
                    .accessibilityLabel("Chance of rain \(Fmt.percent(p / 100))")
            }
        }
        .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
    }

    func morning(_ m: ProactiveCard.Morning) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(m.items.enumerated()), id: \.offset) { _, e in
                HStack(spacing: 10) {
                    Text(verbatim: Fmt.time(e.time)).font(.system(size: 14, weight: .semibold).monospacedDigit()).foregroundStyle(Theme.muted)
                        .frame(width: 48, alignment: .leading)
                    Text(e.title).font(.system(size: 15)).foregroundStyle(Theme.ink).lineLimit(2)
                }
            }
            HStack(spacing: 14) {
                if let l = m.leaveAt { Label("Leave at \(Fmt.time(l))", systemImage: "figure.walk") }
                if let s = m.sunset { Label("Sunset \(Fmt.time(s))", systemImage: "sunset.fill") }
            }
            .font(.system(size: 13, weight: .medium)).foregroundStyle(Theme.muted)
        }
    }

    @ViewBuilder
    func gaps(_ g: ProactiveCard.Gaps) -> some View {
        HStack {
            if let n = g.nights, let first = n.first {
                Label(Fmt.range(first, n.count > 1 ? n.last : nil), systemImage: "calendar").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
            }
            Spacer()
            Button("Open bookings") { go(.bookings) }
                .font(.system(size: 14, weight: .semibold))
                .buttonStyle(.glass)
                .accessibilityIdentifier("cardBookings-\(card.id)")
        }
    }

    /// The outdoor plans struck through, the indoor ideas that take their place, and Apply.
    func swap(_ a: ProactiveCard.Action) -> some View {
        let items = model.full?.items ?? []
        let removed = a.remove.compactMap { id in items.first { $0.id == id } }
        let applied = card.status == "applied"
        return VStack(alignment: .leading, spacing: 8) {
            ForEach(removed) { i in
                Label { Text(i.title).strikethrough().foregroundStyle(Theme.muted) } icon: {
                    Image(systemName: "minus.circle.fill").foregroundStyle(Theme.red)
                }
                .font(.system(size: 14))
                .accessibilityLabel("Remove \(i.title)")
            }
            ForEach(Array(a.add.enumerated()), id: \.offset) { _, idea in
                Label {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(idea.title).foregroundStyle(Theme.ink)
                        if let n = idea.notes, !n.isEmpty { Text(n).font(.system(size: 12.5)).foregroundStyle(Theme.muted).lineLimit(2) }
                    }
                } icon: { Image(systemName: "plus.circle.fill").foregroundStyle(Theme.green) }
                .font(.system(size: 14))
                .accessibilityLabel("Add \(idea.title)")
            }
            if applied {
                Label("Applied", systemImage: "checkmark.circle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.green)
            } else if card.canApply && model.canEdit {
                HStack(spacing: 10) {
                    Button {
                        working = true
                        Task { await model.apply(card: card); working = false }
                    } label: {
                        HStack(spacing: 6) {
                            if working { ProgressView().controlSize(.small).tint(.white) }
                            Text(a.label.isEmpty ? String(localized: "Apply") : a.label).lineLimit(1)
                        }
                        .font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.glassProminent)
                    .disabled(working)
                    .accessibilityIdentifier("applyCard-\(card.id)")
                    Button("Dismiss") { Task { await model.dismiss(card: card) } }
                        .font(.system(size: 15, weight: .semibold))
                        .buttonStyle(.glass)
                        .accessibilityIdentifier("dismissSwap-\(card.id)")
                }
                .padding(.top, 4)
            }
        }
    }
}

/// Apple Weather asks for its mark and a link to its data sources wherever its forecast shows.
struct WeatherAttribution: View {
    var attribution: ProactiveCard.Attribution
    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                Image(systemName: "applelogo")
                Text(verbatim: "Weather")
            }
            .font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.ink)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text(verbatim: attribution.name ?? "Apple Weather"))
            if let s = attribution.url, let url = URL(string: s) {
                Link("Data sources", destination: url).font(.system(size: 12, weight: .medium))
                    .accessibilityIdentifier("weatherSources")
            }
        }
    }
}
