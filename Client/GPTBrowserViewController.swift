// Derived from GPT-13 fcf6960. Modified by MiniChat, GPL-3.0. See NOTICE.md.
import Darwin
import GeckoView
import UIKit

private func makeWebsiteModeSetting(
    for configuration: GPTUserAgentConfiguration
) -> WebsiteModeSetting {
    WebsiteModeSetting(
        userAgentOverride: configuration.userAgentOverride,
        platformOverride: configuration.platformOverride,
        appVersionOverride: configuration.appVersionOverride,
        oscpuOverride: configuration.oscpuOverride,
        buildIDOverride: configuration.buildIDOverride,
        userAgentMode: configuration.userAgentMode,
        viewportMode: configuration.viewportMode
    )
}

private func makeInitialSession(
    _ configuration: GPTUserAgentConfiguration,
    pageZoomLevel: Int
) -> GeckoSession {
    return GeckoSession(
        settings: GeckoSessionSettings(
            websiteMode: makeWebsiteModeSetting(for: configuration),
            pageZoom: PageZoomSetting(level: MiniPageZoom.clamped(pageZoomLevel)),
            language: LanguageSetting(codes: ["zh-CN", "zh", "en"])
        )
    )
}

private final class SurfaceCallback: NSObject, EventCallback {
    private let completion: (String?) -> Void
    init(_ completion: @escaping (String?) -> Void) { self.completion = completion }
    func sendSuccess(_ response: Any?) {
        let text = response as? String
        DispatchQueue.main.async { [completion] in completion(text) }
    }
    func sendError(_ response: Any?) { sendSuccess(nil) }
}

@MainActor
private final class OneShotContinuation<T> {
    private var continuation: CheckedContinuation<T, Never>?

    init(_ continuation: CheckedContinuation<T, Never>) {
        self.continuation = continuation
    }

    func resume(returning value: T) {
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(returning: value)
    }
}

@MainActor
private final class PopoverDismissProxy: NSObject, UIPopoverPresentationControllerDelegate {
    var onDismiss: (() -> Void)?

    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        let handler = onDismiss
        onDismiss = nil
        handler?()
    }
}

@MainActor
final class GPTBrowserViewController: UIViewController {
    private let geckoView = GeckoView()
    private let warmSnapshotView = UIImageView()
    private let refreshOverlay = MiniOverscrollRefreshController()
    private let shell: ChatShell
    private var windowID = ""
    private var revision = 0
    private var refreshJob: DispatchWorkItem?
    private var webAppChromeJob: DispatchWorkItem?
    private var progressHideJob: DispatchWorkItem?
    private var titleRefreshJob: DispatchWorkItem?
    private var warmSnapshotFallbackJob: DispatchWorkItem?
    private var formPriorityTask: Task<Void, Never>?
    private var pendingPromptCancels: [String: () -> Void] = [:]
    private var popoverProxy: PopoverDismissProxy?
    private var original = false
    private var automaticHistory = false
    private var userRequested = false
    private var lastHistoryHash = ""
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var isChat: Bool { platform.usesEnhancedChatSurface && platform.chatPath(currentURL) != nil }
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private var progressTopConstraint: NSLayoutConstraint?
    let platform: ChatPlatform
    var switchPlatform: ((ChatPlatform) -> Void)?
    var swipeSwitchHotPlatform: ((Int) -> Bool)?
    var quickSwitchPreviousHotPlatform: (() -> Bool)?
    var hotPlatformsProvider: (() -> [ChatPlatform])?
    var warmPlatformsProvider: (() -> [ChatPlatform])?
    var poolCapacityProvider: (() -> Int)?
    var changePoolCapacityHandler: ((Int) -> Void)?
    var releaseBackgroundSessionsHandler: (() -> Void)?
    var toggleAppRailHandler: ((Bool) -> Void)?
    var onChromeStateChanged: (() -> Void)?

    private let policy: GPTNavigationPolicy
    private let userAgentPolicy: GPTUserAgentPolicy
    private var prefersDesktopMode: Bool
    private var pageZoomLevel: Int
    private var dynamicToolbar: MiniDynamicToolbarState
    private var lastZoomScale: CGFloat?
    private var lastCompositorScrollY: CGFloat = 0
    private var lastCompositorVelocity: CGFloat = 0
    private var didReceiveCompositorScrollInCurrentTouch = false
    private var isTouchHeldByPage = false
    private var contentPanLastY: CGFloat = 0
    private var isPanDrivingToolbar = false
    private var isAppRailOccupyingChrome = false
    private var hasDownloadsBadge = false
    private var active = false
    private var didStart = false
    private var lastOrientation: UIInterfaceOrientation = .unknown
    private let selectionController = GPTSelectionController()
    private let session: GeckoSession
    private let downloadStore = GPTDownloadStore.shared
    private var filePicker: GPTFilePicker?
    private weak var activeModalSession: ModalSessionViewController?
    private var authenticationFlowActive = false
    private var activeUserAgentConfiguration: GPTUserAgentConfiguration
    private var currentURL: URL
    private var resumeURL: URL?
    private var pendingLoadURL: URL?
    private var savedWarmState: GeckoSessionState?
    private var savedWarmSnapshot: UIImage?

    var hasWarmRestorationData: Bool {
        savedWarmSnapshot != nil || savedWarmState != nil
    }

    var railShowsHistoryButton: Bool { platform.usesEnhancedChatSurface && shell.isInChatSurface }
    var railHistoryActive: Bool { shell.showsHistory }
    var railCanGoBack: Bool { shell.canGoBack }
    var railShowsHomeWhenNoBack: Bool { !platform.usesEnhancedChatSurface }
    var railHasDownloadsBadge: Bool { hasDownloadsBadge }

    override var preferredStatusBarStyle: UIStatusBarStyle {
        shell.preferredStatusBarStyle
    }

    init(platform: ChatPlatform) {
        self.platform = platform
        policy = GPTNavigationPolicy(platform)
        let device: ChatDevice = UIDevice.current.userInterfaceIdiom == .pad ? .tablet : .phone
        let agent = GPTUserAgentPolicy(device: device, platform: platform)
        let desktop = GPTDesktopModeStore.prefersDesktop(for: platform)
        let zoom = MiniPageZoom.level(for: platform)
        let url = platform.initialURL()
        let initial = agent.configuration(
            for: url,
            geckoVersion: GeckoRuntime.version,
            prefersDesktopMode: desktop
        )
        shell = ChatShell(platform: platform, device: device)
        shell.prefersDesktopMode = desktop
        shell.pageZoomLevel = zoom
        dynamicToolbar = MiniDynamicToolbarState(
            maxHeight: ChatDevice.standardHeaderHeight,
            initiallyCollapsed: MiniChromePreferences.defaultCollapsed(for: platform)
        )
        userAgentPolicy = agent
        prefersDesktopMode = desktop
        pageZoomLevel = zoom
        activeUserAgentConfiguration = initial
        session = makeInitialSession(initial, pageZoomLevel: zoom)
        currentURL = url
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { fatalError("Programmatic only") }
    private var lastExternalOpen: (url: URL, date: Date)?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        configureLayout()
        shell.onSwitch = { [weak self] in self?.switchPlatform?($0) }
        shell.onSwipeSwitchHot = { [weak self] in self?.swipeSwitchHotPlatform?($0) ?? false }
        shell.onQuickSwitchPreviousHot = { [weak self] in self?.quickSwitchPreviousHotPlatform?() ?? false }
        shell.onWillPresentSwitcher = { [weak self] in
            guard let self else { return }
            MiniRuntimeTuning.preconnectCandidates(
                excluding: self.platform,
                hotPlatforms: self.hotPlatformsProvider?() ?? [self.platform]
            )
        }
        shell.onDynamicToolbarMetricsChanged = { [weak self] maxHeight, hiddenOffset, isAnimating in
            self?.syncDynamicToolbarToGecko(maxHeight: maxHeight, hiddenOffset: hiddenOffset, isAnimating: isAnimating)
        }
        shell.onToneChanged = { [weak self] tone in
            self?.refreshOverlay.updateRefreshTint(isDarkBackground: tone == .darkBackground)
        }
        shell.onBack = { [weak self] in self?.goBack() }
        shell.onForward = { [weak self] in self?.goForward() }
        shell.onHome = { [weak self] in self?.returnHome() }
        shell.onReload = { [weak self] in self?.reloadPage() }
        shell.onToggleDesktopMode = { [weak self] in self?.toggleDesktopMode() }
        shell.onToggleOriginalSite = { [weak self] in
            guard let self else { return }
            self.setOriginal(!self.original)
        }
        shell.onChangePageZoom = { [weak self] in self?.applyPageZoom($0) }
        shell.onOpenDownloads = { [weak self] in self?.showDownloads() }
        shell.onOpenSettings = { [weak self] in self?.showSettings() }
        shell.onScanAntigravityQR = { [weak self] in self?.presentQRScanner() }
        shell.onPasteAntigravityLink = { [weak self] in self?.pasteAntigravityLink() }
        shell.onToggleAppRail = { [weak self] in self?.toggleAppRailHandler?($0) }
        shell.onStatusBarStyleChanged = { [weak self] in self?.setNeedsStatusBarAppearanceUpdate() }
        shell.onHeaderCollapsedChanged = { [weak self] collapsed in
            self?.dynamicToolbar.setCollapsed(collapsed)
        }
        shell.onHistoryVisibilityChanged = { [weak self] in
            self?.syncScrollToTopAvailability()
            self?.onChromeStateChanged?()
        }
        shell.history.settings = { [weak self] in self?.showSettings() }
        shell.history.newChat = { [weak self] in self?.newChat() }
        shell.history.website = { [weak self] in self?.setOriginal(true, history: true) }
        shell.history.refresh = { [weak self] in self?.scheduleRefresh(immediate: true, requested: true) }
        shell.history.select = { [weak self] in self?.openChat($0) }
        shell.setChat(isChat)
        shell.hotPlatforms = hotPlatformsProvider?() ?? [platform]
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(downloadsDidChange),
            name: .gptDownloadsDidChange,
            object: downloadStore
        )
        updateDownloadsItem()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        formPriorityTask?.cancel()
        titleRefreshJob?.cancel()
        warmSnapshotFallbackJob?.cancel()
        geckoView.interactionDelegate = nil
        session.close()
    }

    private func configureLayout() {
        geckoView.translatesAutoresizingMaskIntoConstraints = false
        geckoView.clipsToBounds = true
        geckoView.interactionDelegate = self

        warmSnapshotView.translatesAutoresizingMaskIntoConstraints = false
        warmSnapshotView.contentMode = .scaleAspectFill
        warmSnapshotView.clipsToBounds = true
        warmSnapshotView.isUserInteractionEnabled = false
        warmSnapshotView.isHidden = true

        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.isHidden = true

        view.addSubview(geckoView)
        view.addSubview(warmSnapshotView)
        refreshOverlay.install(in: view, geckoView: geckoView)
        refreshOverlay.isRefreshEnabled = MiniChromePreferences.pullToRefreshEnabled()
        refreshOverlay.onTriggerRefresh = { [weak self] in
            self?.reloadPage()
        }
        refreshOverlay.onScrollToTop = { [weak self] in
            self?.handleStatusBarScrollToTop()
        }

        let contentPan = UIPanGestureRecognizer(target: self, action: #selector(handleContentPan(_:)))
        contentPan.cancelsTouchesInView = false
        contentPan.delaysTouchesBegan = false
        contentPan.delaysTouchesEnded = false
        contentPan.allowedScrollTypesMask = .all
        contentPan.delegate = self
        geckoView.addGestureRecognizer(contentPan)
        view.keyboardLayoutGuide.followsUndockedKeyboard = false

        spinner.translatesAutoresizingMaskIntoConstraints = false
        spinner.hidesWhenStopped = true
        spinner.isUserInteractionEnabled = false
        spinner.accessibilityLabel = "正在打开 " + platform.title
        view.addSubview(spinner)
        view.addSubview(progressView)
        shell.install(in: view, page: geckoView)

        let progressTop = progressView.topAnchor.constraint(
            equalTo: geckoView.topAnchor,
            constant: shell.visibleHeaderHeight
        )
        progressTopConstraint = progressTop

        NSLayoutConstraint.activate([
            warmSnapshotView.topAnchor.constraint(equalTo: geckoView.topAnchor),
            warmSnapshotView.bottomAnchor.constraint(equalTo: geckoView.bottomAnchor),
            warmSnapshotView.leadingAnchor.constraint(equalTo: geckoView.leadingAnchor),
            warmSnapshotView.trailingAnchor.constraint(equalTo: geckoView.trailingAnchor),

            spinner.centerXAnchor.constraint(equalTo: geckoView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: geckoView.centerYAnchor),
            progressTop,
            progressView.leadingAnchor.constraint(equalTo: geckoView.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: geckoView.trailingAnchor)
        ])
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let frame = view.bounds.inset(by: view.safeAreaInsets)
        let wasVisible = shell.showsHistory
        shell.layout(width: frame.width, height: frame.height)
        dynamicToolbar.setMaxHeight(shell.currentExpandedHeaderHeight, preserveCollapsed: shell.isCollapsed)
        if !wasVisible && shell.showsHistory { scheduleRefresh() }
        if wasVisible != shell.showsHistory {
            syncScrollToTopAvailability()
            onChromeStateChanged?()
        }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        shell.refreshAppearanceForTraitChange()
        if previousTraitCollection?.hasDifferentColorAppearance(comparedTo: traitCollection) == true {
            let isDark = traitCollection.userInterfaceStyle == .dark
            refreshOverlay.updateRefreshTint(isDarkBackground: isDark)
            if active && session.isOpen() && !waitingForPaint {
                if platform.usesEnhancedChatSurface {
                    scheduleRefresh(immediate: false, requested: false)
                } else {
                    scheduleWebAppChromeSync(delay: 0.14, followUp: false)
                }
            }
        }
    }

    func syncHotPlatforms(_ platforms: [ChatPlatform]) {
        shell.hotPlatforms = platforms
    }

    func setAppRailState(occupyingChrome: Bool, canShowRail: Bool) {
        isAppRailOccupyingChrome = occupyingChrome
        shell.setAppRailState(occupyingChrome: occupyingChrome, canShowRail: canShowRail)
        dynamicToolbar.setMaxHeight(shell.currentExpandedHeaderHeight, preserveCollapsed: shell.isCollapsed)
    }

    private func syncDynamicToolbarToGecko(maxHeight: CGFloat, hiddenOffset: CGFloat, isAnimating: Bool) {
        let visibleHeight = max(0, maxHeight - hiddenOffset)
        progressTopConstraint?.constant = visibleHeight
        refreshOverlay.setVisibleTopBarHeight(visibleHeight)
        guard session.isOpen() else { return }
        session.setDynamicToolbarMaxHeight(maxHeight, minHeight: 0)
        session.setContentOffsets(
            top: -hiddenOffset,
            bottom: 0,
            topInset: maxHeight,
            scrollTopInset: visibleHeight,
            bottomInset: 0,
            contentTranslationY: 0,
            anchor: .topWhenAtTop,
            isAnimating: isAnimating
        )
    }

    private func syncScrollToTopAvailability() {
        refreshOverlay.setScrollToTopActive(active && !view.isHidden && !shell.drawerVisible)
    }

    private func handleStatusBarScrollToTop() {
        guard active, session.isOpen() else { return }
        if shell.isCollapsed && !isAppRailOccupyingChrome {
            shell.snapToolbar(collapsed: false, animated: true)
        }
        session.scrollTo(.zero, animated: true)
    }

    func toggleHistoryFromRail() {
        shell.toggle()
        onChromeStateChanged?()
    }

    func performBackOrHomeFromRail() {
        if shell.canGoBack {
            goBack()
        } else if !platform.usesEnhancedChatSurface {
            returnHome()
        }
    }

    func reloadFromRail() {
        reloadPage()
    }

    func buildQuickActionsMenu() -> UIMenu {
        shell.buildQuickActionsMenu()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        refreshOverlay.syncBounds()
        syncViewport()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        syncViewport()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.syncViewport()
        }
    }

    // The host keeps active pages alive within the LRU pool. Only the visible
    // one may start or notify Gecko, and only after UIKit assigns the real viewport.
    private func syncViewport() {
        guard active, !view.isHidden, view.window != nil,
              geckoView.bounds.width > 0, geckoView.bounds.height > 0 else { return }
        if !didStart {
            didStart = true
            configureSession()
        }
        syncOrientation()
    }

    private func syncOrientation() {
        guard session.isOpen(),
              let orientation = view.window?.windowScene?.interfaceOrientation,
              orientation != .unknown, orientation != lastOrientation else { return }
        lastOrientation = orientation
        session.notifyScreenOrientationChanged(to: orientation)
    }

    func openTrustedURL(_ url: URL) {
        guard policy.isPrimaryHost(url) else { return }
        guard session.isOpen() else {
            pendingLoadURL = url
            return
        }
        pendingLoadURL = nil
        updateUserAgent(for: url)
        startWatchdog()
        session.load(url.absoluteString)
    }

    private func newChat() {
        shell.closeDrawer()
        view.endEditing(true)
        guard session.isOpen() else { configureSession(); return }
        startWatchdog()
        session.load(platform.startPage(from: currentURL).absoluteString)
    }

    private func openChat(_ url: URL) {
        guard let safe = platform.threadURL(url, on: currentURL), session.isOpen() else { return }
        shell.closeDrawer()
        if safe != platform.threadURL(currentURL, on: currentURL) {
            session.load(safe.absoluteString)
        }
    }

    private func setOriginal(_ value: Bool, history: Bool = false, automatic: Bool = false) {
        guard platform.usesEnhancedChatSurface else { return }
        cancelRefresh()
        original = value
        automaticHistory = automatic
        shell.isOriginalSite = value
        shell.closeDrawer()
        shell.setChat(!original && isChat)
        onChromeStateChanged?()
        if value {
            requestPage(openingWebsite: history, requested: history)
        } else {
            scheduleRefresh(immediate: true)
        }
    }

    private func cancelRefresh() {
        revision += 1
        refreshJob?.cancel()
        refreshJob = nil
        webAppChromeJob?.cancel()
        webAppChromeJob = nil
        titleRefreshJob?.cancel()
        titleRefreshJob = nil
        userRequested = false
        shell.history.endRefreshing()
    }

    private func applySampledRGB(_ rgb: [Int]?) {
        guard let rgb, rgb.count == 3,
              rgb.allSatisfy({ (0...255).contains($0) }) else {
            return
        }
        let color = UIColor(
            red: CGFloat(rgb[0]) / 255,
            green: CGFloat(rgb[1]) / 255,
            blue: CGFloat(rgb[2]) / 255,
            alpha: 1
        )
        shell.setSampledHeaderColor(color, animated: true)
    }

    // 针对云端硬盘 / 相册 / Antigravity 同步同源样式净化并采样网页顶部首栏底色
    private func scheduleWebAppChromeSync(delay: TimeInterval = 0.1, followUp: Bool = false) {
        guard !platform.usesEnhancedChatSurface, active, session.isOpen(), !windowID.isEmpty else { return }
        guard policy.isPrimaryHost(currentURL) else {
            shell.setSampledHeaderColor(nil, animated: true)
            return
        }
        webAppChromeJob?.cancel()
        let expectedURL = currentURL
        let job = DispatchWorkItem { [weak self] in
            guard let self, self.active, self.session.isOpen(),
                  !self.windowID.isEmpty, self.currentURL == expectedURL else { return }
            let dispatcher = GeckoEventDispatcherWrapper.lookup(byName: "chat-" + self.windowID)
            let message: [String: Any?] = [
                "enabled": true,
                "list": false,
                "history": false,
                "path": expectedURL.path
            ]
            dispatcher.dispatch(type: "MiniChat:Surface", message: message, callback: SurfaceCallback { [weak self] raw in
                guard let self, self.active, self.currentURL == expectedURL else { return }
                let reply = raw.flatMap { try? JSONDecoder().decode(SurfaceReply.self, from: Data($0.utf8)) }
                self.applySampledRGB(reply?.bg)
                if followUp {
                    self.scheduleWebAppChromeSync(delay: 0.45, followUp: false)
                }
            })
        }
        webAppChromeJob = job
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: job)
    }

    private func scheduleRefresh(immediate: Bool = false, requested: Bool = false) {
        guard platform.usesEnhancedChatSurface, active, isChat, !original, session.isOpen() else { return }
        let explicit = requested || shell.drawerVisible || (userRequested && shell.showsHistory)
        cancelRefresh()
        userRequested = explicit
        if shell.showsHistory { shell.history.showStatus("正在同步网站历史…") }
        queueRefresh(after: immediate ? 0 : 0.18, attempt: 0, openingWebsite: false, requested: explicit)
    }

    private func queueRefresh(after delay: TimeInterval, attempt: Int, openingWebsite: Bool, requested: Bool) {
        let token = revision
        let job = DispatchWorkItem { [weak self] in
            guard let self, self.active, self.revision == token else { return }
            self.requestPage(attempt: attempt, openingWebsite: openingWebsite, requested: requested)
        }
        refreshJob = job
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: job)
    }

    private func requestPage(attempt: Int = 0, openingWebsite: Bool = false, requested: Bool = false) {
        guard platform.usesEnhancedChatSurface, active, session.isOpen(), !windowID.isEmpty else { return }
        revision += 1
        let token = revision
        let url = currentURL
        let enabled = !original && isChat
        let list = enabled && shell.showsHistory
        let drawer = shell.drawerVisible
        let dispatcher = GeckoEventDispatcherWrapper.lookup(byName: "chat-" + windowID)
        let sendHash = list && !requested ? lastHistoryHash : ""
        let message: [String: Any?] = [
            "enabled": enabled,
            "list": list,
            "history": openingWebsite,
            "path": platform.chatPath(url) ?? "",
            "hash": sendHash
        ]
        // Dispatch on UIKit's main thread. The Gecko bridge can discard the
        // callback on a window change, so a missing reply must also time out.
        let finish: (String?) -> Void = { [weak self] raw in
            guard let self, self.active, token == self.revision, self.currentURL == url else { return }
            self.revision += 1
            self.refreshJob?.cancel()
            self.refreshJob = nil
            let reply = raw.flatMap { try? JSONDecoder().decode(SurfaceReply.self, from: Data($0.utf8)) }
            self.applySampledRGB(reply?.bg)
            let state = reply?.state ?? .waiting
            if !enabled && !openingWebsite { return }
            if state == .ready { self.platform.rememberHome(url) }
            if state == .signin {
                self.lastHistoryHash = ""
                self.shell.history.reset()
            }
            if list && (!self.shell.showsHistory || (drawer && !self.shell.drawerVisible)) { return }
            let currentThread = self.platform.threadURL(url, on: url)
            if list && reply?.unchanged == true {
                self.shell.history.updateCurrentOnly(currentThread)
                self.userRequested = false
                self.shell.history.endRefreshing()
                return
            }
            let links = self.platform.links(reply?.rows ?? [], on: url)
            if list && !links.isEmpty {
                if let hash = reply?.hash, !hash.isEmpty {
                    self.lastHistoryHash = hash
                }
                self.shell.history.update(links, current: currentThread)
            }
            let step = SurfaceStep.next(state, attempt: attempt, list: list, hasLinks: !links.isEmpty,
                                        openingWebsite: openingWebsite, requested: requested)
            switch step {
            case .retry(let delay):
                self.queueRefresh(after: delay, attempt: attempt + 1, openingWebsite: openingWebsite, requested: requested)
            case .showWebsite:
                // An initially pinned iPad column must not take over an active editor.
                if !requested && self.view.keyboardLayoutGuide.layoutFrame.height > self.view.safeAreaInsets.bottom + 10 {
                    self.shell.history.showStatus("轻点下方「查看网站历史」")
                    break
                }
                self.setOriginal(true, history: state != .signin, automatic: true)
            case .unavailable:
                self.shell.history.showStatus("请在网站确认登录状态\n下拉可重新同步")
            case .done:
                if enabled && state == .signin { self.platform.rememberHome(nil) }
            }
            if case .retry = step { return }
            self.userRequested = false
            self.shell.history.endRefreshing()
        }
        let timeout = DispatchWorkItem { finish(nil) }
        refreshJob = timeout
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: timeout)
        dispatcher.dispatch(type: "MiniChat:Surface", message: message, callback: SurfaceCallback(finish))
    }

    private func configureSession() {
        cancelRefresh()
        dynamicToolbar.resetScrollTracking()
        refreshOverlay.reset()
        lastHistoryHash = ""
        session.navigationDelegate = self
        session.progressDelegate = self
        session.contentDelegate = self
        session.scrollDelegate = self
        session.permissionDelegate = self
        session.promptDelegate = self
        session.selectionActionDelegate = selectionController
        let requestedURL = pendingLoadURL
        let initialURL = requestedURL ?? resumeURL ?? platform.initialURL()
        pendingLoadURL = nil
        resumeURL = nil
        currentURL = initialURL
        updateUserAgent(for: initialURL)
        applySessionSettings()
        windowID = platform.windowID()
        session.open(windowId: windowID)
        guard session.isOpen() else { showRecovery(); return }
        geckoView.session = session
        session.setActive(true)
        session.setFocused(true)
        session.setPriorityHint(false)
        lastOrientation = .unknown
        syncOrientation()
        shell.resyncDynamicToolbarMetrics()
        showWarmSnapshotIfAvailable()
        startWatchdog()

        if requestedURL == nil,
           !platform.usesEnhancedChatSurface,
           let stateToRestore = savedWarmState {
            savedWarmState = nil
            session.restoreState(stateToRestore)
        } else {
            savedWarmState = nil
            session.load(initialURL.absoluteString)
        }
    }

    private func showWarmSnapshotIfAvailable() {
        warmSnapshotFallbackJob?.cancel()
        warmSnapshotFallbackJob = nil
        guard let image = savedWarmSnapshot else {
            warmSnapshotView.image = nil
            warmSnapshotView.isHidden = true
            return
        }
        warmSnapshotView.layer.removeAllAnimations()
        warmSnapshotView.image = image
        warmSnapshotView.alpha = 1
        warmSnapshotView.isHidden = false
        let fallback = DispatchWorkItem { [weak self] in
            self?.dismissWarmSnapshot(animated: true)
        }
        warmSnapshotFallbackJob = fallback
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.5, execute: fallback)
    }

    private func dismissWarmSnapshot(animated: Bool) {
        warmSnapshotFallbackJob?.cancel()
        warmSnapshotFallbackJob = nil
        savedWarmSnapshot = nil
        guard !warmSnapshotView.isHidden else {
            warmSnapshotView.image = nil
            return
        }
        if animated && !UIAccessibility.isReduceMotionEnabled {
            UIView.animate(withDuration: 0.18, delay: 0, options: [.curveEaseOut, .beginFromCurrentState]) {
                self.warmSnapshotView.alpha = 0
            } completion: { [weak self] _ in
                self?.warmSnapshotView.isHidden = true
                self?.warmSnapshotView.image = nil
                self?.warmSnapshotView.alpha = 1
            }
        } else {
            warmSnapshotView.isHidden = true
            warmSnapshotView.image = nil
            warmSnapshotView.alpha = 1
        }
    }

    private func captureBackgroundWarmSnapshot() {
        guard session.isOpen(), !waitingForPaint, geckoView.bounds.width > 1, geckoView.bounds.height > 1 else {
            return
        }
        session.snapshot(scale: 0.5) { [weak self] image in
            DispatchQueue.main.async {
                guard let self, !self.active, let image else { return }
                self.savedWarmSnapshot = image
            }
        }
    }

    private func prioritizeBackgroundFormDataIfNeeded() {
        formPriorityTask?.cancel()
        guard session.isOpen() else { return }
        formPriorityTask = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled, self.session.isOpen() else { return }
            let hasDraft = (try? await self.session.containsFormData()) ?? false
            guard !Task.isCancelled, !self.active, self.session.isOpen() else { return }
            self.session.setPriorityHint(hasDraft)
            if hasDraft {
                try? await Task.sleep(nanoseconds: 180_000_000_000)
                guard !Task.isCancelled, !self.active, self.session.isOpen() else { return }
                self.session.setPriorityHint(false)
            }
        }
    }

    func flushSessionStateForBackground() async {
        guard session.isOpen() else { return }
        try? await session.flushSessionState()
    }

    @objc private func goBack() {
        session.goBack()
    }

    @objc private func goForward() {
        session.goForward()
    }

    @objc private func reloadPage() {
        if !session.isOpen() { configureSession(); return }
        startWatchdog()
        session.reload()
    }

    @objc private func showDownloads() {
        let downloads = GPTDownloadsViewController(store: downloadStore)
        let navigation = UINavigationController(rootViewController: downloads)
        if userAgentPolicy.device == .tablet {
            navigation.modalPresentationStyle = .formSheet
            navigation.preferredContentSize = CGSize(width: 540, height: 620)
        } else {
            navigation.modalPresentationStyle = .pageSheet
        }
        present(navigation, animated: true)
    }

    @objc private func downloadsDidChange() {
        updateDownloadsItem()
    }

    private func updateDownloadsItem() {
        let highlighted = downloadStore.hasHighlightBadge
        guard highlighted != hasDownloadsBadge else { return }
        hasDownloadsBadge = highlighted
        shell.setDownloads(highlighted)
        onChromeStateChanged?()
    }

    private var watch: DispatchWorkItem?
    private var waitingForPaint = true
    private lazy var retry: UIButton = {
        var cfg = UIButton.Configuration.filled()
        cfg.title = "重新打开 \(platform.shortTitle)"
        cfg.cornerStyle = .capsule
        let b = UIButton(configuration: cfg)
        b.translatesAutoresizingMaskIntoConstraints = false
        b.addTarget(self, action: #selector(returnHome), for: .touchUpInside)
        view.addSubview(b)
        NSLayoutConstraint.activate([
            b.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            b.bottomAnchor.constraint(equalTo: geckoView.bottomAnchor, constant: -12)
        ])
        return b
    }()

    func activate(_ active: Bool, clearHistory: Bool = false) {
        guard self.active != active else {
            if active {
                shell.history.setPrivacyRedacted(false)
                syncScrollToTopAvailability()
                syncViewport()
            }
            return
        }
        self.active = active
        if !active {
            cancelRefresh()
            refreshOverlay.reset()
            shell.closeDrawer()
            if clearHistory {
                lastHistoryHash = ""
                shell.history.reset()
            } else {
                shell.history.setPrivacyRedacted(true)
            }
            viewIfLoaded?.endEditing(true)
            lastOrientation = .unknown
            if session.isOpen() {
                captureBackgroundWarmSnapshot()
                prioritizeBackgroundFormDataIfNeeded()
                session.setFocused(false)
                session.setActive(false)
            }
            syncScrollToTopAvailability()
            return
        }

        formPriorityTask?.cancel()
        formPriorityTask = nil
        if session.isOpen() {
            session.setPriorityHint(false)
            session.setActive(true)
            session.setFocused(true)
        }
        dynamicToolbar.resetScrollTracking()
        shell.history.setPrivacyRedacted(false)
        view.setNeedsLayout()
        view.layoutIfNeeded()
        syncViewport()
        syncScrollToTopAvailability()
        shell.resyncDynamicToolbarMetrics()
        setNeedsStatusBarAppearanceUpdate()
        onChromeStateChanged?()
        if isChat && !waitingForPaint {
            scheduleRefresh()
        } else if !platform.usesEnhancedChatSurface && !waitingForPaint {
            scheduleWebAppChromeSync(delay: 0.08, followUp: false)
        }
    }

    func suspendForMemoryPressure(clearWarmSnapshot: Bool = false) {
        guard !active else { return }
        formPriorityTask?.cancel()
        formPriorityTask = nil
        cancelRefresh()
        cancelPendingPrompts(dismissAlert: true)
        if let modal = activeModalSession {
            modal.dismiss(animated: false)
            activeModalSession = nil
        }
        watch?.cancel()
        watch = nil
        progressHideJob?.cancel()
        progressHideJob = nil
        refreshOverlay.reset()
        shell.closeDrawer()
        lastHistoryHash = ""
        shell.history.reset()
        shell.setPageBackgroundColor(nil, animated: false)
        shell.setSampledHeaderColor(nil, animated: false)
        dynamicToolbar.resetScrollTracking()

        if !platform.usesEnhancedChatSurface {
            resumeURL = platform.safeResumeURL(from: currentURL)
            if !clearWarmSnapshot, policy.isPrimaryHost(currentURL), let state = session.currentSessionState {
                savedWarmState = state
            } else {
                savedWarmState = nil
            }
        } else {
            savedWarmState = nil
        }
        if clearWarmSnapshot {
            dismissWarmSnapshot(animated: false)
        }

        if session.isOpen() {
            session.setPriorityHint(false)
            geckoView.session = nil
            session.close()
        }
        didStart = false
        waitingForPaint = true
        lastOrientation = .unknown
        windowID = ""
        authenticationFlowActive = false
        progressView.isHidden = true
        progressView.progress = 0
        spinner.stopAnimating()
        retry.isHidden = true
    }

    private func startWatchdog() {
        watch?.cancel()
        retry.isHidden = true
        waitingForPaint = true
        spinner.startAnimating()
        let w = DispatchWorkItem { [weak self] in
            guard self?.waitingForPaint == true else { return }
            self?.showRecovery()
        }
        watch = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 18, execute: w)
    }

    private func showRecovery() {
        spinner.stopAnimating()
        retry.isHidden = false
        progressView.isHidden = true
    }

    @objc private func returnHome() {
        guard session.isOpen() else { configureSession(); return }
        startWatchdog()
        session.load(platform.homeURL.absoluteString)
    }

    private func setDesktopMode(_ enabled: Bool) {
        guard !platform.usesEnhancedChatSurface, prefersDesktopMode != enabled else { return }
        prefersDesktopMode = enabled
        GPTDesktopModeStore.setPrefersDesktop(prefersDesktopMode, for: platform)
        shell.prefersDesktopMode = prefersDesktopMode
        updateUserAgent(for: currentURL)
        reloadPage()
    }

    private func toggleDesktopMode() {
        setDesktopMode(!prefersDesktopMode)
    }

    private func applyPageZoom(_ level: Int) {
        let normalized = MiniPageZoom.clamped(level)
        MiniPageZoom.setLevel(normalized, for: platform)
        pageZoomLevel = normalized
        shell.pageZoomLevel = normalized
        applySessionSettings()
    }

    private func applySessionSettings() {
        let currentSettings = session.settings
        session.updateSettings(
            GeckoSessionSettings(
                websiteMode: makeWebsiteModeSetting(for: activeUserAgentConfiguration),
                pageZoom: PageZoomSetting(level: pageZoomLevel),
                language: currentSettings.language
            )
        )
    }

    private func openLoginPage() {
        guard session.isOpen() else { configureSession(); return }
        authenticationFlowActive = true
        startWatchdog()
        session.load(platform.loginURL.absoluteString)
    }

    private func presentQRScanner() {
        guard platform == .antigravity, presentedViewController == nil else { return }
        view.endEditing(true)
        let scanner = AntigravityQRScannerViewController()
        scanner.modalPresentationStyle = .fullScreen
        scanner.onPairURL = { [weak self] url in
            self?.openTrustedURL(url)
        }
        present(scanner, animated: true)
    }

    private func pasteAntigravityLink() {
        if let raw = UIPasteboard.general.string,
           let url = AntigravityPairingLink.extract(from: raw) {
            openTrustedURL(url)
            return
        }
        let alert = UIAlertController(
            title: "打开 Antigravity 远程配对链接",
            message: "粘贴桌面端复制的 https://antigravity.google.com/r/... 链接或整段终端输出。",
            preferredStyle: .alert
        )
        alert.addTextField { field in
            field.placeholder = "https://antigravity.google.com/r/..."
            field.keyboardType = .URL
            field.autocapitalizationType = .none
            field.autocorrectionType = .no
        }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "打开", style: .default) { [weak self] _ in
            let text = alert.textFields?.first?.text ?? ""
            guard let self else { return }
            if let url = AntigravityPairingLink.extract(from: text) {
                self.openTrustedURL(url)
            } else {
                self.presentNotice(title: "无效的配对链接", message: "请确认链接属于 antigravity.google.com。")
            }
        })
        present(alert, animated: true)
    }

    private func clearSiteCache() {
        let host = currentURL.host ?? platform.homeURL.host ?? ""
        guard !host.isEmpty else { return }
        Task { @MainActor [weak self] in
            try? await GeckoStorageController.clearData(
                forSite: host,
                flags: GeckoStorageClearFlags.allCaches
            )
            guard let self else { return }
            self.reloadPage()
            self.presentNotice(
                title: "已清理 \(host) 缓存",
                message: "已保留 Google / 平台登录状态，并重新加载页面。"
            )
        }
    }

    private func presentNotice(title: String, message: String?) {
        guard !view.isHidden, view.window != nil, presentedViewController == nil else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }

    @objc private func showSettings() {
        guard presentedViewController == nil else { return }
        shell.closeDrawer()
        view.endEditing(true)
        let actions = MiniSettingsActions(
            fetchSnapshot: { [weak self] in
                guard let self else {
                    return MiniSettingsSnapshot(
                        platform: .chatGPT,
                        device: .phone,
                        hostDisplay: "",
                        pageZoomLevel: MiniPageZoom.defaultLevel,
                        prefersDesktopMode: false,
                        defaultCollapsedHeader: false,
                        autoCollapseOnScroll: false,
                        pullToRefreshEnabled: true,
                        prefersAppRail: false,
                        keepAwake: false,
                        isInChat: false,
                        isOriginalSite: false,
                        hotPlatforms: [],
                        warmPlatforms: [],
                        poolCapacity: 2,
                        hasActiveOrUnreadDownloads: false,
                        appVersion: "",
                        reynardVersion: "",
                        geckoVersion: ""
                    )
                }
                let info = Bundle.main.infoDictionary
                return MiniSettingsSnapshot(
                    platform: self.platform,
                    device: self.userAgentPolicy.device,
                    hostDisplay: self.currentURL.host ?? self.platform.homeURL.host ?? self.platform.title,
                    pageZoomLevel: self.pageZoomLevel,
                    prefersDesktopMode: self.prefersDesktopMode,
                    defaultCollapsedHeader: MiniChromePreferences.defaultCollapsed(for: self.platform),
                    autoCollapseOnScroll: MiniChromePreferences.autoCollapseOnScroll(),
                    pullToRefreshEnabled: MiniChromePreferences.pullToRefreshEnabled(),
                    prefersAppRail: MiniChromePreferences.prefersAppRail(),
                    keepAwake: MiniIdleTimerCoordinator.shared.isUserKeepAwakeEnabled,
                    isInChat: self.isChat,
                    isOriginalSite: self.original,
                    hotPlatforms: self.hotPlatformsProvider?() ?? [self.platform],
                    warmPlatforms: self.warmPlatformsProvider?() ?? [],
                    poolCapacity: self.poolCapacityProvider?() ?? 2,
                    hasActiveOrUnreadDownloads: self.hasDownloadsBadge,
                    appVersion: info?["CFBundleShortVersionString"] as? String ?? "",
                    reynardVersion: info?["MiniReynardVersion"] as? String ?? "",
                    geckoVersion: info?["MiniGeckoVersion"] as? String ?? ""
                )
            },
            onChangePageZoom: { [weak self] level in
                self?.applyPageZoom(level)
            },
            onToggleDesktopMode: { [weak self] enabled in
                self?.setDesktopMode(enabled)
            },
            onToggleDefaultCollapsed: { [weak self] collapsed in
                self?.shell.setHeaderCollapsed(collapsed, animated: true, persist: true)
            },
            onToggleOriginalSite: { [weak self] enabled in
                self?.setOriginal(enabled)
            },
            onToggleAutoCollapseOnScroll: { [weak self] enabled in
                MiniChromePreferences.setAutoCollapseOnScroll(enabled)
                self?.dynamicToolbar.resetScrollTracking()
            },
            onTogglePullToRefresh: { [weak self] enabled in
                MiniChromePreferences.setPullToRefreshEnabled(enabled)
                self?.refreshOverlay.isRefreshEnabled = enabled
            },
            onToggleAppRail: { [weak self] enabled in
                self?.toggleAppRailHandler?(enabled)
            },
            onToggleKeepAwake: { enabled in
                MiniIdleTimerCoordinator.shared.setUserKeepAwake(enabled)
            },
            onChangePoolCapacity: { [weak self] capacity in
                self?.changePoolCapacityHandler?(capacity)
            },
            onReleaseBackgroundSessions: { [weak self] in
                self?.releaseBackgroundSessionsHandler?()
            },
            onLogin: { [weak self] in
                self?.openLoginPage()
            },
            onOpenDownloads: { [weak self] in
                self?.showDownloads()
            },
            onClearSiteCache: { [weak self] in
                self?.clearSiteCache()
            },
            onResetSitePermissions: { [weak self] in
                self?.resetSitePermissions()
            },
            onCheckUpdates: {
                MiniUpdates.openReleases()
            }
        )
        let settings = MiniSettingsViewController(actions: actions)
        let navigation = UINavigationController(rootViewController: settings)
        if userAgentPolicy.device == .tablet {
            navigation.modalPresentationStyle = .formSheet
            navigation.preferredContentSize = CGSize(width: 540, height: 680)
        } else {
            navigation.modalPresentationStyle = .pageSheet
        }
        present(navigation, animated: true)
    }

    private func resetSitePermissions() {
        GPTSitePermissionStore.clear(platform: platform)
        let contextId = platform.container.sessionContextId
        let targetURLs = Array(Set([currentURL.absoluteString, platform.homeURL.absoluteString]))
        let title = platform.shortTitle
        Task { @MainActor [weak self] in
            for uri in targetURLs {
                if let perms = try? await PermissionDelegate.permissions(
                    for: uri,
                    privateMode: false,
                    contextId: contextId
                ) {
                    for perm in perms where perm.permission == .camera || perm.permission == .microphone || perm.permission == .geolocation {
                        PermissionDelegate.removePermission(perm)
                    }
                }
            }
            self?.presentNotice(
                title: "已重置 \(title) 站点权限",
                message: "下次页面请求相机、麦克风或位置信息时会重新询问。"
            )
        }
    }

    private func navigationContext(
        for request: LoadRequest,
        topLevel: Bool = true
    ) -> GPTNavigationContext {
        GPTNavigationContext(
            isTopLevel: topLevel,
            target: request.target == .current ? .current : .newWindow,
            hasUserGesture: request.hasUserGesture || request.isUserInitiatedNavigation,
            isRedirect: request.isRedirect,
            triggerURL: request.triggerUri.flatMap(URL.init(string:)) ?? currentURL,
            authenticationFlowActive: authenticationFlowActive
        )
    }

    private func evaluate(
        url: URL?,
        context: GPTNavigationContext,
        openExternal: Bool
    ) -> AllowOrDeny {
        switch policy.decision(for: url, context: context) {
        case .allowInApp:
            updateUserAgent(for: url)
            if policy.beginsAuthenticationFlow(url) {
                authenticationFlowActive = true
            }
            return .allow
        case .openExternally:
            if openExternal, let url {
                openInDefaultBrowserOnce(url)
            }
            return .deny
        case .deny:
            return .deny
        }
    }

    private func updateUserAgent(for url: URL?) {
        let configuration = userAgentPolicy.configuration(
            for: url,
            geckoVersion: GeckoRuntime.version,
            prefersDesktopMode: prefersDesktopMode
        )
        guard configuration != activeUserAgentConfiguration else { return }
        activeUserAgentConfiguration = configuration
        applySessionSettings()
    }

    private func openInDefaultBrowserOnce(_ url: URL) {
        guard !view.isHidden else { return }
        if let lastExternalOpen,
           lastExternalOpen.url == url,
           Date().timeIntervalSince(lastExternalOpen.date) < 1 {
            return
        }
        lastExternalOpen = (url, Date())
        UIApplication.shared.open(url, options: [:])
    }

    private func cancelPendingPrompts(matching promptId: String? = nil, dismissAlert: Bool = false) {
        if let promptId, !promptId.isEmpty {
            if let cancel = pendingPromptCancels.removeValue(forKey: promptId) {
                cancel()
                popoverProxy = nil
                if dismissAlert, presentedViewController is UIAlertController {
                    presentedViewController?.dismiss(animated: false)
                }
            }
            return
        }
        let cancels = pendingPromptCancels
        pendingPromptCancels.removeAll()
        popoverProxy = nil
        for cancel in cancels.values {
            cancel()
        }
        if dismissAlert, presentedViewController is UIAlertController {
            presentedViewController?.dismiss(animated: false)
        }
    }

    private func confirm(
        title: String,
        message: String?,
        promptId: String? = nil,
        confirmTitle: String = "允许",
        cancelTitle: String = "取消"
    ) async -> Bool {
        guard !view.isHidden, view.window != nil, presentedViewController == nil else { return false }
        let key = (promptId?.isEmpty == false ? promptId! : UUID().uuidString)
        return await withCheckedContinuation { continuation in
            let oneShot = OneShotContinuation(continuation)
            let finish: (Bool) -> Void = { [weak self] allowed in
                self?.pendingPromptCancels.removeValue(forKey: key)
                oneShot.resume(returning: allowed)
            }
            pendingPromptCancels[key] = { oneShot.resume(returning: false) }
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: cancelTitle, style: .cancel) { _ in
                finish(false)
            })
            alert.addAction(UIAlertAction(title: confirmTitle, style: .default) { _ in
                finish(true)
            })
            present(alert, animated: true)
        }
    }
}

extension GPTBrowserViewController: NavigationDelegate {
    func onLocationChange(session: GeckoSession, url: String?, permissions: [ContentPermission]) {
        guard let url = url.flatMap(URL.init(string:)) else { return }
        let previous = currentURL
        currentURL = url
        cancelRefresh()
        dynamicToolbar.resetScrollTracking()
        if previous.host != url.host {
            shell.setSampledHeaderColor(nil, animated: false)
        }
        if platform.usesEnhancedChatSurface {
            if automaticHistory && previous != url && isChat {
                original = false
                automaticHistory = false
                shell.isOriginalSite = false
            }
            if !isChat || platform.startPage(from: previous) != platform.startPage(from: url) {
                lastHistoryHash = ""
                shell.history.reset()
            }
            shell.setChat(isChat && !original)
            if !isChat || original {
                requestPage()
            } else {
                scheduleRefresh()
            }
        } else {
            scheduleWebAppChromeSync(delay: 0.14, followUp: true)
        }
        updateUserAgent(for: url)
        if policy.completesAuthenticationFlow(url) {
            authenticationFlowActive = false
        }
        onChromeStateChanged?()
    }

    func onCanGoBack(session: GeckoSession, canGoBack: Bool) {
        shell.canGoBack = canGoBack
        onChromeStateChanged?()
    }

    func onCanGoForward(session: GeckoSession, canGoForward: Bool) {
        shell.canGoForward = canGoForward
    }

    func onLoadRequest(session: GeckoSession, request: LoadRequest) async -> AllowOrDeny {
        evaluate(
            url: URL(string: request.uri),
            context: navigationContext(for: request),
            openExternal: true
        )
    }

    func onPreNavigation(session: GeckoSession, request: LoadRequest) async -> AllowOrDeny {
        evaluate(
            url: URL(string: request.uri),
            context: navigationContext(for: request),
            openExternal: true
        )
    }

    func onSubframeLoadRequest(session: GeckoSession, request: LoadRequest) async -> AllowOrDeny {
        .allow
    }

    func onNewSession(
        session: GeckoSession,
        uri: String,
        windowId: String,
        target: LoadRequestTarget
    ) async -> GeckoSession? {
        let context = GPTNavigationContext(
            isTopLevel: true,
            target: .newWindow,
            hasUserGesture: true,
            isRedirect: false,
            triggerURL: currentURL,
            authenticationFlowActive: authenticationFlowActive
        )
        let url = URL(string: uri)
        let allowsPopup: Bool
        if uri.isEmpty || uri == "about:blank" {
            allowsPopup = platform.supportsPopupSessions
        } else {
            allowsPopup = policy.decision(for: url, context: context) == .allowInApp
        }

        if platform.supportsPopupSessions,
           allowsPopup,
           !view.isHidden,
           view.window != nil,
           presentedViewController == nil {
            if policy.beginsAuthenticationFlow(url) {
                authenticationFlowActive = true
            }
            let modal = ModalSessionViewController(
                platform: platform,
                initialURL: url,
                windowId: windowId,
                device: userAgentPolicy.device,
                prefersDesktopMode: prefersDesktopMode,
                pageZoomLevel: pageZoomLevel
            )
            activeModalSession = modal
            modal.onDismissed = { [weak self] in
                guard let self else { return }
                self.activeModalSession = nil
                if self.active && self.session.isOpen() {
                    self.session.setActive(true)
                    self.session.setFocused(true)
                    self.lastOrientation = .unknown
                    self.syncOrientation()
                }
            }
            present(modal, animated: true)
            return modal.session
        }

        switch policy.decision(for: url, context: context) {
        case .allowInApp:
            updateUserAgent(for: url)
            if policy.beginsAuthenticationFlow(url) {
                authenticationFlowActive = true
            }
            self.session.load(uri)
        case .openExternally:
            if let url { openInDefaultBrowserOnce(url) }
        case .deny:
            break
        }
        return nil
    }
}

extension GPTBrowserViewController: ProgressDelegate {
    func onPageStart(session: GeckoSession, url: String) {
        cancelRefresh()
        dynamicToolbar.resetScrollTracking()
        progressHideJob?.cancel()
        progressHideJob = nil
        lastHistoryHash = ""
        shell.history.reset()
        if waitingForPaint { startWatchdog() }
        progressView.isHidden = false
        progressView.progress = 0.05
    }

    func onProgressChange(session: GeckoSession, progress: Int) {
        progressView.setProgress(Float(progress) / 100, animated: true)
    }

    func onPageStop(session: GeckoSession, success: Bool) {
        refreshOverlay.endRefreshingIfNeeded()
        dismissWarmSnapshot(animated: true)
        if success {
            if platform.usesEnhancedChatSurface {
                scheduleRefresh()
            } else {
                scheduleWebAppChromeSync(delay: 0.1, followUp: true)
            }
        }
        if !success && waitingForPaint { showRecovery() }
        progressView.setProgress(1, animated: true)
        progressHideJob?.cancel()
        let job = DispatchWorkItem { [weak self] in
            self?.progressHideJob = nil
            self?.progressView.isHidden = true
            self?.progressView.progress = 0
        }
        progressHideJob = job
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2, execute: job)
    }
}

extension GPTBrowserViewController: PermissionEmbedderDelegate {
    func permissionDelegate(
        decideContentPermission permission: ContentPermission,
        session: GeckoSession
    ) async -> ContentPermission.Value {
        guard !view.isHidden, let requestedPermission = permission.permission else { return .deny }
        switch requestedPermission {
        case .persistentStorage, .storageAccess, .autoplay:
            return .allow
        case .camera, .microphone, .geolocation:
            let host = ContentPermission.permissionHost(from: permission.uri)
            if let allowed = GPTSitePermissionStore.decision(
                platform: platform,
                for: requestedPermission,
                host: host
            ) {
                let value: ContentPermission.Value = allowed ? .allow : .deny
                PermissionDelegate.setPermission(permission, value: value)
                return value
            }
            let capability: String
            switch requestedPermission {
            case .camera: capability = "相机"
            case .microphone: capability = "麦克风"
            case .geolocation: capability = "位置信息"
            default: capability = "此权限"
            }
            let allowed = await confirm(
                title: "允许 \(host) 使用\(capability)？",
                message: "当前 \(platform.title) 页面请求使用\(capability)。"
            )
            GPTSitePermissionStore.setDecision(platform: platform, allowed, for: requestedPermission, host: host)
            let value: ContentPermission.Value = allowed ? .allow : .deny
            PermissionDelegate.setPermission(permission, value: value)
            return value
        default:
            return .deny
        }
    }

    func permissionDelegate(
        decideMediaPermission request: MediaPermissionRequest,
        session: GeckoSession
    ) async -> Bool {
        guard !view.isHidden else { return false }
        var requested: [ContentPermission.Permission] = []
        if request.videoRequested { requested.append(.camera) }
        if request.audioRequested { requested.append(.microphone) }
        guard !requested.isEmpty else { return false }

        let decisions = requested.map { GPTSitePermissionStore.decision(platform: platform, for: $0, host: request.host) }
        if decisions.contains(where: { $0 == false }) { return false }
        if decisions.allSatisfy({ $0 == true }) { return true }

        let capabilities: String
        switch (request.videoRequested, request.audioRequested) {
        case (true, true): capabilities = "相机和麦克风"
        case (true, false): capabilities = "相机"
        case (false, true): capabilities = "麦克风"
        case (false, false): return false
        }
        let allowed = await confirm(
            title: "允许 \(request.host) 使用\(capabilities)？",
            message: "iOS 可能还会弹出系统权限确认。"
        )
        for permission in requested {
            GPTSitePermissionStore.setDecision(platform: platform, allowed, for: permission, host: request.host)
        }
        return allowed
    }
}

extension GPTBrowserViewController: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    private var isKeyboardVisibleForChrome: Bool {
        view.keyboardLayoutGuide.layoutFrame.height > view.safeAreaInsets.bottom + 20
    }

    @objc fileprivate func handleContentPan(_ recognizer: UIPanGestureRecognizer) {
        guard active,
              MiniChromePreferences.autoCollapseOnScroll(),
              !isAppRailOccupyingChrome,
              !shell.drawerVisible,
              !isKeyboardVisibleForChrome else {
            isPanDrivingToolbar = false
            return
        }

        let t = recognizer.translation(in: geckoView)
        switch recognizer.state {
        case .began:
            contentPanLastY = t.y
            isPanDrivingToolbar = false
        case .changed:
            let stepY = t.y - contentPanLastY
            contentPanLastY = t.y
            // 若 Gecko 合成器已接管本次主文档滚动，避免双通道叠加位移
            guard !didReceiveCompositorScrollInCurrentTouch else { return }
            if abs(t.x) > abs(t.y) * 0.85 { return }
            // 仅在 SPA 内部滚动容器（或无主文档滚动场景）由手势 1:1 连续驱动动态顶栏
            let delta = -stepY
            if let nextOffset = dynamicToolbar.applyInteractiveDelta(delta) {
                isPanDrivingToolbar = true
                shell.applyInteractiveToolbarOffset(nextOffset)
            }
        case .ended, .cancelled, .failed:
            guard isPanDrivingToolbar else { return }
            isPanDrivingToolbar = false
            guard !didReceiveCompositorScrollInCurrentTouch else { return }
            let vy = -recognizer.velocity(in: geckoView).y / 1000
            let targetCollapsed = dynamicToolbar.snapTargetCollapsed(velocityY: vy)
            shell.snapToolbar(collapsed: targetCollapsed, animated: true)
        default:
            isPanDrivingToolbar = false
        }
    }
}

extension GPTBrowserViewController: GeckoViewInteractionDelegate {
    func touchSequenceDidBegin(_ sequenceID: UInt64) {
        didReceiveCompositorScrollInCurrentTouch = false
        isTouchHeldByPage = false
        lastCompositorVelocity = 0
        dynamicToolbar.resetScrollTracking()
        refreshOverlay.beginPan(deviceCategory: 0)
    }

    func touchSequence(
        _ sequenceID: UInt64,
        didResolve inputHandling: GeckoInputHandling,
        scrollableEdges: GeckoScrollableEdges,
        overscrollAxes: GeckoOverscrollAxes,
        isDefaultPrevented: Bool,
        hitsVerticallyScrollableSubframe: Bool
    ) {
        isTouchHeldByPage = isDefaultPrevented || hitsVerticallyScrollableSubframe
    }

    func touchSequenceDidEnd(_ sequenceID: UInt64) {
        refreshOverlay.endPan()
        snapCompositorToolbarIfNeeded()
    }

    func trackpadScrollDidBegin(_ delta: CGPoint, deviceCategory: UInt) {
        didReceiveCompositorScrollInCurrentTouch = false
        refreshOverlay.beginPan(deviceCategory: deviceCategory)
    }

    func trackpadScrollDidUpdate(_ delta: CGPoint) {}

    func trackpadScrollDidEnd() {
        refreshOverlay.endPan()
        snapCompositorToolbarIfNeeded()
    }

    func trackpadScrollDidCancel() {
        refreshOverlay.endPan()
        snapCompositorToolbarIfNeeded()
    }

    func rootOverscrollDidChange(_ overscroll: CGPoint) {
        guard active,
              MiniChromePreferences.pullToRefreshEnabled(),
              !shell.drawerVisible,
              !isKeyboardVisibleForChrome else { return }
        refreshOverlay.updateOverscroll(overscroll)
    }

    func rootOverscrollDidEnd(withVelocity velocity: CGPoint) {
        refreshOverlay.endOverscroll(velocity: velocity)
    }

    func compositorScrollPositionDidChange(
        _ scrollY: Double,
        zoom: Double,
        contentHeight: Double,
        viewportHeight: Double,
        velocity: Double,
        hasSnapPositions: Bool,
        isSmoothScrolling: Bool
    ) {
        let zoomScale = CGFloat(zoom)
        let isZooming = lastZoomScale.map { abs($0 - zoomScale) > 0.001 } ?? false
        defer { lastZoomScale = zoomScale }
        guard !isZooming || abs(zoomScale - 1) < 0.001 else { return }

        let y = CGFloat(scrollY)
        lastCompositorScrollY = y
        lastCompositorVelocity = CGFloat(velocity)

        guard active,
              MiniChromePreferences.autoCollapseOnScroll(),
              !shell.drawerVisible,
              !isAppRailOccupyingChrome,
              !isKeyboardVisibleForChrome else { return }

        didReceiveCompositorScrollInCurrentTouch = true
        if let nextOffset = dynamicToolbar.applyCompositorScroll(
            scrollY: y,
            contentHeight: CGFloat(contentHeight),
            viewportHeight: CGFloat(viewportHeight)
        ) {
            shell.applyInteractiveToolbarOffset(nextOffset)
        }
    }

    func compositorScrollDidEnd() {
        snapCompositorToolbarIfNeeded()
    }

    func allowedEdgeSwipeDirections() -> GeckoEdgeSwipeDirections {
        []
    }

    func edgeSwipeDidBegin(_ direction: GeckoEdgeSwipeDirections) {}
    func edgeSwipeDidChange(_ translation: CGPoint, timestamp: TimeInterval) {}
    func edgeSwipeDidEnd(_ timestamp: TimeInterval) {}
    func edgeSwipeDidCancel() {}

    private func snapCompositorToolbarIfNeeded() {
        guard active,
              MiniChromePreferences.autoCollapseOnScroll(),
              !shell.drawerVisible,
              !isAppRailOccupyingChrome,
              !isKeyboardVisibleForChrome else { return }
        guard !dynamicToolbar.isCollapsed && !dynamicToolbar.isExpanded else { return }
        let targetCollapsed = dynamicToolbar.snapTargetCollapsed(
            velocityY: lastCompositorVelocity,
            scrollY: didReceiveCompositorScrollInCurrentTouch ? lastCompositorScrollY : nil
        )
        shell.snapToolbar(collapsed: targetCollapsed, animated: true)
    }
}

extension GPTBrowserViewController: ScrollDelegate {
    func onScrollChanged(session: GeckoSession, scrollX: Int, scrollY: Int) {
        // 120Hz 合成器滚动已由 GeckoViewInteractionDelegate 接管，避免主线程低频重复触发
    }
}

extension GPTBrowserViewController: ContentDelegate {
    func onPageBackgroundColorChange(session: GeckoSession, color: UIColor) {
        shell.setPageBackgroundColor(color, animated: true)
    }

    func onSlowScript(session: GeckoSession, scriptFileName: String) async -> SlowScriptResponse {
        .resume
    }

    func onTitleChange(session: GeckoSession, title: String) {
        // 节流标题变化触发的历史同步，避免 AI 流式回答期间引发高频跨进程 IPC 风暴
        guard platform.usesEnhancedChatSurface, active, isChat, !original, shell.showsHistory else { return }
        titleRefreshJob?.cancel()
        let job = DispatchWorkItem { [weak self] in
            self?.titleRefreshJob = nil
            self?.scheduleRefresh(immediate: false, requested: false)
        }
        titleRefreshJob = job
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5, execute: job)
    }

    func onCrash(session: GeckoSession) {
        lastHistoryHash = ""
        shell.history.reset()
        shell.setSampledHeaderColor(nil, animated: false)
        dismissWarmSnapshot(animated: false)
        refreshOverlay.reset()
        cancelRefresh()
        cancelPendingPrompts(dismissAlert: true)
        watch?.cancel()
        watch = nil
        progressHideJob?.cancel()
        progressHideJob = nil
        waitingForPaint = true
        lastOrientation = .unknown
        if session.isOpen() {
            geckoView.session = nil
            session.close()
        }
        windowID = ""
        showRecovery()
    }
    func onKill(session: GeckoSession) { onCrash(session: session) }
    func onFirstContentfulPaint(session: GeckoSession) {
        dismissWarmSnapshot(animated: true)
        refreshOverlay.endRefreshingIfNeeded()
        if platform.usesEnhancedChatSurface {
            scheduleRefresh()
        } else {
            scheduleWebAppChromeSync(delay: 0.08, followUp: true)
        }
        spinner.stopAnimating()
        waitingForPaint = false
        watch?.cancel()
        retry.isHidden = true
    }
    func onLoadError(session: GeckoSession, error: WebRequestError) -> String? {
        showRecovery()
        return nil
    }

    func onExternalResponse(session: GeckoSession, response: WebResponse) {
        guard let input = response.body else { return }
        let info = ExternalResponseInfo(response)
        Task {
            guard await confirm(title: "下载附件？", message: info.filename ?? info.mimeType, confirmTitle: "下载"),
                  downloadStore.begin(info) else { input.close(); return }
            let store = downloadStore
            let path = info.localFilePath
            DispatchQueue.global(qos: .utility).async {
                let ok = info.save(input, isCancelled: { store.isCancelled(localFilePath: path) }) { n in
                    DispatchQueue.main.async { _ = store.update(localFilePath: path, bytesReceived: n) }
                }
                DispatchQueue.main.async { store.complete(localFilePath: path, succeeded: ok) }
            }
        }
    }
}

extension GPTBrowserViewController: PromptDelegate {
    func onPrompt(session: GeckoSession, request: PromptRequest) async -> PromptResponse? {
        guard !view.isHidden, view.window != nil else { return nil }
        switch request {
        case .alert(let request):
            return await presentAlertPrompt(request)
        case .button(let request):
            return await presentButtonPrompt(request)
        case .text(let request):
            return await presentTextPrompt(request)
        case .auth(let request):
            return await presentAuthPrompt(request)
        case .beforeUnload(let request):
            return .beforeUnload(allowed: await confirm(
                title: "离开当前页面？",
                message: "未保存的输入可能会丢失。",
                promptId: request.id,
                confirmTitle: "离开"
            ))
        case .folderUpload(let request):
            let detail = request.directoryName.isEmpty
                ? "将向 \(platform.shortTitle) 上传所选文件夹的内容。"
                : "将向 \(platform.shortTitle) 上传「\(request.directoryName)」文件夹的内容。"
            return .folderUpload(allowed: await confirm(
                title: "上传此文件夹？",
                message: detail,
                promptId: request.id,
                confirmTitle: "上传"
            ))
        case .color(let request):
            return .color(request.value)
        case .dateTime(let request):
            return .dateTime(request.value)
        case .file(let request):
            guard presentedViewController == nil else { return nil }
            let picker = GPTFilePicker()
            filePicker = picker
            let result = await picker.present(request: request, from: self)
            filePicker = nil
            return result.map(PromptResponse.files)
        case .choice(let request):
            return await presentChoicePrompt(request)
        case .share(let request):
            guard presentedViewController == nil else { return .share(.failure) }
            var items: [Any] = []
            if !request.text.isEmpty { items.append(request.text) }
            if let url = request.url.flatMap(URL.init(string:)) { items.append(url) }
            let activity = UIActivityViewController(activityItems: items, applicationActivities: nil)
            activity.popoverPresentationController?.sourceView = view
            activity.popoverPresentationController?.sourceRect = CGRect(x: view.bounds.midX, y: view.bounds.midY, width: 1, height: 1)
            present(activity, animated: true)
            return .share(.success)
        }
    }

    func onPromptDismiss(session: GeckoSession, promptId: String) {
        filePicker?.cancel()
        filePicker = nil
        cancelPendingPrompts(matching: promptId.isEmpty ? nil : promptId, dismissAlert: true)
    }

    private func presentAlertPrompt(_ request: AlertPromptRequest) async -> PromptResponse? {
        guard !view.isHidden, view.window != nil, presentedViewController == nil else { return nil }
        let key = request.id.isEmpty ? UUID().uuidString : request.id
        return await withCheckedContinuation { continuation in
            let oneShot = OneShotContinuation(continuation)
            let finish: (PromptResponse?) -> Void = { [weak self] response in
                self?.pendingPromptCancels.removeValue(forKey: key)
                oneShot.resume(returning: response)
            }
            pendingPromptCancels[key] = { oneShot.resume(returning: nil) }
            let alert = UIAlertController(title: request.title, message: request.message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "好", style: .default) { _ in
                finish(.button(0))
            })
            present(alert, animated: true)
        }
    }

    private func presentButtonPrompt(_ request: ButtonPromptRequest) async -> PromptResponse? {
        guard !view.isHidden, view.window != nil, presentedViewController == nil else { return nil }
        let key = request.id.isEmpty ? UUID().uuidString : request.id
        return await withCheckedContinuation { continuation in
            let oneShot = OneShotContinuation(continuation)
            let finish: (PromptResponse?) -> Void = { [weak self] response in
                self?.pendingPromptCancels.removeValue(forKey: key)
                oneShot.resume(returning: response)
            }
            pendingPromptCancels[key] = { oneShot.resume(returning: nil) }
            let alert = UIAlertController(title: request.title, message: request.message, preferredStyle: .alert)
            let titles = request.buttonTitles + request.customButtonTitles
            for (index, title) in titles.enumerated() {
                alert.addAction(UIAlertAction(title: title, style: index == 1 ? .cancel : .default) { _ in
                    finish(.button(index))
                })
            }
            if titles.isEmpty {
                alert.addAction(UIAlertAction(title: "好", style: .default) { _ in
                    finish(.button(0))
                })
            }
            present(alert, animated: true)
        }
    }

    private func presentTextPrompt(_ request: TextPromptRequest) async -> PromptResponse? {
        guard !view.isHidden, view.window != nil, presentedViewController == nil else { return nil }
        let key = request.id.isEmpty ? UUID().uuidString : request.id
        return await withCheckedContinuation { continuation in
            let oneShot = OneShotContinuation(continuation)
            let finish: (PromptResponse?) -> Void = { [weak self] response in
                self?.pendingPromptCancels.removeValue(forKey: key)
                oneShot.resume(returning: response)
            }
            pendingPromptCancels[key] = { oneShot.resume(returning: nil) }
            let alert = UIAlertController(title: request.title, message: request.message, preferredStyle: .alert)
            alert.addTextField { $0.text = request.value }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in
                finish(nil)
            })
            alert.addAction(UIAlertAction(title: "好", style: .default) { _ in
                finish(.text(alert.textFields?.first?.text ?? ""))
            })
            present(alert, animated: true)
        }
    }

    private func presentAuthPrompt(_ request: AuthPromptRequest) async -> PromptResponse? {
        guard !view.isHidden, view.window != nil, presentedViewController == nil else { return nil }
        let key = request.id.isEmpty ? UUID().uuidString : request.id
        return await withCheckedContinuation { continuation in
            let oneShot = OneShotContinuation(continuation)
            let finish: (PromptResponse?) -> Void = { [weak self] response in
                self?.pendingPromptCancels.removeValue(forKey: key)
                oneShot.resume(returning: response)
            }
            pendingPromptCancels[key] = { oneShot.resume(returning: nil) }
            let alert = UIAlertController(title: request.title, message: request.message, preferredStyle: .alert)
            alert.addTextField {
                $0.placeholder = "用户名"
                $0.text = request.username
                $0.textContentType = .username
            }
            alert.addTextField {
                $0.placeholder = "密码"
                $0.text = request.password
                $0.isSecureTextEntry = true
                $0.textContentType = .password
            }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in
                finish(nil)
            })
            alert.addAction(UIAlertAction(title: "登录", style: .default) { _ in
                finish(.auth(
                    username: alert.textFields?[0].text ?? "",
                    password: alert.textFields?[1].text ?? ""
                ))
            })
            present(alert, animated: true)
        }
    }

    private func presentChoicePrompt(_ request: SelectPromptRequest) async -> PromptResponse? {
        guard !view.isHidden, view.window != nil, presentedViewController == nil else { return nil }
        let choices = request.choices.flatMap { $0.items ?? [$0] }.filter { !$0.separator && !$0.disabled }
        let key = request.id.isEmpty ? UUID().uuidString : request.id
        return await withCheckedContinuation { continuation in
            let oneShot = OneShotContinuation(continuation)
            let finish: (PromptResponse?) -> Void = { [weak self] response in
                self?.pendingPromptCancels.removeValue(forKey: key)
                self?.popoverProxy = nil
                oneShot.resume(returning: response)
            }
            pendingPromptCancels[key] = { oneShot.resume(returning: nil) }
            let alert = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
            for choice in choices {
                alert.addAction(UIAlertAction(title: choice.label, style: .default) { _ in
                    finish(.choices([choice.id]))
                })
            }
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in
                finish(nil)
            })
            if let popover = alert.popoverPresentationController {
                popover.sourceView = geckoView
                popover.sourceRect = request.anchor.rect ?? geckoView.bounds
                let proxy = PopoverDismissProxy()
                proxy.onDismiss = { finish(nil) }
                popoverProxy = proxy
                popover.delegate = proxy
            }
            present(alert, animated: true)
        }
    }
}
