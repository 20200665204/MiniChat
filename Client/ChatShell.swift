// SPDX-License-Identifier: GPL-3.0
import UIKit

// 统一渲染并缓存 5 个内置应用图标，供顶栏菜单、悬浮胶囊、iPad App Rail 与设置页共用
@MainActor
enum ChatPlatformIcon {
    private static var cache: [String: UIImage] = [:]

    static func image(for option: ChatPlatform, size: CGFloat = 24) -> UIImage {
        let key = "\(option.rawValue)@\(Int((size * 10).rounded()))"
        if let cached = cache[key] {
            return cached
        }
        let rendered: UIImage
        switch option {
        case .chatGPT:
            let scale = size / 26
            let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { ctx in
                let c = ctx.cgContext
                c.translateBy(x: size / 2, y: size / 2)
                c.scaleBy(x: scale, y: scale)
                c.setStrokeColor(UIColor.black.cgColor)
                c.setLineWidth(1.7)
                c.setLineJoin(.round)
                for _ in 0..<6 {
                    c.move(to: CGPoint(x: -3.3, y: 1.9))
                    c.addLine(to: CGPoint(x: -3.3, y: -6))
                    c.addCurve(
                        to: CGPoint(x: 6.9, y: -8.1),
                        control1: CGPoint(x: -3.3, y: -12.2),
                        control2: CGPoint(x: 4.4, y: -13.2)
                    )
                    c.strokePath()
                    c.rotate(by: .pi / 3)
                }
            }
            rendered = image.withRenderingMode(.alwaysTemplate)
        case .gemini:
            let scale = size / 26
            let image = UIGraphicsImageRenderer(size: CGSize(width: size, height: size)).image { ctx in
                let c = ctx.cgContext
                c.translateBy(x: size / 2, y: size / 2)
                c.scaleBy(x: scale, y: scale)
                c.move(to: CGPoint(x: 0, y: -12))
                for _ in 0..<4 {
                    c.addQuadCurve(to: CGPoint(x: 12, y: 0), control: CGPoint(x: 1.7, y: -1.7))
                    c.rotate(by: .pi / 2)
                }
                c.clip()
                let colors = [UIColor.systemRed, .systemYellow, .systemGreen, .systemBlue].map(\.cgColor)
                if let g = CGGradient(
                    colorsSpace: CGColorSpaceCreateDeviceRGB(),
                    colors: colors as CFArray,
                    locations: [0, 0.3, 0.48, 0.78]
                ) {
                    c.drawLinearGradient(
                        g,
                        start: CGPoint(x: -6, y: -10),
                        end: CGPoint(x: 6, y: 8),
                        options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]
                    )
                }
            }
            rendered = image.withRenderingMode(.alwaysOriginal)
        case .antigravity:
            let cfg = UIImage.SymbolConfiguration(pointSize: size * 0.72, weight: .medium)
            rendered = UIImage(systemName: "sparkles.rectangle.stack", withConfiguration: cfg)
                ?? UIImage(systemName: "terminal", withConfiguration: cfg)
                ?? UIImage()
        case .googleDrive:
            let cfg = UIImage.SymbolConfiguration(pointSize: size * 0.72, weight: .medium)
            rendered = UIImage(systemName: "externaldrive.badge.icloud", withConfiguration: cfg)
                ?? UIImage(systemName: "folder", withConfiguration: cfg)
                ?? UIImage()
        case .googlePhotos:
            let cfg = UIImage.SymbolConfiguration(pointSize: size * 0.72, weight: .medium)
            rendered = UIImage(systemName: "photo.on.rectangle.angled", withConfiguration: cfg)
                ?? UIImage(systemName: "photo", withConfiguration: cfg)
                ?? UIImage()
        }
        cache[key] = rendered
        return rendered
    }
}

// 顶栏裁切容器：将上滑隐藏的顶栏裁在状态栏安全区下方，且隐藏区域透明穿透触摸给网页
@MainActor
private final class PassthroughClipView: UIView {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        guard !isHidden, alpha > 0.02, self.point(inside: point, with: event) else { return nil }
        for subview in subviews.reversed() {
            guard !subview.isHidden, subview.isUserInteractionEnabled, subview.alpha > 0.05 else { continue }
            let converted = convert(point, to: subview)
            if let hit = subview.hitTest(converted, with: event) {
                return hit
            }
        }
        return nil
    }
}

@MainActor
private final class ShellDisplayLinkProxy: NSObject {
    var onTick: ((CADisplayLink) -> Void)?
    @objc func tick(_ link: CADisplayLink) {
        onTick?(link)
    }
}

// 沉浸折叠态的贴边半透明迷你悬浮胶囊：轻点展开顶栏、长按切应用、拖动贴边吸附
@MainActor
private final class FloatingCapsuleView: UIView, UIContextMenuInteractionDelegate {
    static let capsuleSize = CGSize(width: 60, height: 30)

    private let blurView = UIVisualEffectView(effect: UIBlurEffect(style: .systemChromeMaterial))
    private let iconView = UIImageView()
    private let statusDot = UIView()
    private let chevronView = UIImageView()

    var onTapExpand: (() -> Void)?
    var onDragStateChanged: ((UIPanGestureRecognizer) -> Void)?
    var menuProvider: (() -> UIMenu)?

    init(platform: ChatPlatform) {
        super.init(frame: CGRect(origin: .zero, size: Self.capsuleSize))
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .clear
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.16
        layer.shadowRadius = 8
        layer.shadowOffset = CGSize(width: 0, height: 2)
        layer.shadowPath = UIBezierPath(
            roundedRect: CGRect(origin: .zero, size: Self.capsuleSize),
            cornerRadius: Self.capsuleSize.height / 2
        ).cgPath

        blurView.translatesAutoresizingMaskIntoConstraints = false
        blurView.layer.cornerRadius = Self.capsuleSize.height / 2
        blurView.layer.masksToBounds = true
        blurView.layer.borderWidth = 0.5
        blurView.layer.borderColor = UIColor.separator.withAlphaComponent(0.55).cgColor
        addSubview(blurView)

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.contentMode = .scaleAspectFit
        iconView.image = ChatPlatformIcon.image(for: platform, size: 17)
        iconView.tintColor = .label

        statusDot.translatesAutoresizingMaskIntoConstraints = false
        statusDot.layer.cornerRadius = 2.5
        statusDot.isHidden = true

        chevronView.translatesAutoresizingMaskIntoConstraints = false
        chevronView.contentMode = .scaleAspectFit
        chevronView.image = UIImage(
            systemName: "chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 10, weight: .bold)
        )
        chevronView.tintColor = .secondaryLabel

        let stack = UIStackView(arrangedSubviews: [iconView, statusDot, chevronView])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 4
        stack.translatesAutoresizingMaskIntoConstraints = false
        blurView.contentView.addSubview(stack)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: Self.capsuleSize.width),
            heightAnchor.constraint(equalToConstant: Self.capsuleSize.height),
            blurView.topAnchor.constraint(equalTo: topAnchor),
            blurView.bottomAnchor.constraint(equalTo: bottomAnchor),
            blurView.leadingAnchor.constraint(equalTo: leadingAnchor),
            blurView.trailingAnchor.constraint(equalTo: trailingAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 17),
            iconView.heightAnchor.constraint(equalToConstant: 17),
            statusDot.widthAnchor.constraint(equalToConstant: 5),
            statusDot.heightAnchor.constraint(equalToConstant: 5),
            stack.centerXAnchor.constraint(equalTo: blurView.contentView.centerXAnchor),
            stack.centerYAnchor.constraint(equalTo: blurView.contentView.centerYAnchor),
        ])

        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap))
        addGestureRecognizer(tap)

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        addGestureRecognizer(pan)
        tap.require(toFail: pan)

        let contextMenu = UIContextMenuInteraction(delegate: self)
        addInteraction(contextMenu)

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = "\(platform.title) 悬浮控制胶囊"
        accessibilityHint = "轻点展开顶栏，长按切换应用，拖动贴边吸附，快速向内轻拂秒切上一个热驻留应用"
        alpha = 0.86
    }

    required init?(coder: NSCoder) { fatalError("Programmatic only") }

    func updateIndicator(hasDownloads: Bool, hasOtherHotApps: Bool) {
        if hasDownloads {
            statusDot.backgroundColor = .systemBlue
            statusDot.isHidden = false
        } else if hasOtherHotApps {
            statusDot.backgroundColor = .systemGreen
            statusDot.isHidden = false
        } else {
            statusDot.isHidden = true
        }
    }

    func updateBorderForTraitChange() {
        blurView.layer.borderColor = UIColor.separator.withAlphaComponent(0.55).cgColor
    }

    @objc private func handleTap() {
        MiniHaptics.light()
        onTapExpand?()
    }

    @objc private func handlePan(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began:
            UIView.animate(withDuration: 0.14) {
                self.alpha = 1
                self.transform = CGAffineTransform(scaleX: 1.06, y: 1.06)
            }
        case .ended, .cancelled, .failed:
            UIView.animate(withDuration: 0.2) {
                self.alpha = 0.86
                self.transform = .identity
            }
        default:
            break
        }
        onDragStateChanged?(recognizer)
    }

    func contextMenuInteraction(
        _ interaction: UIContextMenuInteraction,
        configurationForMenuAtLocation location: CGPoint
    ) -> UIContextMenuConfiguration? {
        UIContextMenuConfiguration(identifier: nil, previewProvider: nil) { [weak self] _ in
            self?.menuProvider?()
        }
    }
}

@MainActor
final class ChatShell: NSObject {
    let history: HistorySidebar
    private let device: ChatDevice
    private let platform: ChatPlatform
    private let column = UILayoutGuide()
    private let topBackdrop = UIView()
    private let headerClipView = PassthroughClipView()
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
    private let capsule: FloatingCapsuleView

    private weak var hostView: UIView?
    private var inset: NSLayoutConstraint!
    private var drawerLeft: NSLayoutConstraint!
    private var drawerWidth: NSLayoutConstraint!
    private var headerHeight: NSLayoutConstraint!
    private var capsuleCenterX: NSLayoutConstraint!
    private var capsuleCenterY: NSLayoutConstraint!

    private var pinned = false
    private var drawerOpen = false
    private var wantsPinned = true
    private var available: CGFloat = 0
    private var availableHeight: CGFloat = 0
    private var inChat = false
    private var badge = false
    private var isHeaderCollapsed = false
    private var isRailOccupyingChrome = false
    private var canShowTabletAppRail = false
    private var isDraggingCapsule = false
    private var capsuleDragStartCenter: CGPoint = .zero
    private var capsuleAnchor: MiniCapsuleAnchor
    private var adaptivePageColor: UIColor?
    private var sampledHeaderColor: UIColor?
    private var activeTone: MiniHeaderTone?

    // 120Hz 动态顶栏连续偏移与弹簧动画状态
    private var toolbarHiddenOffset: CGFloat = 0
    private var toolbarAnimLink: CADisplayLink?
    private let toolbarAnimProxy = ShellDisplayLinkProxy()
    private var toolbarAnimStartOffset: CGFloat = 0
    private var toolbarAnimTargetOffset: CGFloat = 0
    private var toolbarAnimStartTime: CFTimeInterval = 0
    private var toolbarAnimDuration: CFTimeInterval = 0.22

    var onSwitch: ((ChatPlatform) -> Void)?
    var onSwipeSwitchHot: ((Int) -> Bool)?
    var onQuickSwitchPreviousHot: (() -> Bool)?
    var onWillPresentSwitcher: (() -> Void)?
    var onDynamicToolbarMetricsChanged: ((_ maxHeight: CGFloat, _ hiddenOffset: CGFloat, _ isAnimating: Bool) -> Void)?
    var onToneChanged: ((MiniHeaderTone?) -> Void)?
    var onBack: (() -> Void)?
    var onForward: (() -> Void)?
    var onHome: (() -> Void)?
    var onReload: (() -> Void)?
    var onToggleDesktopMode: (() -> Void)?
    var onToggleOriginalSite: (() -> Void)?
    var onChangePageZoom: ((Int) -> Void)?
    var onOpenDownloads: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onScanAntigravityQR: (() -> Void)?
    var onPasteAntigravityLink: (() -> Void)?
    var onToggleAppRail: ((Bool) -> Void)?
    var onStatusBarStyleChanged: (() -> Void)?
    var onHeaderCollapsedChanged: ((Bool) -> Void)?
    var onHistoryVisibilityChanged: (() -> Void)?

    var canGoBack = false { didSet { updateButtons() } }
    var canGoForward = false { didSet { updateButtons() } }
    var prefersDesktopMode = false { didSet { updateButtons() } }
    var isOriginalSite = false { didSet { updateButtons() } }
    var pageZoomLevel = MiniPageZoom.defaultLevel
    var hotPlatforms: [ChatPlatform] = [] {
        didSet {
            guard hotPlatforms != oldValue else { return }
            updateCapsuleIndicators()
        }
    }

    var drawerVisible: Bool { drawerOpen }
    var showsHistory: Bool { platform.usesEnhancedChatSurface && (pinned || drawerOpen) }
    var isInChatSurface: Bool { inChat }
    var isCollapsed: Bool { isHeaderCollapsed }
    var currentExpandedHeaderHeight: CGFloat {
        if isRailOccupyingChrome { return 0 }
        return (availableHeight > 0 && availableHeight < 430)
            ? ChatDevice.compactHeaderHeight
            : ChatDevice.standardHeaderHeight
    }
    var currentHiddenOffset: CGFloat { toolbarHiddenOffset }
    var visibleHeaderHeight: CGFloat { max(0, currentExpandedHeaderHeight - toolbarHiddenOffset) }
    var isHeaderVisuallyHidden: Bool { isRailOccupyingChrome || isHeaderCollapsed }
    var settingsAnchorView: UIView { isHeaderVisuallyHidden ? capsule : trailing }
    var preferredStatusBarStyle: UIStatusBarStyle {
        switch activeTone {
        case .lightBackground: return .darkContent
        case .darkBackground: return .lightContent
        case nil: return .default
        }
    }

    init(platform: ChatPlatform, device: ChatDevice) {
        self.platform = platform
        self.device = device
        self.history = HistorySidebar(platform: platform)
        self.capsule = FloatingCapsuleView(platform: platform)
        self.isHeaderCollapsed = MiniChromePreferences.defaultCollapsed(for: platform)
        self.toolbarHiddenOffset = self.isHeaderCollapsed ? ChatDevice.standardHeaderHeight : 0
        self.capsuleAnchor = MiniChromePreferences.capsuleAnchor()
        super.init()
        toolbarAnimProxy.onTick = { [weak self] link in
            self?.stepToolbarAnimation(link)
        }
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleKeyboardFrameChange),
            name: UIResponder.keyboardWillChangeFrameNotification,
            object: nil
        )
    }

    deinit {
        toolbarAnimLink?.invalidate()
        NotificationCenter.default.removeObserver(self)
    }

    func install(in view: UIView, page: UIView) {
        hostView = view
        let safe = view.safeAreaLayoutGuide
        view.addLayoutGuide(column)

        topBackdrop.translatesAutoresizingMaskIntoConstraints = false
        topBackdrop.isUserInteractionEnabled = false
        topBackdrop.backgroundColor = .systemBackground
        view.addSubview(topBackdrop)

        headerClipView.translatesAutoresizingMaskIntoConstraints = false
        headerClipView.clipsToBounds = true
        headerClipView.backgroundColor = .clear

        header.translatesAutoresizingMaskIntoConstraints = false
        header.clipsToBounds = true
        header.backgroundColor = .systemBackground
        headerClipView.addSubview(header)

        for child in [headerClipView, capsule, shade, history] {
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
        title.image = UIImage(
            systemName: "chevron.down",
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        )
        title.imagePlacement = .trailing
        title.imagePadding = 5
        title.contentInsets = NSDirectionalEdgeInsets(top: 0, leading: 6, bottom: 0, trailing: 6)
        title.baseForegroundColor = .label
        picker.configuration = title
        picker.accessibilityLabel = "\(platform.title)，切换应用"
        picker.accessibilityHint = "轻点切换应用，左右轻扫在热驻留应用间秒切"
        picker.menu = UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] completion in
                guard let self else { completion([]); return }
                completion(self.buildSwitcherSections())
            }
        ])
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

        trailing.menu = UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] completion in
                guard let self else { completion([]); return }
                completion(self.buildQuickActionSections())
            }
        ])
        trailing.showsMenuAsPrimaryAction = true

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
            guard let self else { return }
            if self.platform.usesEnhancedChatSurface {
                self.history.newChat?()
            } else {
                self.onToggleDesktopMode?()
            }
        }, for: .touchUpInside)

        // 顶栏左右轻扫：在热驻留应用间秒切
        let swipeLeft = UISwipeGestureRecognizer(target: self, action: #selector(handleHeaderSwipe(_:)))
        swipeLeft.direction = .left
        let swipeRight = UISwipeGestureRecognizer(target: self, action: #selector(handleHeaderSwipe(_:)))
        swipeRight.direction = .right
        header.addGestureRecognizer(swipeLeft)
        header.addGestureRecognizer(swipeRight)

        // 悬浮胶囊：轻点展开、长按切换应用、拖拽贴边吸附
        capsule.onTapExpand = { [weak self] in
            let shouldPersist = !MiniChromePreferences.autoCollapseOnScroll()
            self?.setHeaderCollapsed(false, animated: true, persist: shouldPersist)
        }
        capsule.onDragStateChanged = { [weak self] recognizer in
            self?.handleCapsulePan(recognizer)
        }
        capsule.menuProvider = { [weak self] in
            self?.buildCapsuleContextMenu() ?? UIMenu()
        }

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
        headerHeight = headerClipView.heightAnchor.constraint(equalToConstant: currentExpandedHeaderHeight)
        capsuleCenterX = capsule.centerXAnchor.constraint(equalTo: view.leadingAnchor, constant: 60)
        capsuleCenterY = capsule.centerYAnchor.constraint(equalTo: view.topAnchor, constant: 60)

        let centerPicker = picker.centerXAnchor.constraint(equalTo: header.centerXAnchor)
        centerPicker.priority = .defaultHigh
        let historyRest = history.bottomAnchor.constraint(equalTo: safe.bottomAnchor)
        historyRest.priority = .defaultHigh

        NSLayoutConstraint.activate([
            inset, drawerLeft, drawerWidth, headerHeight,
            capsuleCenterX, capsuleCenterY,
            column.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            column.topAnchor.constraint(equalTo: safe.topAnchor),
            column.bottomAnchor.constraint(equalTo: safe.bottomAnchor),

            topBackdrop.topAnchor.constraint(equalTo: view.topAnchor),
            topBackdrop.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            topBackdrop.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            topBackdrop.bottomAnchor.constraint(equalTo: safe.topAnchor),

            header.topAnchor.constraint(equalTo: headerClipView.topAnchor),
            header.bottomAnchor.constraint(equalTo: headerClipView.bottomAnchor),
            header.leadingAnchor.constraint(equalTo: headerClipView.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: headerClipView.trailingAnchor),

            history.topAnchor.constraint(equalTo: safe.topAnchor),
            history.bottomAnchor.constraint(lessThanOrEqualTo: safe.bottomAnchor),
            history.bottomAnchor.constraint(lessThanOrEqualTo: view.keyboardLayoutGuide.topAnchor),
            historyRest,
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
            header: headerClipView,
            keyboard: view.keyboardLayoutGuide,
            constrainPhoneWidth: platform.constrainsPhoneWidth,
            overlayHeader: true
        )
        history.isHidden = true
        shade.isHidden = true
        applyToolbarOffset(toolbarHiddenOffset, isAnimating: false, notifyDelegate: true)
        updateCapsuleIndicators()
        updateButtons()
    }

    // MARK: - 菜单构建（顶栏切换器、胶囊长按、高频 UIMenu 与 iPad App Rail 共用）

    private func buildSwitcherSections() -> [UIMenuElement] {
        onWillPresentSwitcher?()
        return MiniAppGroup.allCases.map { group in
            let actions = ChatPlatform.allCases
                .filter { $0.group == group }
                .map { option -> UIAction in
                    let isCurrent = option == platform
                    let isHot = hotPlatforms.contains(option)
                    let subtitle: String?
                    if isCurrent {
                        subtitle = "当前运行中"
                    } else if isHot {
                        subtitle = "后台热驻留 · 秒切"
                    } else {
                        subtitle = nil
                    }
                    return UIAction(
                        title: option.title,
                        subtitle: subtitle,
                        image: ChatPlatformIcon.image(for: option, size: 22),
                        state: isCurrent ? .on : .off
                    ) { [weak self] _ in
                        guard let self, option != self.platform else { return }
                        MiniHaptics.selection()
                        self.onSwitch?(option)
                    }
                }
            return UIMenu(title: group.rawValue, options: .displayInline, children: actions)
        }
    }

    private func buildCapsuleContextMenu() -> UIMenu {
        var children: [UIMenuElement] = []
        if let previous = hotPlatforms.first(where: { $0 != platform }) {
            children.append(UIMenu(options: .displayInline, children: [
                UIAction(
                    title: "瞬切回 \(previous.shortTitle)",
                    subtitle: "后台热驻留 · 零重载",
                    image: UIImage(systemName: "arrow.uturn.backward.circle.fill")
                ) { [weak self] _ in
                    MiniHaptics.light()
                    self?.onSwitch?(previous)
                }
            ]))
        }
        children.append(contentsOf: buildSwitcherSections())
        let chromeActions: [UIMenuElement] = [
            UIAction(
                title: "展开顶栏",
                image: UIImage(systemName: "rectangle.expand.vertical")
            ) { [weak self] _ in
                self?.setHeaderCollapsed(false, animated: true, persist: true)
            },
            UIAction(
                title: "设置…",
                image: UIImage(systemName: "gearshape")
            ) { [weak self] _ in
                self?.onOpenSettings?()
            }
        ]
        children.append(UIMenu(options: .displayInline, children: chromeActions))
        return UIMenu(title: "切换应用", children: children)
    }

    func buildQuickActionsMenu() -> UIMenu {
        UIMenu(children: buildQuickActionSections())
    }

    private func buildQuickActionSections() -> [UIMenuElement] {
        var sections: [UIMenuElement] = []

        // 组 1：沉浸模式、视图与缩放
        var viewActions: [UIMenuElement] = []
        if !isRailOccupyingChrome {
            let collapseTitle = isHeaderCollapsed ? "展开顶栏" : "收起顶栏（沉浸）"
            let collapseIcon = isHeaderCollapsed ? "rectangle.expand.vertical" : "rectangle.compress.vertical"
            viewActions.append(UIAction(
                title: collapseTitle,
                image: UIImage(systemName: collapseIcon)
            ) { [weak self] _ in
                guard let self else { return }
                self.setHeaderCollapsed(!self.isHeaderCollapsed, animated: true, persist: true)
            })
        }
        if canShowTabletAppRail && !isRailOccupyingChrome {
            viewActions.append(UIAction(
                title: "显示左侧应用栏",
                subtitle: "54pt 侧栏并释放顶栏高度",
                image: UIImage(systemName: "sidebar.leading")
            ) { [weak self] _ in
                self?.onToggleAppRail?(true)
            })
        }
        if platform.usesEnhancedChatSurface && inChat {
            viewActions.append(UIAction(
                title: isOriginalSite ? "恢复 MiniChat 界面" : "网站原貌与模型选择",
                image: UIImage(systemName: isOriginalSite ? "sparkles" : "globe")
            ) { [weak self] _ in
                self?.onToggleOriginalSite?()
            })
        } else if !platform.usesEnhancedChatSurface {
            let desktopSubtitle = (platform == .googleDrive && !prefersDesktopMode)
                ? "启用新建、上传文件夹与完整菜单"
                : nil
            viewActions.append(UIAction(
                title: prefersDesktopMode ? "切换移动版视图" : "切换桌面版视图",
                subtitle: desktopSubtitle,
                image: UIImage(systemName: prefersDesktopMode ? "iphone" : "desktopcomputer")
            ) { [weak self] _ in
                self?.onToggleDesktopMode?()
            })
        }
        viewActions.append(buildQuickZoomSubmenu())
        sections.append(UIMenu(options: .displayInline, children: viewActions))

        // 组 2：页面高频操作
        var navActions: [UIMenuElement] = []
        if platform.usesEnhancedChatSurface {
            navActions.append(UIAction(
                title: "新对话",
                image: UIImage(systemName: "square.and.pencil")
            ) { [weak self] _ in
                self?.history.newChat?()
            })
        } else {
            navActions.append(UIAction(
                title: platform == .antigravity ? "返回控制台首页" : "返回首页",
                image: UIImage(systemName: "house")
            ) { [weak self] _ in
                self?.onHome?()
            })
        }
        if !platform.usesEnhancedChatSurface && canGoForward && (isRailOccupyingChrome || available < 560) {
            navActions.append(UIAction(
                title: "前进下一页",
                image: UIImage(systemName: "chevron.forward")
            ) { [weak self] _ in
                self?.onForward?()
            })
        }
        navActions.append(UIAction(
            title: "刷新当前页面",
            image: UIImage(systemName: "arrow.clockwise")
        ) { [weak self] _ in
            self?.onReload?()
        })
        if platform == .antigravity {
            navActions.append(UIAction(
                title: "扫码接管对话 / 配对",
                image: UIImage(systemName: "qrcode.viewfinder")
            ) { [weak self] _ in
                self?.onScanAntigravityQR?()
            })
            navActions.append(UIAction(
                title: "粘贴远程链接（/r/）",
                image: UIImage(systemName: "link")
            ) { [weak self] _ in
                self?.onPasteAntigravityLink?()
            })
        }
        sections.append(UIMenu(options: .displayInline, children: navActions))

        // 组 3：下载与原生分组设置页
        let utilityActions: [UIMenuElement] = [
            UIAction(
                title: "查看下载",
                subtitle: badge ? "有进行中或未查看文件" : nil,
                image: UIImage(systemName: badge ? "arrow.down.circle.fill" : "arrow.down.circle")
            ) { [weak self] _ in
                self?.onOpenDownloads?()
            },
            UIAction(
                title: "设置…",
                image: UIImage(systemName: "gearshape")
            ) { [weak self] _ in
                self?.onOpenSettings?()
            }
        ]
        sections.append(UIMenu(options: .displayInline, children: utilityActions))

        return sections
    }

    private func buildQuickZoomSubmenu() -> UIMenu {
        let zoomActions = MiniPageZoom.quickLevels.map { level in
            UIAction(
                title: MiniPageZoom.displayText(for: level),
                state: pageZoomLevel == level ? .on : .off
            ) { [weak self] _ in
                self?.onChangePageZoom?(level)
            }
        }
        return UIMenu(
            title: "网页缩放（\(MiniPageZoom.displayText(for: pageZoomLevel))）",
            image: UIImage(systemName: "textformat.size"),
            children: zoomActions
        )
    }

    // MARK: - 120Hz 动态顶栏、悬浮胶囊与 App Rail 协同

    func setHeaderCollapsed(_ collapsed: Bool, animated: Bool, persist: Bool) {
        if persist {
            MiniChromePreferences.setDefaultCollapsed(collapsed, for: platform)
        }
        let maxHeight = currentExpandedHeaderHeight
        let targetOffset: CGFloat = (collapsed && !isRailOccupyingChrome) ? maxHeight : 0
        let stateChanged = isHeaderCollapsed != collapsed
        isHeaderCollapsed = collapsed
        if abs(targetOffset - toolbarHiddenOffset) > 0.25 {
            if animated && !UIAccessibility.isReduceMotionEnabled {
                startToolbarAnimation(to: targetOffset)
            } else {
                stopToolbarAnimation()
                applyToolbarOffset(targetOffset, isAnimating: false, notifyDelegate: true)
            }
        } else {
            stopToolbarAnimation()
            applyToolbarOffset(targetOffset, isAnimating: false, notifyDelegate: true)
        }
        if stateChanged {
            onHeaderCollapsedChanged?(collapsed)
        }
    }

    // 120Hz 滚动/跟手交互直接设置顶栏隐藏偏移（零 AutoLayout 重排）
    func applyInteractiveToolbarOffset(_ rawOffset: CGFloat) {
        guard !isRailOccupyingChrome else { return }
        stopToolbarAnimation()
        let maxHeight = currentExpandedHeaderHeight
        let clamped = min(max(rawOffset, 0), maxHeight)
        let nextCollapsed = maxHeight > 0 && clamped >= maxHeight - 0.5
        let changed = isHeaderCollapsed != nextCollapsed
        isHeaderCollapsed = nextCollapsed
        applyToolbarOffset(clamped, isAnimating: true, notifyDelegate: true)
        if changed {
            onHeaderCollapsedChanged?(nextCollapsed)
        }
    }

    func snapToolbar(collapsed: Bool, animated: Bool = true) {
        setHeaderCollapsed(collapsed, animated: animated, persist: false)
    }

    func resyncDynamicToolbarMetrics() {
        applyToolbarOffset(toolbarHiddenOffset, isAnimating: false, notifyDelegate: true)
    }

    func setAppRailState(occupyingChrome: Bool, canShowRail: Bool) {
        let changed = isRailOccupyingChrome != occupyingChrome || canShowTabletAppRail != canShowRail
        isRailOccupyingChrome = occupyingChrome
        canShowTabletAppRail = canShowRail
        guard changed else { return }
        stopToolbarAnimation()
        let maxHeight = currentExpandedHeaderHeight
        headerHeight.constant = maxHeight
        toolbarHiddenOffset = (isHeaderCollapsed && !occupyingChrome) ? maxHeight : 0
        applyToolbarOffset(toolbarHiddenOffset, isAnimating: false, notifyDelegate: true)
    }

    private func startToolbarAnimation(to target: CGFloat) {
        stopToolbarAnimation()
        toolbarAnimStartOffset = toolbarHiddenOffset
        toolbarAnimTargetOffset = target
        toolbarAnimStartTime = CACurrentMediaTime()
        let distance = abs(target - toolbarHiddenOffset)
        toolbarAnimDuration = max(0.14, min(0.24, Double(distance / 220) + 0.12))

        let link = CADisplayLink(target: toolbarAnimProxy, selector: #selector(ShellDisplayLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        toolbarAnimLink = link
    }

    private func stopToolbarAnimation() {
        toolbarAnimLink?.invalidate()
        toolbarAnimLink = nil
    }

    private func stepToolbarAnimation(_ link: CADisplayLink) {
        let elapsed = link.timestamp - toolbarAnimStartTime
        let t = min(max(elapsed / toolbarAnimDuration, 0), 1)
        // Smooth cubic ease-out 120Hz interpolation
        let eased = 1 - pow(1 - t, 3)
        let current = toolbarAnimStartOffset + (toolbarAnimTargetOffset - toolbarAnimStartOffset) * CGFloat(eased)
        let finished = t >= 1
        applyToolbarOffset(finished ? toolbarAnimTargetOffset : current, isAnimating: !finished, notifyDelegate: true)
        if finished {
            stopToolbarAnimation()
        }
    }

    private func applyToolbarOffset(_ rawOffset: CGFloat, isAnimating: Bool, notifyDelegate: Bool) {
        let maxHeight = currentExpandedHeaderHeight
        if headerHeight.constant != maxHeight {
            headerHeight.constant = maxHeight
        }
        let clamped = isRailOccupyingChrome ? 0 : min(max(rawOffset, 0), maxHeight)
        toolbarHiddenOffset = clamped

        let progress = maxHeight > 0 ? clamped / maxHeight : 0
        let hideHeaderCompletely = isRailOccupyingChrome || progress >= 0.99
        headerClipView.isHidden = isRailOccupyingChrome
        header.transform = CGAffineTransform(translationX: 0, y: -clamped)
        header.alpha = isRailOccupyingChrome ? 0 : max(0, 1 - progress * 1.15)
        header.isUserInteractionEnabled = !isRailOccupyingChrome && progress < 0.82
        header.accessibilityElementsHidden = hideHeaderCompletely

        let showCapsule = !isRailOccupyingChrome && progress > 0.68
        if showCapsule {
            if capsule.isHidden {
                capsuleAnchor = MiniChromePreferences.capsuleAnchor()
                updateCapsulePosition(animated: false)
                capsule.isHidden = false
            }
            let capsuleProgress = min(max((progress - 0.68) / 0.32, 0), 1)
            capsule.alpha = 0.86 * capsuleProgress
            if !isDraggingCapsule {
                let scale = 0.90 + 0.10 * capsuleProgress
                capsule.transform = CGAffineTransform(scaleX: scale, y: scale)
            }
        } else {
            capsule.alpha = 0
            capsule.isHidden = true
            if !isDraggingCapsule {
                capsule.transform = .identity
            }
        }

        if notifyDelegate {
            onDynamicToolbarMetricsChanged?(maxHeight, clamped, isAnimating)
        }
    }

    private func effectiveCapsuleSafeBounds(in hostView: UIView) -> CGRect {
        var rect = hostView.bounds.inset(by: hostView.safeAreaInsets)
        let kbFrame = hostView.keyboardLayoutGuide.layoutFrame
        if kbFrame.height > hostView.safeAreaInsets.bottom + 12,
           kbFrame.minY > rect.minY + 72,
           kbFrame.minY < rect.maxY {
            rect.size.height = kbFrame.minY - rect.minY
        }
        return rect
    }

    @objc private func handleKeyboardFrameChange() {
        guard !capsule.isHidden, !isDraggingCapsule else { return }
        updateCapsulePosition(animated: true)
    }

    private func updateCapsulePosition(animated: Bool) {
        guard let hostView, !isDraggingCapsule else { return }
        let safeBounds = effectiveCapsuleSafeBounds(in: hostView)
        guard safeBounds.width > 0, safeBounds.height > 0 else { return }
        let target = MiniCapsuleSnapper.center(
            for: capsuleAnchor,
            in: safeBounds,
            capsuleSize: FloatingCapsuleView.capsuleSize
        )
        capsuleCenterX.constant = target.x
        capsuleCenterY.constant = target.y
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(
                withDuration: 0.34,
                delay: 0,
                usingSpringWithDamping: 0.78,
                initialSpringVelocity: 0.5,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                hostView.layoutIfNeeded()
            }
        }
    }

    private func handleCapsulePan(_ recognizer: UIPanGestureRecognizer) {
        guard let hostView else { return }
        let safeBounds = effectiveCapsuleSafeBounds(in: hostView)
        guard safeBounds.width > 0, safeBounds.height > 0 else { return }

        switch recognizer.state {
        case .began:
            isDraggingCapsule = true
            capsuleDragStartCenter = CGPoint(x: capsuleCenterX.constant, y: capsuleCenterY.constant)
        case .changed:
            let translation = recognizer.translation(in: hostView)
            let halfW = FloatingCapsuleView.capsuleSize.width / 2
            let halfH = FloatingCapsuleView.capsuleSize.height / 2
            let minX = safeBounds.minX + MiniCapsuleSnapper.edgeInset + halfW
            let maxX = max(minX, safeBounds.maxX - MiniCapsuleSnapper.edgeInset - halfW)
            let minY = safeBounds.minY + MiniCapsuleSnapper.topInset + halfH
            let maxY = max(minY, safeBounds.maxY - MiniCapsuleSnapper.bottomClearance - halfH)
            capsuleCenterX.constant = min(max(capsuleDragStartCenter.x + translation.x, minX), maxX)
            capsuleCenterY.constant = min(max(capsuleDragStartCenter.y + translation.y, minY), maxY)
        case .ended, .cancelled, .failed:
            isDraggingCapsule = false
            let translation = recognizer.translation(in: hostView)
            let velocity = recognizer.velocity(in: hostView)
            let isHorizontalFlick = abs(translation.x) >= 28 && abs(translation.x) <= 130
                && abs(translation.x) > abs(translation.y) * 1.4
                && abs(velocity.x) >= 520
            let flickedInward: Bool
            switch capsuleAnchor.edge {
            case .trailing: flickedInward = translation.x < 0 && velocity.x < 0
            case .leading: flickedInward = translation.x > 0 && velocity.x > 0
            case .top: flickedInward = true
            }

            if isHorizontalFlick && flickedInward {
                // 反向快速轻拂胶囊：不改停靠位置，直接秒切回上一个热驻留应用
                updateCapsulePosition(animated: true)
                if onQuickSwitchPreviousHot?() == true {
                    MiniHaptics.light()
                } else {
                    MiniHaptics.rigid()
                }
                return
            }

            let currentCenter = CGPoint(x: capsuleCenterX.constant, y: capsuleCenterY.constant)
            let snapped = MiniCapsuleSnapper.snap(
                center: currentCenter,
                in: safeBounds,
                capsuleSize: FloatingCapsuleView.capsuleSize
            )
            capsuleAnchor = snapped.anchor
            MiniChromePreferences.setCapsuleAnchor(snapped.anchor)
            updateCapsulePosition(animated: true)
            MiniHaptics.light()
        default:
            break
        }
    }

    private func updateCapsuleIndicators() {
        let hasOtherHot = hotPlatforms.contains(where: { $0 != platform })
        capsule.updateIndicator(hasDownloads: badge, hasOtherHotApps: hasOtherHot)
    }

    // MARK: - 网页底色自适应与状态栏色调

    func setPageBackgroundColor(_ color: UIColor?, animated: Bool = true) {
        adaptivePageColor = color
        applyAdaptiveChromeColors(animated: animated)
    }

    func setSampledHeaderColor(_ color: UIColor?, animated: Bool = true) {
        guard sampledHeaderColor != color else { return }
        sampledHeaderColor = color
        applyAdaptiveChromeColors(animated: animated)
    }

    func refreshAppearanceForTraitChange() {
        capsule.updateBorderForTraitChange()
        applyAdaptiveChromeColors(animated: false)
    }

    private func applyAdaptiveChromeColors(animated: Bool) {
        guard let hostView else { return }
        let traits = hostView.traitCollection
        let candidateColor = sampledHeaderColor ?? adaptivePageColor
        let usesExactTopSample = sampledHeaderColor != nil

        let resolvedBackground: UIColor
        let nextTone: MiniHeaderTone?
        let foreground: UIColor
        let dividerColor: UIColor

        if let candidateColor {
            let resolved = candidateColor.resolvedColor(with: traits)
            var r: CGFloat = 0
            var g: CGFloat = 0
            var b: CGFloat = 0
            var a: CGFloat = 0
            var converted = resolved.getRed(&r, green: &g, blue: &b, alpha: &a)
            if !converted {
                var w: CGFloat = 0
                if resolved.getWhite(&w, alpha: &a) {
                    r = w; g = w; b = w
                    converted = true
                }
            }
            if converted, let tone = MiniHeaderTone.classify(red: r, green: g, blue: b, alpha: a) {
                resolvedBackground = UIColor(red: r, green: g, blue: b, alpha: 1)
                nextTone = tone
                foreground = tone == .lightBackground
                    ? UIColor(white: 0.08, alpha: 1)
                    : UIColor(white: 0.96, alpha: 1)
                let dividerAlpha: CGFloat = usesExactTopSample ? 0.04 : 0.08
                dividerColor = (tone == .lightBackground ? UIColor.black : UIColor.white).withAlphaComponent(dividerAlpha)
            } else {
                resolvedBackground = .systemBackground
                nextTone = nil
                foreground = .label
                dividerColor = .separator
            }
        } else {
            resolvedBackground = .systemBackground
            nextTone = nil
            foreground = .label
            dividerColor = .separator
        }

        let toneChanged = activeTone != nextTone
        activeTone = nextTone

        let applyColors = {
            hostView.backgroundColor = resolvedBackground
            self.topBackdrop.backgroundColor = resolvedBackground
            self.header.backgroundColor = resolvedBackground
            self.headerDivider.backgroundColor = dividerColor
            for button in [self.leading, self.forward, self.secondaryTrailing, self.trailing] {
                button.tintColor = foreground
            }
            if var config = self.picker.configuration {
                config.baseForegroundColor = foreground
                self.picker.configuration = config
            }
        }

        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.2, delay: 0, options: [.beginFromCurrentState, .allowUserInteraction]) {
                applyColors()
            }
        } else {
            applyColors()
        }

        if toneChanged {
            onStatusBarStyleChanged?()
            onToneChanged?(nextTone)
        }
    }

    // MARK: - 顶栏轻扫秒切热驻留应用

    @objc private func handleHeaderSwipe(_ recognizer: UISwipeGestureRecognizer) {
        guard !isHeaderVisuallyHidden else { return }
        let direction = recognizer.direction == .left ? 1 : -1
        let switched = onSwipeSwitchHot?(direction) ?? false
        if switched {
            MiniHaptics.light()
        } else {
            showSingleHotBounce(direction: direction)
        }
    }

    private func showSingleHotBounce(direction: Int) {
        MiniHaptics.rigid()
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        let offset: CGFloat = direction > 0 ? -12 : 12
        UIView.animate(withDuration: 0.1, animations: {
            self.picker.transform = CGAffineTransform(translationX: offset, y: 0)
        }, completion: { _ in
            UIView.animate(
                withDuration: 0.28,
                delay: 0,
                usingSpringWithDamping: 0.55,
                initialSpringVelocity: 0.8
            ) {
                self.picker.transform = .identity
            }
        })
    }

    // MARK: - 布局与按钮刷新

    func layout(width: CGFloat, height: CGFloat) {
        guard width > 0 else { return }
        let previousExpandedHeight = currentExpandedHeaderHeight
        availableHeight = height
        let nextExpandedHeight = currentExpandedHeaderHeight
        if headerHeight.constant != nextExpandedHeight || previousExpandedHeight != nextExpandedHeight {
            headerHeight.constant = nextExpandedHeight
            if isHeaderCollapsed && !isRailOccupyingChrome {
                toolbarHiddenOffset = nextExpandedHeight
            } else {
                toolbarHiddenOffset = min(toolbarHiddenOffset, nextExpandedHeight)
            }
            applyToolbarOffset(toolbarHiddenOffset, isAnimating: false, notifyDelegate: true)
        }
        if !capsule.isHidden {
            updateCapsulePosition(animated: false)
        }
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
        updateCapsuleIndicators()
        updateButtons()
    }

    private func updateButtons() {
        let cfg = UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        let wideHeader = available >= 560

        if platform.usesEnhancedChatSurface {
            let back = !inChat && canGoBack
            leading.isHidden = pinned || (!inChat && !canGoBack)
            leading.setImage(
                UIImage(
                    systemName: back ? "chevron.backward" : (device == .tablet ? "sidebar.left" : "line.3.horizontal"),
                    withConfiguration: cfg
                ),
                for: .normal
            )
            leading.accessibilityLabel = back ? "返回" : "打开历史记录"
            forward.isHidden = true

            // 未固定侧栏且处于聊天页时保留独立「新对话」按钮，右侧「…」始终提供高频 UIMenu
            let showQuickNewChat = !pinned && inChat
            secondaryTrailing.isHidden = !showQuickNewChat
            if showQuickNewChat {
                secondaryTrailing.setImage(UIImage(systemName: "square.and.pencil", withConfiguration: cfg), for: .normal)
                secondaryTrailing.accessibilityLabel = "新对话"
            }

            trailing.setImage(
                UIImage(systemName: badge ? "ellipsis.circle.fill" : "ellipsis", withConfiguration: cfg),
                for: .normal
            )
            trailing.accessibilityLabel = "更多操作与设置"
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
        trailing.accessibilityLabel = "更多操作与设置"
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
        onHistoryVisibilityChanged?()
    }

    @objc private func openEdge(_ edge: UIScreenEdgePanGestureRecognizer) {
        guard edge.state == .ended else { return }
        let dx = edge.translation(in: edge.view).x
        if !showsHistory && inChat && dx > 36 {
            toggle()
        } else if !inChat && canGoBack && dx > 44 {
            onBack?()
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
        if !platform.usesEnhancedChatSurface || !inChat {
            onOpenSettings?()
            return
        }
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
