import SwiftUI
import TravelKit

/// A place card opened from the draft: the place as planned, and what the server found for it (may be nil).
struct PlaceSheet: Identifiable {
    var id: String
    var place: PlanPlace
    var info: PlaceInfo?
}

/// "Breakfast", "Lunch", "Dinner", "Snack" for a planned meal.
enum MealLabel {
    static func text(_ meal: String?) -> String? {
        switch meal {
        case "breakfast": String(localized: "Breakfast")
        case "lunch": String(localized: "Lunch")
        case "dinner": String(localized: "Dinner")
        case "snack": String(localized: "Snack")
        default: nil
        }
    }

    static func pill(_ meal: String?) -> some View {
        Group {
            if let t = text(meal) {
                Label(t, systemImage: "fork.knife")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Theme.orange)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(Theme.orange.opacity(0.12), in: .capsule)
                    .accessibilityIdentifier("meal-\(meal ?? "")")
            }
        }
    }
}

extension PlaceInfo {
    /// Whose score it is, for next to it. The demo's are invented and say so.
    var ratingSourceName: String? {
        switch ratingSource { case "google": "Google Maps"; case "demo": String(localized: "Example"); default: nil }
    }
}

/// ★ 4.6 Google Maps · $$ — stars only when the server sent a rating, never made up, and with whose they are.
struct RatingLine: View {
    var info: PlaceInfo?

    var body: some View {
        let stars = info?.ratingText(Fmt.locale)
        let price = info?.priceSymbols
        if stars != nil || price != nil {
            HStack(spacing: 6) {
                if let stars {
                    Text(verbatim: "★ \(stars)").foregroundStyle(Theme.ink)
                        .accessibilityLabel(Text("Rated \(stars)"))
                        .accessibilityIdentifier("placeRating")
                    if let source = info?.ratingSourceName { Text(verbatim: source).font(.system(size: 12)).foregroundStyle(Theme.muted) }
                }
                if stars != nil && price != nil { Text(verbatim: "·").foregroundStyle(Theme.muted) }
                if let price {
                    Text(verbatim: price).foregroundStyle(Theme.green)
                        .accessibilityLabel(Text("Price level \(price.count) of 4"))
                }
            }
            .font(.system(size: 13, weight: .semibold))
        }
    }
}

/// The place's photo, or its kind's icon while there is none.
struct PlaceThumb: View {
    var place: PlanPlace
    var info: PlaceInfo?
    var service: any TravelService
    var size: CGFloat = 56

    var body: some View {
        if let photo = info?.photo {
            RemoteImage(path: photo, service: service)
                .frame(width: size, height: size)
                .clipShape(.rect(cornerRadius: 12))
                .accessibilityHidden(true)
        } else {
            KindIcon(kind: ItemKind(rawValue: place.kind) ?? .activity, size: 40)
                .frame(width: size, height: size)
        }
    }
}

/// Everything known about a planned place: photo and its credit, stars, the summary, opening hours, and buttons to
/// the website, a call, Wikipedia and directions.
struct PlaceDetailSheet: View {
    var sheet: PlaceSheet
    var service: any TravelService
    var currency: String?
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var choosingMaps = false

    var place: PlanPlace { sheet.place }
    var info: PlaceInfo? { sheet.info }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    VStack(alignment: .leading, spacing: 8) {
                        Text(place.name).font(Theme.display(24)).foregroundStyle(Theme.ink)
                            .accessibilityAddTraits(.isHeader)
                        HStack(spacing: 8) {
                            MealLabel.pill(place.meal)
                            let meta = [place.time.map { Fmt.time($0) }, place.area.isEmpty ? nil : place.area].compactMap { $0 }
                            if !meta.isEmpty { Text(meta.joined(separator: " · ")).font(Theme.small).foregroundStyle(Theme.muted) }
                        }
                        RatingLine(info: info)
                        if let a = info?.address ?? place.address, !a.isEmpty {
                            Text(a).font(Theme.small).foregroundStyle(Theme.muted)
                        }
                    }
                    actions
                    if let s = info?.summary ?? (place.why.isEmpty ? nil : place.why) {
                        Text(s).font(Theme.body).foregroundStyle(Theme.ink).fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("placeSummary")
                    }
                    if let hours = info?.openHours, !hours.isEmpty {
                        VStack(alignment: .leading, spacing: 6) {
                            Label("Opening hours", systemImage: "clock").font(.system(size: 15, weight: .semibold)).foregroundStyle(Theme.ink)
                            ForEach(hours, id: \.self) { Text(verbatim: $0).font(Theme.small).foregroundStyle(Theme.muted) }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("placeHours")
                    }
                    if let c = place.estCostBrl {
                        Label(c == 0 ? String(localized: "Free") : Fmt.money(c, currency), systemImage: "creditcard")
                            .font(Theme.small).foregroundStyle(Theme.muted)
                    }
                }
                .padding(20)
            }
            .background(Theme.paper)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }.accessibilityIdentifier("placeDetailDone")
                }
            }
            .mapsChooser(place.name, isPresented: $choosingMaps) {
                MapsOpener.place(MapStop(name: place.name, lat: place.lat ?? info?.lat, lng: place.lng ?? info?.lng, address: info?.address ?? place.address), in: $0)
            }
        }
        .accessibilityIdentifier("placeDetail")
    }

    @ViewBuilder
    var header: some View {
        ZStack(alignment: .bottomTrailing) {
            if let photo = info?.photo {
                RemoteImage(path: photo, service: service)
                    .frame(maxWidth: .infinity).frame(height: 210)
                    .clipped()
            } else {
                ZStack {
                    Covers.gradient(seed: place.name.unicodeScalars.reduce(0) { $0 + Int($1.value) })
                    Image(systemName: (ItemKind(rawValue: place.kind) ?? .activity).symbol)
                        .font(.system(size: 44, weight: .semibold)).foregroundStyle(.white.opacity(0.9))
                }
                .frame(height: 150)
            }
            if let credit = info?.photoCredit, info?.photo != nil {
                Text(verbatim: credit).font(.system(size: 10)).foregroundStyle(.white)
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(.black.opacity(0.45), in: .capsule)
                    .padding(8)
                    .accessibilityLabel(Text("Photo: \(credit)"))
            }
        }
        .clipShape(.rect(cornerRadius: 18))
    }

    var actions: some View {
        HStack(spacing: 10) {
            if let w = info?.website, let url = URL(string: w) {
                action("Website", "safari", id: "placeWebsite") { openURL(url) }
            }
            if let p = info?.phone, let url = URL(string: "tel:" + p.filter { $0.isNumber || $0 == "+" }) {
                action("Call", "phone", id: "placeCall") { openURL(url) }
            }
            if let w = info?.wikiUrl, let url = URL(string: w) {
                action("Wikipedia", "book", id: "placeWiki") { openURL(url) }
            }
            action("Directions", "arrow.triangle.turn.up.right.diamond", id: "placeDirections") { choosingMaps = true }
        }
    }

    func action(_ title: LocalizedStringKey, _ icon: String, id: String, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                Text(title).font(.system(size: 12, weight: .medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 10)
        }
        .buttonStyle(.glass)
        .accessibilityIdentifier(id)
    }
}
