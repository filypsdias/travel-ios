import SwiftUI
import TravelKit

/// The trip's suggestions on Today (travel #32), what matters first: rain or heat on a day with outdoor plans (with an
/// indoor swap to review), closed venues, a day that is too full, nights or flights not booked yet, and the morning brief.
/// Nothing changes on the trip until someone looks at a swap and applies it (SuggestionsView.swift); it can be put back.
struct ProactiveFeed: View {
    @Environment(TripModel.self) private var model
    var go: (TripDestination) -> Void
    var openDay: (String) -> Void
    var review: (ProactiveCard) -> Void
    var choose: () -> Void

    var body: some View {
        if !model.cards.isEmpty {
            VStack(alignment: .leading, spacing: 12) {
                SectionTitle(title: "Suggestions", action: "Choose", onAction: choose)
                ForEach(model.cards) { card in
                    ProactiveCardView(card: card, go: go, openDay: openDay, review: { review(card) })
                        .transition(.opacity.combined(with: .scale(scale: 0.96)))
                }
            }
            .padding(.horizontal, 20)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("proactiveCards")
        } else if TripCards.speaks(on: model.suggestionsOn, start: model.trip?.startDate, end: model.trip?.endDate) {
            Button(action: choose) { none(on: model.suggestionsOn == true) }.buttonStyle(.press).padding(.horizontal, 20)
                .accessibilityIdentifier("suggestionsEmpty")
        }
    }

    private func none(on: Bool) -> some View {
        HStack(spacing: 14) {
            Image(systemName: on ? "sparkles" : "bell.slash.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 38, height: 38).background(on ? Theme.green : Color(hex: 0x8E8E93), in: .rect(cornerRadius: 11)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Group { if on { Text("Your plan is up to date") } else { Text("Suggestions are off for this trip") } }.font(Theme.title).foregroundStyle(Theme.ink)
                Group { if on { Text("New ideas show up here when they can help.") } else { Text("Tap to turn them on or pick topics.") } }.font(Theme.small).foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true)
        }
        .card(radius: Theme.rLg)
        .accessibilityElement(children: .combine)
    }
}

struct ProactiveCardView: View {
    @Environment(TripModel.self) private var model
    var card: ProactiveCard
    var go: (TripDestination) -> Void
    var openDay: (String) -> Void
    var review: () -> Void

    var tint: Color {
        switch card.kind {
        case "weather": card.weather?.condition == "heat" ? Theme.orange : Theme.blue
        case "gaps": Theme.orange
        case "closures": Theme.red
        case "rest": Color(hex: 0x30B0C7)
        default: Color(hex: 0xF5A524)
        }
    }

    var symbol: String {
        switch card.kind {
        case "weather": Self.symbol(card.weather?.condition)
        case "gaps": card.gaps?.missing == "hotel" ? "bed.double.fill" : "airplane"
        case "closures": "calendar.badge.exclamationmark"
        case "rest": "hourglass"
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
            if let w = card.weather, card.status != "applied" { WeatherNumbers(weather: w) }
            if let m = card.morning { morning(m) }
            // Side by side when there's room, below each other when the words are long.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { doing }
                VStack(alignment: .leading, spacing: 10) { doing }
            }
        }
        .card(radius: Theme.rLg)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("card-\(card.id)")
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

    /// What to do about it: one button, as wide as its words.
    @ViewBuilder
    var doing: some View {
        let applied = card.status == "applied"
        if applied { Label("Applied", systemImage: "checkmark.circle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.green) }
        else if let w = card.weather { WeatherAttribution(attribution: w.attribution ?? .apple) }
        else if let n = card.gaps?.nights, let first = n.first {
            Label(Fmt.range(first, n.count > 1 ? n.last : nil), systemImage: "calendar").font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
        }
        Spacer(minLength: 8)
        Group {
            if card.action?.type == "swap" {
                if applied { Button("View", action: review).buttonStyle(.glass).accessibilityIdentifier("reviewCard-\(card.id)") }
                else { Button("suggestion.review", action: review).buttonStyle(.glassProminent).tint(Theme.blue).accessibilityIdentifier("reviewCard-\(card.id)") }
            } else if card.kind == "gaps" {
                Button("Open bookings") { go(.bookings) }.buttonStyle(.glass).accessibilityIdentifier("cardBookings-\(card.id)")
            } else if let day = card.day {
                Button("Open the day") { openDay(day) }.buttonStyle(.glass).accessibilityIdentifier("cardDay-\(card.id)")
            }
        }
        .font(.system(size: 14, weight: .semibold))
    }
}

/// The forecast in two numbers: high and low, and the chance of rain.
struct WeatherNumbers: View {
    var weather: ProactiveCard.Weather
    var body: some View {
        HStack(spacing: 14) {
            if let h = weather.highC {
                Label { Text(verbatim: [h, weather.lowC].compactMap { $0 }.map { "\(Int($0.rounded()))°" }.joined(separator: " / ")) } icon: { Image(systemName: "thermometer.medium") }
            }
            if let p = weather.precipPct {
                Label { Text(verbatim: Fmt.percent(p / 100)) } icon: { Image(systemName: "drop.fill") }
                    .accessibilityLabel("Chance of rain \(Fmt.percent(p / 100))")
            }
        }
        .labelStyle(.titleAndIcon)
        .font(.system(size: 14, weight: .medium)).foregroundStyle(Theme.ink)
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
