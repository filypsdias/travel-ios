import SwiftUI
import TravelKit

// The forecast for the trip's days and what to pack for it (travel #99), opened from Ask and from the Packing list. No AI.
// Nothing goes on the list until a tap, and the batch can be taken back. The words are the website's (web/src/trip/Forecast.tsx).

struct ForecastRow: View {
    var body: some View {
        HStack(spacing: 14) {
            Image(systemName: "cloud.sun.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.blue)
                .frame(width: 40, height: 40).background(Theme.blue.opacity(0.12), in: .rect(cornerRadius: 11, style: .continuous)).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text("Weather and packing").font(Theme.body.weight(.semibold)).foregroundStyle(Theme.ink)
                Text("The forecast for your days, and what to bring").font(Theme.small).foregroundStyle(Theme.muted)
            }
            .multilineTextAlignment(.leading)
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(Theme.muted).accessibilityHidden(true)
        }
        .contentShape(.rect)
    }
}

struct ForecastView: View {
    @Environment(TripModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// From Ask, the way to the list; the Packing list itself is right behind this.
    var openPacking: (() -> Void)?
    @State private var data: TripForecast?
    @State private var problem: String?
    @State private var off: Set<String> = []
    @State private var added: [Picked] = []
    @State private var note: String?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let data { if data.state == "ok" { days(data); pack(data) } else { without(data) } }
                    else if let problem { Text(problem).font(Theme.body).foregroundStyle(Theme.red); retry }
                    else { ProgressView("Getting the forecast").frame(maxWidth: .infinity, minHeight: 160) }
                }
                .padding(16)
            }
            .screenBackground()
            .navigationTitle("Weather and packing").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.accessibilityIdentifier("closeForecast") } }
            .sensoryFeedback(.success, trigger: added.count) { $1 > $0 }
            .task { await load() }
        }
        .tint(Theme.blue)
    }

    private func load() async {
        do { let d = try await model.service.forecast(trip: model.id); withAnimation(Theme.spring) { data = d; problem = nil } }
        catch { if !Task.isCancelled { withAnimation { problem = error.localizedDescription } } }
    }

    // MARK: The days

    private func days(_ f: TripForecast) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 0) {
                ForEach(f.days) { d in
                    day(d)
                    if d.id != f.days.last?.id { Divider() }
                }
            }
            .card(padding: 14)
            if !f.missing.isEmpty {
                Text("No forecast yet for \(list(f.missing)). Nothing is suggested without one.").font(Theme.small).foregroundStyle(Theme.muted).accessibilityIdentifier("forecastMissing")
            }
            VStack(alignment: .leading, spacing: 4) {
                WeatherAttribution(attribution: f.attribution ?? .apple)
                if let t = stamp(f.updatedAt) { Text("Last update: \(t)").font(.system(size: 12)).foregroundStyle(Theme.muted) }
            }
        }
    }

    private func day(_ d: TripForecast.Day) -> some View {
        HStack(spacing: 12) {
            Image(systemName: d.condition == "wind" ? "wind" : ProactiveCardView.symbol(d.condition)).font(.system(size: 20)).foregroundStyle(tint(d.condition)).frame(width: 30)
                .accessibilityLabel(condition(d.condition))
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: Fmt.weekdayDate(d.date)).font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                HStack(spacing: 8) {
                    if let p = d.place { Text(verbatim: p) }
                    if let r = d.precipPct { Label { Text(verbatim: Fmt.percent(r / 100)) } icon: { Image(systemName: "drop.fill") }.labelStyle(.titleAndIcon).accessibilityLabel("Chance of rain \(Fmt.percent(r / 100))") }
                }
                .font(Theme.small).foregroundStyle(Theme.muted)
            }
            Spacer(minLength: 8)
            (Text(verbatim: "\(Int(d.highC.rounded()))° ").foregroundStyle(Theme.ink) + Text(verbatim: "\(Int(d.lowC.rounded()))°").foregroundStyle(Theme.muted))
                .font(.system(size: 15, weight: .semibold).monospacedDigit())
        }
        .padding(.vertical, 9)
        .accessibilityElement(children: .combine)
    }

    // MARK: What to pack

    @ViewBuilder private func pack(_ f: TripForecast) -> some View {
        let open = f.items.filter { !$0.onList }, chosen = open.filter { !off.contains($0.key) }
        if f.items.isEmpty {
            Text("Nothing special to pack for these days.").font(Theme.body).foregroundStyle(Theme.muted)
            toPacking
        } else {
            VStack(alignment: .leading, spacing: 12) {
                Text("What to pack for it").font(Theme.title).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                ForEach(f.groups) { g in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: "\(reason(g.why)) · \(list(g.dates))").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(Theme.muted)
                        ForEach(g.items) { row($0) }
                    }
                }
                if !model.canEdit { Text("What you add here only you can see.").font(Theme.small).foregroundStyle(Theme.muted) }
                if !added.isEmpty {
                    HStack {
                        Label("Added: \(added.count)", systemImage: "checkmark.circle.fill").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.green)
                        Spacer(minLength: 8)
                        Button("Undo") { undo() }.font(.system(size: 14, weight: .semibold)).frame(minHeight: 44).disabled(busy).accessibilityIdentifier("undoForecast")
                    }
                }
                if let note { Text(note).font(Theme.small).foregroundStyle(Theme.muted) }
                if !open.isEmpty {
                    Button { add(chosen) } label: { Text("Add selected (\(chosen.count))").font(.system(size: 15, weight: .semibold)).frame(maxWidth: .infinity, minHeight: 32) }
                        .buttonStyle(.glassProminent).disabled(busy || chosen.isEmpty).accessibilityIdentifier("addForecast")
                }
            }
            .card()
            if !added.isEmpty || open.isEmpty { toPacking }
        }
    }

    @ViewBuilder private func row(_ x: TripForecast.Item) -> some View {
        let on = x.onList || !off.contains(x.key)
        Button { withAnimation(Theme.spring) { if off.remove(x.key) == nil { off.insert(x.key) } } } label: {
            HStack(spacing: 10) {
                Image(systemName: x.onList ? "checkmark" : on ? "checkmark.circle.fill" : "circle").font(.system(size: x.onList ? 16 : 21, weight: x.onList ? .semibold : .regular))
                    .foregroundStyle(x.onList ? Theme.green : on ? Theme.blue : Theme.muted).frame(width: 24).accessibilityHidden(true)
                Text(x.title).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.ink).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                if x.onList { Text("On the list").font(Theme.small).foregroundStyle(Theme.muted) }
            }
            .frame(minHeight: 44).contentShape(.rect)
        }
        .buttonStyle(.plain).disabled(x.onList || busy)
        .accessibilityAddTraits(on ? .isSelected : []).accessibilityIdentifier("forecast-\(x.key)")
    }

    private func add(_ items: [TripForecast.Item]) {
        act {
            let r = try await model.service.addPicks(trip: model.id, items.map(\.body))
            added += r.added
            if !r.kept.isEmpty { note = String(localized: "Already on the list, so not added again: \(r.kept.map(\.title).joined(separator: ", "))") }
        }
    }
    private func undo() {
        act {
            let r = try await model.service.undoPicks(trip: model.id, added)
            added = []
            if !r.left.isEmpty { note = String(localized: "Changed since it was added, so it stays: \(r.left.map(\.title).joined(separator: ", "))") }
        }
    }
    private func act(_ op: @escaping @MainActor () async throws -> Void) {
        busy = true; note = nil
        Task {
            do { try await op(); await model.load(); await load() } catch { withAnimation { note = error.localizedDescription } }
            busy = false
        }
    }

    // MARK: No forecast

    @ViewBuilder private func without(_ f: TripForecast) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            words(f).font(Theme.body).foregroundStyle(Theme.muted)
            if f.state == "unavailable", let t = stamp(f.updatedAt) { Text("Last update: \(t)").font(Theme.small).foregroundStyle(Theme.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading).card().accessibilityIdentifier("forecast-\(f.state)")
        if f.state == "unavailable" { retry }
        toPacking
    }
    private func words(_ f: TripForecast) -> Text {
        switch f.state {
        case "no_dates": Text("Add the trip's dates to see its forecast.")
        case "no_place": Text("Add the trip's destination, or check its spelling, to see the forecast.")
        case "too_early": Text("The forecast opens on \(Fmt.weekdayDate(f.opens)), when the trip is within 10 days. You can start packing without it.")
        case "over": Text("This trip is over, so there's no forecast to show.")
        default: Text("The forecast isn't available now. Your packing list hasn't changed, and you can keep packing without it.")
        }
    }
    private var retry: some View {
        Button { data = nil; problem = nil; Task { await load() } } label: { Label("Try again", systemImage: "arrow.clockwise").frame(maxWidth: .infinity, minHeight: 32) }.buttonStyle(.glassProminent)
    }
    @ViewBuilder private var toPacking: some View {
        if let openPacking {
            Button { dismiss(); openPacking() } label: { Text("Open Packing").frame(maxWidth: .infinity, minHeight: 32) }.buttonStyle(.glass).accessibilityIdentifier("openPacking")
        }
    }

    // MARK: Words

    private func list(_ dates: [String]) -> String { dates.map(Fmt.weekdayDate).formatted(.list(type: .and).locale(Fmt.locale)) }
    private func stamp(_ iso: String?) -> String? { Fmt.moment(iso) }
    private func tint(_ c: String) -> Color { switch c { case "rain", "snow": Theme.blue; case "heat", "clear": Theme.orange; default: Theme.muted } }
    private func condition(_ c: String) -> Text {
        switch c {
        case "rain": Text("Rain")
        case "snow": Text("Snowfall")
        case "cloudy": Text("Cloudy")
        case "wind": Text("Windy")
        case "heat": Text("Heat")
        default: Text("Clear sky")
        }
    }
    private func reason(_ why: String) -> String {
        switch why {
        case "rain": String(localized: "Rain")
        case "snow": String(localized: "Snowfall")
        case "cold": String(localized: "Cold weather")
        case "cool": String(localized: "Cool mornings or evenings")
        default: String(localized: "Heat")
        }
    }
}

extension Fmt {
    /// A server's moment on the phone's clock: "23 Dec, 14:05".
    static func moment(_ iso: String?) -> String? {
        guard let iso, let d = ISO8601DateFormatter.withFraction.date(from: iso) ?? ISO8601DateFormatter().date(from: iso) else { return nil }
        return d.formatted(.dateTime.day().month(.abbreviated).hour().minute().locale(Fmt.locale))
    }
}
