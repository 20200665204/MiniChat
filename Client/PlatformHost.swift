// SPDX-License-Identifier: GPL-3.0
import UIKit

@MainActor
final class PlatformHost: UIViewController {
    private var pages: [ChatPlatform: GPTBrowserViewController] = [:]
    private var selected: ChatPlatform?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        GPTFilePicker.cleanupStaleUploads()
        select(ChatPlatform.restored())
        MiniUpdates.check(from: self)
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        for (platform, controller) in pages where platform != selected {
            controller.suspendForMemoryPressure()
        }
    }

    private func select(_ platform: ChatPlatform) {
        guard selected != platform, presentedViewController == nil else { return }
        if let old = selected.flatMap({ pages[$0] }) {
            guard old.presentedViewController == nil else { return }
            old.activate(false, clearHistory: true)
            old.view.isHidden = true
            old.view.accessibilityElementsHidden = true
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
