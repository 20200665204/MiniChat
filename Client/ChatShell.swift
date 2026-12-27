// SPDX-License-Identifier: GPL-3.0
import UIKit

@MainActor
final class ChatShell: NSObject {
    let history: HistorySidebar
    private let device: ChatDevice
    private let platform: ChatPlatform
    private let column = UILayoutGuide()
    private let header = UIView()
    private let shade = UIControl()
    private let picker = UIButton(type: .system)
    private let leading = UIButton(type: .system)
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
    var canGoBack = false { didSet { updateButtons() } }
    var drawerVisible: Bool { drawerOpen }
    var showsHistory: Bool { pinned || drawerOpen }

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
        var title = UIButton.Configuration.plain()
        title.title = platform.title
        title.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { input in
            var output = input
            output.font = .systemFont(ofSize: 18, weight: .semibold)
            return output
        }
        title.image = UIImage(systemName: "chevron.down", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
        title.imagePlacement = .trailing
        title.imagePadding = 6
        title.baseForegroundColor = .label
        picker.configuration = title
        picker.accessibilityLabel = "\(platform.title)，切换对话平台"
        picker.menu = UIMenu(children: ChatPlatform.allCases.map { [weak self] option in
            UIAction(title: option.title, image: Self.mark(option),
                     state: self?.platform == option ? .on : .off) { [weak self] _ in
                guard let self, option != self.platform else { return }
                UISelectionFeedbackGenerator().selectionChanged()
                self.onSwitch?(option)
            }
        })
        picker.showsMenuAsPrimaryAction = true
        for control in [picker, leading, trailing] {
            control.translatesAutoresizingMaskIntoConstraints = false
            control.tintColor = .label
            header.addSubview(control)
            control.heightAnchor.constraint(equalTo: header.heightAnchor).isActive = true
            control.centerYAnchor.constraint(equalTo: header.centerYAnchor).isActive = true
        }
        leading.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if !self.inChat && self.canGoBack { self.onBack?() } else { self.toggle() }
        }, for: .touchUpInside)
        trailing.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            if self.pinned || !self.inChat { self.history.settings?() } else { self.history.newChat?() }
        }, for: .touchUpInside)
        history.toggle = { [weak self] in self?.toggle() }
        shade.backgroundColor = UIColor.black.withAlphaComponent(0.25)
        shade.accessibilityLabel = "关闭侧栏"
        shade.addAction(UIAction { [weak self] _ in self?.closeDrawer() }, for: .touchUpInside)
        let edge = UIScreenEdgePanGestureRecognizer(target: self, action: #selector(openEdge(_:)))
        edge.edges = .left
        view.addGestureRecognizer(edge)
        inset = column.leadingAnchor.constraint(equalTo: safe.leadingAnchor)
        drawerLeft = history.leadingAnchor.constraint(equalTo: safe.leadingAnchor)
        drawerWidth = history.widthAnchor.constraint(equalToConstant: 288)
        headerHeight = header.heightAnchor.constraint(equalToConstant: 46)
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
            leading.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 6),
            leading.widthAnchor.constraint(equalToConstant: 44),
            trailing.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -6),
            trailing.widthAnchor.constraint(equalToConstant: 44),
            picker.centerXAnchor.constraint(equalTo: header.centerXAnchor),
            picker.widthAnchor.constraint(lessThanOrEqualTo: header.widthAnchor, constant: -104)
        ])
        device.constrain(page, inside: column, header: header, keyboard: view.keyboardLayoutGuide)
        history.isHidden = true
        shade.isHidden = true
        updateButtons()
    }

    // Simple, local monochrome knot and four-colour sparkle for the switcher.
    private static func mark(_ option: ChatPlatform) -> UIImage {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 26, height: 26)).image { ctx in
            let c = ctx.cgContext
            c.translateBy(x: 13, y: 13)
            if option == .chatGPT {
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
            } else {
                c.move(to: CGPoint(x: 0, y: -12))
                for _ in 0..<4 {
                    c.addQuadCurve(to: CGPoint(x: 12, y: 0), control: CGPoint(x: 1.7, y: -1.7))
                    c.rotate(by: .pi / 2)
                }
                c.clip()
                let colors = [UIColor.systemRed, .systemYellow, .systemGreen, .systemBlue].map(\.cgColor)
                if let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0,0.3,0.48,0.78]) {
                    c.drawLinearGradient(g, start: CGPoint(x: -6,y: -10), end: CGPoint(x: 6,y: 8),
                                         options: [.drawsBeforeStartLocation,.drawsAfterEndLocation])
                }
            }
        }
        return image.withRenderingMode(option == .chatGPT ? .alwaysTemplate : .alwaysOriginal)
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
        guard value != inChat else { return }
        inChat = value
        if !value { drawerOpen = false; history.reset() }
        if available > 0 { position() } else { updateButtons() }
    }

    func setDownloads(_ value: Bool) {
        badge = value
        updateButtons()
    }

    private func updateButtons() {
        let back = !inChat && canGoBack
        let more = pinned || !inChat
        let cfg = UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)
        leading.isHidden = pinned || (!inChat && !canGoBack)
        leading.setImage(UIImage(systemName: back ? "chevron.backward" : (device == .tablet ? "sidebar.left" : "line.3.horizontal"), withConfiguration: cfg), for: .normal)
        leading.accessibilityLabel = back ? "返回" : "打开历史记录"
        trailing.setImage(UIImage(systemName: more ? (badge ? "ellipsis.circle.fill" : "ellipsis") : "square.and.pencil", withConfiguration: cfg), for: .normal)
        trailing.accessibilityLabel = more ? "账户与设置" : "新对话"
    }

    private func position() {
        pinned = device.canPin(width: available) && wantsPinned && inChat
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

    func closeDrawer() {
        guard drawerOpen else { return }
        drawerOpen = false
        position()
    }

    func toggle() {
        guard available > 0 else { return }
        if !inChat { history.settings?(); return }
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
