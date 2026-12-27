// SPDX-License-Identifier: GPL-3.0
#if os(macOS)
import AppKit
typealias ChatView = NSView
typealias ChatGuide = NSLayoutGuide
#else
import UIKit
typealias ChatView = UIView
typealias ChatGuide = UILayoutGuide
#endif

enum ChatDevice {
    case phone, tablet

    // Keep a rotated phone below the 600-point tablet breakpoint, without
    // zooming the document or letting the keyboard affect the horizontal axis.
    @MainActor
    func constrain(_ page: ChatView, inside safe: ChatGuide,
                   toolbar: ChatView, keyboard: ChatGuide) {
        let fill = page.widthAnchor.constraint(equalTo: safe.widthAnchor)
        let rest = page.bottomAnchor.constraint(equalTo: toolbar.topAnchor)
        fill.priority = .defaultHigh
        // Yield before UIKit stretches the toolbar to fill the keyboard area.
        rest.priority = .init(rawValue: 249)
        var constraints = [
            page.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            page.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor),
            fill,
            page.topAnchor.constraint(equalTo: safe.topAnchor),
            page.bottomAnchor.constraint(lessThanOrEqualTo: toolbar.topAnchor),
            page.bottomAnchor.constraint(lessThanOrEqualTo: keyboard.topAnchor),
            rest
        ]
        if self == .phone {
            constraints.append(page.widthAnchor.constraint(lessThanOrEqualToConstant: 599))
        }
        NSLayoutConstraint.activate(constraints)
    }

    func usesWideToolbar(availableWidth: CGFloat) -> Bool {
        self == .tablet && availableWidth >= 520
    }
}
