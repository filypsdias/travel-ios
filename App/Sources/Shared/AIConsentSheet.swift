import SwiftUI

/// Asks before anything goes to the AI provider: in the app (AIConsentPrompt) and in the share menu.
struct AIConsentSheet: View {
    var done: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Image(systemName: "sparkles")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(Theme.blue)
                        .padding(.top, 28)
                    Text("Use AI features?")
                        .font(.system(size: 26, weight: .bold))
                        .foregroundStyle(Theme.ink)
                        .accessibilityIdentifier("aiConsent")
                    Text("When you use one of them, we send what it needs to our AI provider: your message and this trip's details (plans, bookings with their reference numbers, budget, checklist, traveller names and document expiry dates), plus any booking text, receipt or file you choose to read.")
                    Text("If you import or share a social post, we also send its caption, who posted it, any tagged place, its cover picture, anything you type about it, and the names, destinations and dates of your trips that aren't over.")
                    Text("When you use “Explore flights” without a destination, we also send it your starting city, your dates, your interests, the day you chose and whether it's for a birthday.")
                    Text("Boarding pass codes and your trip photos are never sent. A clothes photo is sent only if you turn that on for it.")
                    Text("You can turn this off any time in Account → AI features.")
                        .foregroundStyle(Theme.muted)
                    Link("Privacy policy", destination: Legal.url("privacy"))
                }
                .font(Theme.body)
                .foregroundStyle(Theme.ink)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 24)
            }
            HStack(spacing: 12) {
                Button { done(false) } label: { Text("Not now").frame(maxWidth: .infinity) }
                    .buttonStyle(.bordered)
                    .accessibilityIdentifier("aiConsentNotNow")
                Button { done(true) } label: { Text("Agree").frame(maxWidth: .infinity) }
                    .buttonStyle(.borderedProminent)
                    .accessibilityIdentifier("aiConsentAgree")
            }
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.vertical, 16)
        }
        .background(Theme.paper)
        // QA round D: no identifier on the whole sheet; it replaced the buttons' own (aiConsentAgree, aiConsentNotNow).
    }
}

/// The website's Privacy policy, Terms of Use and Support pages, in the app's language.
enum Legal {
    static func url(_ page: String) -> URL {
        let lang = Bundle.main.preferredLocalizations.first.map { $0 == "Base" ? "en" : $0 } ?? "en"
        return URL(string: "https://tripola.app/\(page)?lang=\(lang)")!
    }
}
