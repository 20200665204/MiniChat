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

    static let appRailWidth: CGFloat = 54
    static let railMinimumWidth: CGFloat = 900
    static let standardHeaderHeight: CGFloat = 46
    static let compactHeaderHeight: CGFloat = 40

    func canPin(width: CGFloat) -> Bool { self == .tablet && width >= 900 }

    func canShowAppRail(width: CGFloat) -> Bool { self == .tablet && width >= Self.railMinimumWidth }

    func contentWidth(for totalWidth: CGFloat, appRailActive: Bool) -> CGFloat {
        max(0, totalWidth - (appRailActive ? Self.appRailWidth : 0))
    }

    func sidebarWidth(_ width: CGFloat) -> CGFloat {
        if canPin(width: width) { return min(320, max(254, (width * 0.26).rounded())) }
        return min(322, max(0, (width * 0.85).rounded()))
    }

    // The column is inset on the leading edge only for a pinned sidebar.
    // A drawer overlays the page without changing its viewport.
    // When overlayHeader is true, the page stays pinned to column.topAnchor so
    // GeckoView's dynamic toolbar API translates the page smoothly without reflow.
    @MainActor
    func constrain(_ page: ChatView, inside column: ChatGuide,
                   header: ChatView, keyboard: ChatGuide,
                   constrainPhoneWidth: Bool = true,
                   overlayHeader: Bool = false) {
        let fill = page.widthAnchor.constraint(equalTo: column.widthAnchor)
        let rest = page.bottomAnchor.constraint(equalTo: column.bottomAnchor)
        fill.priority = .defaultHigh
        rest.priority = .defaultHigh
        var constraints = [
            header.topAnchor.constraint(equalTo: column.topAnchor),
            header.leadingAnchor.constraint(equalTo: page.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: page.trailingAnchor),
            page.centerXAnchor.constraint(equalTo: column.centerXAnchor),
            page.widthAnchor.constraint(lessThanOrEqualTo: column.widthAnchor),
            fill,
            page.topAnchor.constraint(equalTo: overlayHeader ? column.topAnchor : header.bottomAnchor),
            page.bottomAnchor.constraint(lessThanOrEqualTo: column.bottomAnchor),
            page.bottomAnchor.constraint(lessThanOrEqualTo: keyboard.topAnchor),
            rest
        ]
        if self == .phone && constrainPhoneWidth {
            constraints.append(page.widthAnchor.constraint(lessThanOrEqualToConstant: 599))
        }
        NSLayoutConstraint.activate(constraints)
    }
}
