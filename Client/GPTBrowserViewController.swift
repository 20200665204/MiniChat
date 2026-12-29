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
    private let shell: ChatShell
    private var windowID = ""
    private var revision = 0
    private var refreshJob: DispatchWorkItem?
    private var webAppChromeJob: DispatchWorkItem?
    private var progressHideJob: DispatchWorkItem?
    private var pendingPromptCancels: [String: () -> Void] = [:]
    private var popoverProxy: PopoverDismissProxy?
    private var original = false
    private var automaticHistory = false
    private var userRequested = false
    private let spinner = UIActivityIndicatorView(style: .medium)
    private var isChat: Bool { platform.usesEnhancedChatSurface && platform.chatPath(currentURL) != nil }
    private let progressView = UIProgressView(progressViewStyle: .bar)
    let platform: ChatPlatform
    var switchPlatform: ((ChatPlatform) -> Void)?
    var swipeSwitchHotPlatform: ((Int) -> Bool)?
    var hotPlatformsProvider: (() -> [ChatPlatform])?
    var poolCapacityProvider: (() -> Int)?
    var releaseBackgroundSessionsHandler: (() -> Void)?
    var toggleAppRailHandler: ((Bool) -> Void)?
    var onChromeStateChanged: (() -> Void)?

    private let policy: GPTNavigationPolicy
    private let userAgentPolicy: GPTUserAgentPolicy
    private var prefersDesktopMode: Bool
    private var pageZoomLevel: Int
    private var scrollCollapseTracker = MiniScrollCollapseTracker()
    private var contentPanAnchorY: CGFloat = 0
    private var contentPanLastY: CGFloat = 0
    private var didTriggerCollapseInCurrentPan = false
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
        shell.onHeaderCollapsedChanged = { [weak self] _ in self?.scrollCollapseTracker.reset() }
        shell.onHistoryVisibilityChanged = { [weak self] in self?.onChromeStateChanged?() }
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
        session.close()
    }

    private func configureLayout() {
        geckoView.translatesAutoresizingMaskIntoConstraints = false
        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.isHidden = true
        view.addSubview(geckoView)
        view.addSubview(progressView)
        geckoView.clipsToBounds = true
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
        shell.install(in: view, page: geckoView)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: geckoView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: geckoView.centerYAnchor),
            progressView.topAnchor.constraint(equalTo: geckoView.topAnchor),
            progressView.leadingAnchor.constraint(equalTo: geckoView.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: geckoView.trailingAnchor)
        ])
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        let frame = view.bounds.inset(by: view.safeAreaInsets)
        let wasVisible = shell.showsHistory
        shell.layout(width: frame.width, height: frame.height)
        if !wasVisible && shell.showsHistory { scheduleRefresh() }
        if wasVisible != shell.showsHistory { onChromeStateChanged?() }
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        shell.refreshAppearanceForTraitChange()
    }

    func syncHotPlatforms(_ platforms: [ChatPlatform]) {
        shell.hotPlatforms = platforms
    }

    func setAppRailState(occupyingChrome: Bool, canShowRail: Bool) {
        isAppRailOccupyingChrome = occupyingChrome
        scrollCollapseTracker.reset()
        shell.setAppRailState(occupyingChrome: occupyingChrome, canShowRail: canShowRail)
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
        let message: [String: Any?] = ["enabled": enabled, "list": list, "history": openingWebsite,
                                       "path": platform.chatPath(url) ?? ""]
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
            if state == .signin { self.shell.history.reset() }
            if list && (!self.shell.showsHistory || (drawer && !self.shell.drawerVisible)) { return }
            let links = self.platform.links(reply?.rows ?? [], on: url)
            if list && !links.isEmpty {
                self.shell.history.update(links, current: self.platform.threadURL(url, on: url))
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
        scrollCollapseTracker.reset()
        session.navigationDelegate = self
        session.progressDelegate = self
        session.contentDelegate = self
        session.scrollDelegate = self
        session.permissionDelegate = self
        session.promptDelegate = self
        session.selectionActionDelegate = selectionController
        let initialURL = pendingLoadURL ?? resumeURL ?? platform.initialURL()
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
        lastOrientation = .unknown
        syncOrientation()
        startWatchdog()
        session.load(initialURL.absoluteString)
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
        let summary = downloadStore.summary()
        let highlighted = summary.activeCount > 0 || summary.hasUnviewedCompletedDownloads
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
                syncViewport()
            }
            return
        }
        self.active = active
        if !active {
            cancelRefresh()
            shell.closeDrawer()
            if clearHistory {
                shell.history.reset()
            } else {
                shell.history.setPrivacyRedacted(true)
            }
            viewIfLoaded?.endEditing(true)
            lastOrientation = .unknown
        }
        if session.isOpen() {
            session.setActive(active)
            session.setFocused(active)
        }
        if active {
            scrollCollapseTracker.reset()
            shell.history.setPrivacyRedacted(false)
            view.setNeedsLayout()
            view.layoutIfNeeded()
            syncViewport()
            setNeedsStatusBarAppearanceUpdate()
            onChromeStateChanged?()
            if isChat && !waitingForPaint {
                scheduleRefresh()
            } else if !platform.usesEnhancedChatSurface && !waitingForPaint {
                scheduleWebAppChromeSync(delay: 0.08, followUp: false)
            }
        }
    }

    func suspendForMemoryPressure() {
        guard !active else { return }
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
        shell.closeDrawer()
        shell.history.reset()
        shell.setPageBackgroundColor(nil, animated: false)
        shell.setSampledHeaderColor(nil, animated: false)
        scrollCollapseTracker.reset()
        if !platform.usesEnhancedChatSurface {
            resumeURL = platform.safeResumeURL(from: currentURL)
        }
        if session.isOpen() {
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
                        prefersAppRail: false,
                        keepAwake: false,
                        isInChat: false,
                        isOriginalSite: false,
                        hotPlatforms: [],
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
                    prefersAppRail: MiniChromePreferences.prefersAppRail(),
                    keepAwake: MiniIdleTimerCoordinator.shared.isUserKeepAwakeEnabled,
                    isInChat: self.isChat,
                    isOriginalSite: self.original,
                    hotPlatforms: self.hotPlatformsProvider?() ?? [self.platform],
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
                self?.scrollCollapseTracker.reset()
            },
            onToggleAppRail: { [weak self] enabled in
                self?.toggleAppRailHandler?(enabled)
            },
            onToggleKeepAwake: { enabled in
                MiniIdleTimerCoordinator.shared.setUserKeepAwake(enabled)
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
        scrollCollapseTracker.reset()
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
        scrollCollapseTracker.reset()
        progressHideJob?.cancel()
        progressHideJob = nil
        shell.history.reset()
        if waitingForPaint { startWatchdog() }
        progressView.isHidden = false
        progressView.progress = 0.05
    }

    func onProgressChange(session: GeckoSession, progress: Int) {
        progressView.setProgress(Float(progress) / 100, animated: true)
    }

    func onPageStop(session: GeckoSession, success: Bool) {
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

    @objc fileprivate func handleContentPan(_ recognizer: UIPanGestureRecognizer) {
        guard active,
              MiniChromePreferences.autoCollapseOnScroll(),
              !isAppRailOccupyingChrome,
              !shell.drawerVisible else { return }

        // 软键盘弹起时不触发手势自动折叠，避免调整输入框或光标时顶栏跳动
        let keyboardVisible = view.keyboardLayoutGuide.layoutFrame.height > view.safeAreaInsets.bottom + 20
        guard !keyboardVisible else { return }

        let t = recognizer.translation(in: geckoView)
        switch recognizer.state {
        case .began:
            contentPanAnchorY = t.y
            contentPanLastY = t.y
            didTriggerCollapseInCurrentPan = false
        case .changed:
            let stepY = t.y - contentPanLastY
            contentPanLastY = t.y
            if abs(t.x) > abs(t.y) * 0.85 { return }

            // 连续拖拽中途明显反向时重置锚点，允许一次触摸先收起再下拉呼出
            let currentDelta = t.y - contentPanAnchorY
            if (currentDelta < -12 && stepY > 8) || (currentDelta > 12 && stepY < -8) {
                contentPanAnchorY = t.y
                didTriggerCollapseInCurrentPan = false
                return
            }
            guard !didTriggerCollapseInCurrentPan else { return }
            let vy = recognizer.velocity(in: geckoView).y
            if !shell.isCollapsed && currentDelta <= -48 && vy < -60 {
                didTriggerCollapseInCurrentPan = true
                shell.setHeaderCollapsed(true, animated: true, persist: false)
            } else if shell.isCollapsed && currentDelta >= 42 && vy > 60 {
                didTriggerCollapseInCurrentPan = true
                shell.setHeaderCollapsed(false, animated: true, persist: false)
            }
        default:
            didTriggerCollapseInCurrentPan = false
        }
    }
}

extension GPTBrowserViewController: ScrollDelegate {
    func onScrollChanged(session: GeckoSession, scrollX: Int, scrollY: Int) {
        guard active,
              MiniChromePreferences.autoCollapseOnScroll(),
              !shell.drawerVisible,
              !isAppRailOccupyingChrome else { return }
        if let shouldCollapse = scrollCollapseTracker.update(scrollY: scrollY, isCollapsed: shell.isCollapsed) {
            shell.setHeaderCollapsed(shouldCollapse, animated: true, persist: false)
        }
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
        scheduleRefresh()
    }

    func onCrash(session: GeckoSession) {
        shell.history.reset()
        shell.setSampledHeaderColor(nil, animated: false)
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
