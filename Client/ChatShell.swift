// SPDX-License-Identifier: GPL-3.0
import UIKit

@MainActor
final class ChatShell: NSObject {
    let history: HistorySidebar
    private let device: ChatDevice
    private let platform: ChatPlatform
    private let column = UILayoutGuide()
    private let header = UIView()
    private let headerDivider = UIView()
    private let shade = UIControl()
    private let picker = UIButton(type: .system)
    private let leadingStack = UIStackView()
    private let trailingStack = UIStackView()
    private let leading = UIButton(type: .system)
    private let forward = UIButton(type: .system)
    private let secondaryTrailing = UIButton(type: .system)
    private let trailing = UIButton(type: .system)
    private var inset: NSLayoutConstraint!
    private var drawerLeft: NSLayoutConstraint!
    private var drawerWidth: NSLayoutConstraint!
    private var headerHeight: NSLayoutConstraint!
    private var pinned = false
    private var drawerOpen = false
    private var wantsPinned = true
    private var available: CGFloat = 0
    private var inChat = false
    private var badge = false

    var onSwitch: ((ChatPlatform) -> Void)?
    var onBack: (() -> Void)?
    var onForward: (() -> Void)?
    var onHome: (() -> Void)?
    var onToggleDesktopMode: (() -> Void)?

    var canGoBack = false { didSet { updateButtons() } }
    var canGoForward = false { didSet { updateButtons() } }
    var prefersDesktopMode = false { didSet { updateButtons() } }
    var drawerVisible: Bool { drawerOpen }
    var showsHistory: Bool { platform.usesEnhancedChatSurface && (pinned || drawerOpen) }
    var settingsAnchorView: UIView { trailing }

    init(platform: ChatPlatform, device: ChatDevice) {
        self.platform = platform
        self.device = device
        history = HistorySidebar(platform: platform)
    }

    func install(in view: UIView, page: UIView) {
        let safe = view.safeAreaLayoutGuide
        view.addLayoutGuide(column)
        for child in [header, shade, history] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }

        headerDivider.translatesAutoresizingMaskIntoConstraints = false
        headerDivider.backgroundColor = .separator
        headerDivider.isHidden = platform.usesEnhancedChatSurface
        header.addSubview(headerDivider)

        var title = UIButton.Configuration.plain()
        title.title = platform.title
        title.titleLineBreakMode = .byTruncatingTail
        title.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { input in
            var output = input
            output.font = .systemFont(ofSize: 17, weight: .semibold)
            return output
        }
        title.image = UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold))
        title.imagePlacement = .trailing
        title.imagePadding = 5
        title.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6)
        title.baseForegroundColor = .label
        picker.configuration = title
        picker.accessibilityLabel = "\(platform.title)，切换应用"
        picker.menu = buildSwitcherMenu()
        picker.showsMenuAsPrimaryAction = true
        picker.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        leadingStack.axis = .horizontal
        leadingStack.alignment = .center
        leadingStack.spacing = 0
        leadingStack.translatesAutoresizingMaskIntoConstraints = false

        trailingStack.axis = .horizontal
        trailingStack.alignment = .center
        trailingStack.spacing = 0
        trailingStack.translatesAutoresizingMaskIntoConstraints = false

        for button in [leading, forward, secondaryTrailing, trailing] {
            button.translatesAutoresizingMaskIntoConstraints = false
            button.tintColor = .label
            button.widthAnchor.constraint(equalToConstant: 42).isActive = true
            button.heightAnchor.constraint(equalToConstant: 40).isActive = true
        }
        leadingStack.addArrangedSubview(leading)
        leadingStack.addArrangedSubview(forward)
        trailingStack.addArrangedSubview(secondaryTrailing)
        trailingStack.addArrangedSubview(trailing)

        picker.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(leadingStack)
        header.addSubview(picker)
        header.addSubview(trailingStack)

        leading.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if self.platform.usesEnhancedChatSurface {
                if !self.inChat && self.canGoBack { self.onBack?() } else { self.toggle() }
            } else if self.canGoBack {
                self.onBack?()
            } else {
                self.onHome?()
            }
        }, for: .touchUpInside)

        forward.addAction(UIAction { [weak self] _ in
            self?.onForward?()
        }, for: .touchUpInside)

        secondaryTrailing.addAction(UIAction { [weak self] _ in
            self?.onToggleDesktopMode?()
        }, for: .touchUpInside)

        trailing.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if self.platform.usesEnhancedChatSurface && !self.pinned && self.inChat {
                self.history.newChat?()
            } else {
                self.history.settings?()
            }
        }, for: .touchUpInside)

        history.toggle = { [weak self] in self?.toggle() }
        shade.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        shade.accessibilityLabel = "关闭侧栏"
        shade.addAction(UIAction { [weak self] _ in self?.closeDrawer() }, for: .touchUpInside)

        if platform.usesEnhancedChatSurface {
            let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(openEdge(_:)))
            edge.edges = .left
            view.addGestureRecognizer(edge)
        } else {
            // In web-app and Antigravity mobile modes, edge-swipe left acts as
            // familiar iOS back navigation when history is available.
            let backEdge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(backEdgeSwipe(_:)))
            backEdge.edges = .left
            view.addGestureRecognizer(backEdge)
        }

        inset = column.leadingAnchor.constraint(equalTo: safe.leadingAnchor)
        drawerLeft = history.leadingAnchor.constraint(equalTo: safe.leadingAnchor)
        drawerWidth = history.widthAnchor.constraint(equalToConstant: 288)
        headerHeight = header.heightAnchor.constraint(equalToConstant: 46)

        let centerPicker = picker.centerXAnchor.constraint(equalTo: header.centerXAnchor)
        centerPicker.priority = .defaultHigh

        NSLayoutConstraint.activate([
            inset, drawerLeft, drawerWidth, headerHeight,
            column.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            column.topAnchor.constraint(equalTo: safe.topAnchor),
            column.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            history.topAnchor.constraint(equalTo: safe.topAnchor),
            history.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            shade.topAnchor.constraint(equalTo: view.topAnchor),
            shade.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            shade.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            shade.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            leadingStack.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 4),
            leadingStack.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            trailingStack.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -4),
            trailingStack.centerYAnchor.constraint(equalTo: header.centerYAnchor),

            centerPicker,
            picker.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            picker.heightAnchor.constraint(equalTo: header.heightAnchor),
            picker.leadingAnchor.constraint(greaterThanOrEqualTo: leadingStack.trailingAnchor, constant: 4),
            picker.trailingAnchor.constraint(lessThanOrEqualTo: trailingStack.leadingAnchor, constant: -4),

            headerDivider.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            headerDivider.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            headerDivider.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            headerDivider.heightAnchor.constraint(equalToConstant: 0.5)
        ])

        device.constrain(
            page,
            inside: column,
            header: header,
            keyboard: view.keyboardLayoutGuide,
            constrainPhoneWidth: platform.constrainsPhoneWidth
        )
        history.isHidden = true
        shade.isHidden = true
        updateButtons()
    }

    private func buildSwitcherMenu() -> UIMenu {
        let sections: [UIMenu] = MiniAppGroup.allCases.map { group in
            let actions = ChatPlatform.allCases
                .filter { $0.group == group }
                .map { option in
                    UIAction(
                        title: option.title,
                        image: Self.mark(option),
                        state: platform == option ? .on : .off
                    ) { [weak self] _ in
                        guard let self, option != self.platform else { return }
                        UISelectionFeedbackGenerator().selectionChanged()
                        self.onSwitch?(option)
                    }
                }
            return UIMenu(title: group.rawValue, options: .displayInline, children: actions)
        }
        return UIMenu(children: sections)
    }

    private static func mark(_ option: ChatPlatform) -> UIImage {
        switch option {
        case .chatGPT:
            let image = UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26)).image { ctx in
                let c = ctx.cgContext
                c.translateBy(x: 13, y: 13)
                c.setStrokeColor(UIColor.black.cgColor)
                c.setLineWidth(1.7)
                c.setLineJoin(.round)
                for _ in 0..<6 {
                    c.move(to: CGPoint(x: -3.3, y: 1.9))
                    c.addLine(to: CGPoint(x: -3.3, y: -6))
                    c.addCurve(to: CGPoint(x: 6.9, y: -8.1), control1: CGPoint(x: -3.3, y: -12.2),
                               control2: CGPoint(x: 4.4, y: -13.2))
                    c.strokePath()
                    c.rotate(by: .pi / 3)
                }
            }
            return image.withRenderingMode(.alwaysTemplate)
        case .gemini:
            let image = UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26)).image { ctx in
                let c = ctx.cgContext
                c.translateBy(x: 13, y: 13)
                c.move(to: CGPoint(x: 0, y: -12))
                for _ in 0..<4 {
                    c.addQuadCurve(to: CGPoint(x: 12, y: 0), control: CGPoint(x: 1.7, y: -1.7))
                    c.rotate(by: .pi / 2)
                }
                c.clip()
                let colors = [UIColor.systemRed, .systemYellow, .systemGreen, .systemBlue].map(\.cgColor)
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.3, 0.48, 0.78]) {
                    c.drawLinearGradient(g, start: CGPoint(x: -6, y: -10), end: CGPoint(x: 6, y: 8),
                                         options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
                }
            }
            return image.withRenderingMode(.alwaysOriginal)
        case .antigravity:
            return UIImage(systemName: "sparkles.rectangle.stack") ?? UIImage(systemName: "terminal") ?? UIImage()
        case .googleDrive:
            return UIImage(systemName: "externaldrive.badge.icloud") ?? UIImage(systemName: "folder") ?? UIImage()
        case .googlePhotos:
            return UIImage(systemName: "photo.on.rectangle.angled") ?? UIImage(systemName: "photo") ?? UIImage()
        }
    }

    func layout(width: CGFloat, height: CGFloat) {
        guard width > 0 else { return }
        let target: CGFloat = height < 430 ? 40 : 46
        if headerHeight.constant != target { headerHeight.constant = target }
        if available == width { return }
        available = width
        drawerOpen = false
        history.endEditing(true)
        position()
    }

    func setChat(_ value: Bool) {
        let effective = platform.usesEnhancedChatSurface && value
        guard effective != inChat else { return }
        inChat = effective
        if !effective { drawerOpen = false; history.reset() }
        if available > 0 { position() } else { updateButtons() }
    }

    func setDownloads(_ value: Bool) {
        badge = value
        updateButtons()
    }

    private func updateButtons() {
        let cfg = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        let wideHeader = available >= 560

        if platform.usesEnhancedChatSurface {
            let back = !inChat && canGoBack
            let more = pinned || !inChat
            leading.isHidden = pinned || (!inChat && !canGoBack)
            leading.setImage(
                UIImage(systemName: back ? "chevron.backward" : (device == .tablet ? "sidebar.left" : "line.3.horizontal"),
                        withConfiguration: cfg),
                for: .normal
            )
            leading.accessibilityLabel = back ? "返回" : "打开历史记录"
            forward.isHidden = true
            secondaryTrailing.isHidden = true
            trailing.setImage(
                UIImage(systemName: more ? (badge ? "ellipsis.circle.fill" : "ellipsis") : "square.and.pencil",
                        withConfiguration: cfg),
                for: .normal
            )
            trailing.accessibilityLabel = more ? "账户与设置" : "新对话"
            return
        }

        // Web-app & Antigravity Mobile adaptive bar:
        // - iPhone narrow width keeps only essential controls so the title fits cleanly.
        // - iPad / landscape wide width exposes forward navigation and desktop-mode toggle directly.
        leading.isHidden = false
        if canGoBack {
            leading.setImage(UIImage(systemName: "chevron.backward", withConfiguration: cfg), for: .normal)
            leading.accessibilityLabel = "返回上一页"
        } else {
            leading.setImage(UIImage(systemName: "house", withConfiguration: cfg), for: .normal)
            leading.accessibilityLabel = "返回 \(platform.shortTitle) 首页"
        }

        forward.isHidden = !(wideHeader && canGoForward)
        forward.setImage(UIImage(systemName: "chevron.forward", withConfiguration: cfg), for: .normal)
        forward.accessibilityLabel = "前进"

        if wideHeader {
            secondaryTrailing.isHidden = false
            secondaryTrailing.setImage(
                UIImage(systemName: prefersDesktopMode ? "iphone" : "desktopcomputer", withConfiguration: cfg),
                for: .normal
            )
            secondaryTrailing.accessibilityLabel = prefersDesktopMode ? "切换移动版" : "切换桌面版"
        } else {
            secondaryTrailing.isHidden = true
        }

        trailing.setImage(
            UIImage(systemName: badge ? "ellipsis.circle.fill" : "ellipsis", withConfiguration: cfg),
            for: .normal
        )
        trailing.accessibilityLabel = "应用与设置"
    }

    private func position() {
        pinned = platform.usesEnhancedChatSurface && device.canPin(width: available) && wantsPinned && inChat
        if pinned { drawerOpen = false }
        let width = device.sidebarWidth(available)
        inset.constant = pinned ? width : 0
        drawerWidth.constant = width
        drawerLeft.constant = showsHistory ? 0 : -width
        history.isHidden = !showsHistory
        history.accessibilityViewIsModal = drawerOpen
        shade.isHidden = !drawerOpen
        if !showsHistory { history.endEditing(true) }
        updateButtons()
    }

    @objc private func openEdge(_ edge: UIScreenEdgePanGestureRecognizer) {
        if edge.state == .ended && !showsHistory && inChat && edge.translation(in: edge.view).x > 36 {
            toggle()
        }
    }

    @objc private func backEdgeSwipe(_ edge: UIScreenEdgePanGestureRecognizer) {
        if edge.state == .ended && canGoBack && edge.translation(in: edge.view).x > 44 {
            onBack?()
        }
    }

    func closeDrawer() {
        guard drawerOpen else { return }
        drawerOpen = false
        position()
    }

    func toggle() {
        guard available > 0 else { return }
        if !platform.usesEnhancedChatSurface || !inChat { history.settings?(); return }
        header.superview?.endEditing(true)
        if device.canPin(width: available) {
            wantsPinned.toggle()
        } else {
            drawerOpen.toggle()
        }
        position()
        if showsHistory {
            history.refresh?()
            if !UIAccessibility.isReduceMotionEnabled {
                history.transform = CGAffineTransform(translationX: -34, y: 0)
                history.alpha = 0
                UIView.animate(withDuration: 0.2) {
                    self.history.transform = .identity
                    self.history.alpha = 1
                }
            }
        }
        UIAccessibility.post(notification: .layoutChanged, argument: showsHistory ? history.search as UIView : leading)
    }
}
