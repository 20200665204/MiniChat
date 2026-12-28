// SPDX-License-Identifier: GPL-3.0
import UIKit

@MainActor
final class PlatformHost: UIViewController {
    private var pages: [ChatPlatform: GPTBrowserViewController] = [:]
    private var pool = SessionPoolTracker(capacity: 2)
    private var selected: ChatPlatform?
    private var pendingDeepLink: URL?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        GPTFilePicker.cleanupStaleUploads()
        if let url = pendingDeepLink {
            pendingDeepLink = nil
            if !openDeepLink(url) {
                select(ChatPlatform.restored())
            }
        } else {
            select(ChatPlatform.restored())
        }
        MiniUpdates.check(from: self)
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        let evicted = pool.evictBackground(keeping: selected)
        for platform in evicted where platform != selected {
            pages[platform]?.suspendForMemoryPressure()
        }
        for (platform, controller) in pages where platform != selected {
            controller.suspendForMemoryPressure()
        }
    }

    func handleDeepLink(_ url: URL) {
        guard isViewLoaded else {
            pendingDeepLink = url
            return
        }
        _ = openDeepLink(url)
    }

    @discardableResult
    private func openDeepLink(_ url: URL) -> Bool {
        guard let link = MiniDeepLink.parse(url) else { return false }
        if presentedViewController != nil {
            dismiss(animated: false)
        }
        if let current = selected.flatMap({ pages[$0] }), current.presentedViewController != nil {
            current.dismiss(animated: false)
        }
        select(link.platform, targetURL: link.targetURL, force: true)
        return true
    }

    private func select(_ platform: ChatPlatform, targetURL: URL? = nil, force: Bool = false) {
        guard force || presentedViewController == nil else { return }

        if selected == platform {
            if let targetURL {
                pages[platform]?.openTrustedURL(targetURL)
            }
            return
        }

        if let old = selected.flatMap({ pages[$0] }) {
            guard force || old.presentedViewController == nil else { return }
            old.activate(false, clearHistory: true)
            old.view.isHidden = true
            old.view.accessibilityElementsHidden = true
        }

        let evicted = pool.activate(platform)
        for dropped in evicted where dropped != platform {
            pages[dropped]?.suspendForMemoryPressure()
        }

        let next: GPTBrowserViewController
        if let existing = pages[platform] {
            next = existing
        } else {
            next = GPTBrowserViewController(platform: platform)
            pages[platform] = next
            next.switchPlatform = { [weak self] in self?.select($0) }
            addChild(next)
            next.view.frame = view.bounds
            next.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            view.addSubview(next.view)
            next.didMove(toParent: self)
        }

        selected = platform
        if let targetURL {
            next.openTrustedURL(targetURL)
        }
        next.view.isHidden = false
        next.view.accessibilityElementsHidden = false
        view.bringSubviewToFront(next.view)
        next.activate(true)
        UserDefaults.standard.set(platform.rawValue, forKey: ChatPlatform.lastKey)
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    func activate(_ active: Bool) {
        if let selected { pages[selected]?.activate(active) }
    }
}
