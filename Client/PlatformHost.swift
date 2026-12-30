// SPDX-License-Identifier: GPL-3.0
import UIKit

@MainActor
final class PlatformHost: UIViewController {
    private let device: ChatDevice = UIDevice.current.userInterfaceIdiom == .pad ? .tablet : .phone
    private let appRail = MiniAppRailView()
    private let contentContainer = UIView()
    private var railWidthConstraint: NSLayoutConstraint!
    private var pages: [ChatPlatform: GPTBrowserViewController] = [:]
    private var pool = SessionPoolTracker(capacity: MiniChromePreferences.sessionPoolCapacity())
    private var selected: ChatPlatform?
    private var pendingDeepLink: URL?
    private var canShowAppRail = false
    private var isAppRailActive = false
    private var backgroundPersistTask: UIBackgroundTaskIdentifier = .invalid

    override var childForStatusBarStyle: UIViewController? {
        selected.flatMap { pages[$0] }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        MiniRuntimeTuning.applyOnce()
        DispatchQueue.global(qos: .utility).async {
            GPTFilePicker.cleanupStaleUploads()
        }
        configureLayout()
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

    private func configureLayout() {
        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(appRail)
        view.addSubview(contentContainer)

        railWidthConstraint = appRail.widthAnchor.constraint(equalToConstant: 0)
        NSLayoutConstraint.activate([
            appRail.topAnchor.constraint(equalTo: view.topAnchor),
            appRail.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            appRail.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor),
            railWidthConstraint,

            contentContainer.topAnchor.constraint(equalTo: view.topAnchor),
            contentContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            contentContainer.leadingAnchor.constraint(equalTo: appRail.trailingAnchor),
            contentContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor),
        ])
        appRail.isHidden = true

        appRail.onSelectPlatform = { [weak self] platform in
            self?.select(platform)
        }
        appRail.onToggleHistory = { [weak self] in
            self?.currentPage()?.toggleHistoryFromRail()
        }
        appRail.onBackOrHome = { [weak self] in
            self?.currentPage()?.performBackOrHomeFromRail()
        }
        appRail.onReload = { [weak self] in
            self?.currentPage()?.reloadFromRail()
        }
        appRail.onCollapseRail = { [weak self] in
            self?.setAppRailEnabled(false, animated: true)
        }
        appRail.quickMenuProvider = { [weak self] in
            self?.currentPage()?.buildQuickActionsMenu() ?? UIMenu()
        }
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        updateAppRailLayout(animated: false)
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        _ = pool.evictBackground(keeping: selected)
        for (platform, controller) in pages where platform != selected {
            controller.suspendForMemoryPressure(clearWarmSnapshot: true)
        }
        broadcastHotState()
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
        if let current = currentPage(), current.presentedViewController != nil {
            current.dismiss(animated: false)
        }
        select(link.platform, targetURL: link.targetURL, force: true)
        return true
    }

    private func currentPage() -> GPTBrowserViewController? {
        selected.flatMap { pages[$0] }
    }

    private func setAppRailEnabled(_ enabled: Bool, animated: Bool) {
        MiniChromePreferences.setPrefersAppRail(enabled)
        updateAppRailLayout(animated: animated)
    }

    private func updateAppRailLayout(animated: Bool) {
        let safeWidth = view.bounds.inset(by: view.safeAreaInsets).width
        guard safeWidth > 0 else { return }
        let nextCanShow = device.canShowAppRail(width: safeWidth)
        let nextActive = nextCanShow && MiniChromePreferences.prefersAppRail()
        guard nextCanShow != canShowAppRail || nextActive != isAppRailActive else { return }
        canShowAppRail = nextCanShow
        isAppRailActive = nextActive

        let apply = {
            self.railWidthConstraint.constant = nextActive ? ChatDevice.appRailWidth : 0
            self.appRail.isHidden = !nextActive
            for page in self.pages.values {
                page.setAppRailState(occupyingChrome: nextActive, canShowRail: nextCanShow)
            }
            self.refreshAppRail()
        }

        if animated && !UIAccessibility.isReduceMotionEnabled {
            if nextActive { appRail.isHidden = false }
            UIView.animate(
                withDuration: 0.24,
                delay: 0,
                usingSpringWithDamping: 0.9,
                initialSpringVelocity: 0.2,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                apply()
                self.view.layoutIfNeeded()
            }
        } else {
            apply()
        }
    }

    private func swipeSwitchHot(step: Int) -> Bool {
        guard let current = selected,
              let target = pool.hotNeighbor(from: current, step: step) else {
            return false
        }
        select(target)
        return true
    }

    private func quickSwitchPreviousHot() -> Bool {
        guard let current = selected,
              let target = pool.previousHot(from: current) else {
            return false
        }
        select(target)
        return true
    }

    private func updatePoolCapacity(_ newCapacity: Int) {
        MiniChromePreferences.setSessionPoolCapacity(newCapacity)
        let evicted = pool.setCapacity(MiniChromePreferences.sessionPoolCapacity(), keeping: selected)
        for dropped in evicted where dropped != selected {
            pages[dropped]?.suspendForMemoryPressure()
        }
        broadcastHotState()
    }

    private func releaseBackgroundSessions() {
        _ = pool.evictBackground(keeping: selected)
        for (platform, controller) in pages where platform != selected {
            controller.suspendForMemoryPressure()
        }
        broadcastHotState()
    }

    private func warmPlatformsList() -> [ChatPlatform] {
        ChatPlatform.allCases.filter { platform in
            !pool.isHot(platform) && pages[platform]?.hasWarmRestorationData == true
        }
    }

    func prepareForBackground() {
        guard backgroundPersistTask == .invalid else { return }
        let controllers = Array(pages.values)
        backgroundPersistTask = UIApplication.shared.beginBackgroundTask(withName: "MiniChatSessionPersist") { [weak self] in
            self?.endBackgroundPersistTask()
        }
        Task { @MainActor [weak self] in
            defer { self?.endBackgroundPersistTask() }
            for controller in controllers {
                await controller.flushSessionStateForBackground()
            }
        }
    }

    private func endBackgroundPersistTask() {
        guard backgroundPersistTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(backgroundPersistTask)
        backgroundPersistTask = .invalid
    }

    private func broadcastHotState() {
        let hot = pool.activeOrder
        for page in pages.values {
            page.syncHotPlatforms(hot)
        }
        refreshAppRail()
    }

    private func refreshAppRail() {
        let page = currentPage()
        appRail.update(
            selected: selected,
            hotPlatforms: pool.activeOrder,
            showsHistoryButton: page?.railShowsHistoryButton ?? false,
            historyActive: page?.railHistoryActive ?? false,
            canGoBack: page?.railCanGoBack ?? false,
            showsHomeWhenNoBack: page?.railShowsHomeWhenNoBack ?? false,
            hasDownloads: page?.railHasDownloadsBadge ?? false
        )
    }

    private func select(_ platform: ChatPlatform, targetURL: URL? = nil, force: Bool = false) {
        guard force || presentedViewController == nil else { return }

        if selected == platform {
            if let targetURL {
                pages[platform]?.openTrustedURL(targetURL)
            }
            return
        }

        MiniRuntimeTuning.preconnect(platform: platform)

        if let old = currentPage() {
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
            next.swipeSwitchHotPlatform = { [weak self] in self?.swipeSwitchHot(step: $0) ?? false }
            next.quickSwitchPreviousHotPlatform = { [weak self] in self?.quickSwitchPreviousHot() ?? false }
            next.hotPlatformsProvider = { [weak self] in self?.pool.activeOrder ?? [] }
            next.warmPlatformsProvider = { [weak self] in self?.warmPlatformsList() ?? [] }
            next.poolCapacityProvider = { [weak self] in self?.pool.capacity ?? 2 }
            next.changePoolCapacityHandler = { [weak self] in self?.updatePoolCapacity($0) }
            next.releaseBackgroundSessionsHandler = { [weak self] in self?.releaseBackgroundSessions() }
            next.toggleAppRailHandler = { [weak self] enabled in self?.setAppRailEnabled(enabled, animated: true) }
            next.onChromeStateChanged = { [weak self] in self?.refreshAppRail() }

            addChild(next)
            next.view.translatesAutoresizingMaskIntoConstraints = false
            contentContainer.addSubview(next.view)
            NSLayoutConstraint.activate([
                next.view.topAnchor.constraint(equalTo: contentContainer.topAnchor),
                next.view.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor),
                next.view.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor),
                next.view.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor),
            ])
            next.didMove(toParent: self)
            next.setAppRailState(occupyingChrome: isAppRailActive, canShowRail: canShowAppRail)
        }

        selected = platform
        broadcastHotState()
        if let targetURL {
            next.openTrustedURL(targetURL)
        }
        next.view.isHidden = false
        next.view.accessibilityElementsHidden = false
        contentContainer.bringSubviewToFront(next.view)
        next.activate(true)
        setNeedsStatusBarAppearanceUpdate()
        UserDefaults.standard.set(platform.rawValue, forKey: ChatPlatform.lastKey)
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }

    func activate(_ active: Bool) {
        if let selected { pages[selected]?.activate(active) }
    }
}
