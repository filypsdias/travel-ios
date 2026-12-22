import SwiftUI
import UIKit
import UniformTypeIdentifiers
import TravelKit

/// Tripola in the iPhone's share menu. It takes the link (and any text) another app shares and shows SharePostView;
/// everything happens here, so the person goes straight back to the app they were in.
final class ShareViewController: UIViewController {
    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = UIColor(Theme.paper)
        // Closing goes through Cancel, so a swipe can't drop a save halfway.
        isModalInPresentation = true
        let login = SharedLogin.read()
        LanguageBundle.use(login?.language)
        AppLanguage.chosen = login?.language
        Fmt.locale = login?.language.map { Locale(identifier: $0) } ?? Locale.current
        Fmt.text = { NSLocalizedString($0, comment: "") }
        PlanWords.install()
        Task { await show(login) }
    }

    private func show(_ login: SharedLogin?) async {
        var unlock: (@Sendable () async -> Bool)?
        if login?.locked == true { unlock = { await SharedLogin.unlock() } }
        let flow = SharePostFlow(service: login?.service, shared: await shared(), unlock: unlock)
        let root = SharePostView(flow: flow) { [weak self] in self?.extensionContext?.completeRequest(returningItems: nil) }
            .environment(\.locale, Locale(identifier: login?.language ?? AppLanguage.match(Locale.preferredLanguages)))
        let host = UIHostingController(rootView: root)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)
    }

    /// Links first, then text: apps share a post as a link, as a sentence with the link in it, or both.
    private func shared() async -> [String?] {
        let items = (extensionContext?.inputItems ?? []).compactMap { $0 as? NSExtensionItem }
        let files = items.flatMap { $0.attachments ?? [] }
        var links: [String?] = [], texts: [String?] = []
        for f in files {
            if f.hasItemConformingToTypeIdentifier(UTType.url.identifier), !f.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                links.append(await Self.load(f, .url))
            } else if f.hasItemConformingToTypeIdentifier(UTType.plainText.identifier) {
                texts.append(await Self.load(f, .plainText))
            }
        }
        return links + texts + items.map { $0.attributedContentText?.string }
    }

    private static func load(_ f: NSItemProvider, _ type: UTType) async -> String? {
        await withCheckedContinuation { c in
            f.loadItem(forTypeIdentifier: type.identifier, options: nil) { @Sendable value, _ in
                switch value {
                case let u as URL: c.resume(returning: u.absoluteString)
                case let s as String: c.resume(returning: s)
                case let d as Data: c.resume(returning: String(data: d, encoding: .utf8))
                default: c.resume(returning: nil)
                }
            }
        }
    }
}
