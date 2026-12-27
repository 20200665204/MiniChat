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
        userAgentMode: 0,
        viewportMode: 0
    )
}

private func makeInitialSession(_ configuration: GPTUserAgentConfiguration) -> GeckoSession {
    return GeckoSession(
        settings: GeckoSessionSettings(
            websiteMode: makeWebsiteModeSetting(for: configuration),
            pageZoom: .default,
            language: LanguageSetting(codes: ["zh-CN", "zh", "en"])
        )
    )
}

@MainActor
final class GPTBrowserViewController: UIViewController {
    private let geckoView = GeckoView()
    private let shell: ChatShell
    private var windowID = ""
    private var revision = 0
    private var refreshJob: DispatchWorkItem?
    private var original = false
    private var isChat: Bool { platform.chatPath(currentURL) != nil }
    private let progressView = UIProgressView(progressViewStyle: .bar)
    let platform: ChatPlatform
    var switchPlatform: ((ChatPlatform) -> Void)?
    private let policy: GPTNavigationPolicy
    private let userAgentPolicy: GPTUserAgentPolicy
    private var active = false
    private var didStart = false
    private var lastOrientation: UIInterfaceOrientation = .unknown
    private let selectionController = GPTSelectionController()
    private let session: GeckoSession
    private let downloadStore = GPTDownloadStore.shared
    private var filePicker: GPTFilePicker?
    private var authenticationFlowActive = false
    private var activeUserAgentConfiguration: GPTUserAgentConfiguration
    private var currentURL: URL
    init(platform: ChatPlatform) {
        self.platform = platform
        policy = GPTNavigationPolicy(platform)
        let agent = GPTUserAgentPolicy(device: UIDevice.current.userInterfaceIdiom == .pad ? .tablet : .phone)
        let url = platform.initialURL(reachedChatHome: UserDefaults.standard.bool(forKey: "MiniChat.didReachHome"))
        let initial = agent.configuration(for: url, geckoVersion: GeckoRuntime.version)
        shell = ChatShell(platform: platform, device: agent.device)
        userAgentPolicy = agent
        activeUserAgentConfiguration = initial
        session = makeInitialSession(initial)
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
        shell.onBack = { [weak self] in self?.goBack() }
        shell.history.settings = { [weak self] in self?.showSettings() }
        shell.history.newChat = { [weak self] in self?.newChat() }
        shell.history.website = { [weak self] in self?.setOriginal(true, history: true) }
        shell.history.refresh = { [weak self] in self?.requestPage() }
        shell.history.select = { [weak self] in self?.openChat($0) }
        shell.setChat(isChat)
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
        view.keyboardLayoutGuide.followsUndockedKeyboard = false
        shell.install(in: view, page: geckoView)
        NSLayoutConstraint.activate([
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

    // The host keeps both pages alive. Only the visible one may start or
    // notify Gecko, and only after UIKit has assigned the real viewport.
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

    private func setOriginal(_ value: Bool, history: Bool = false) {
        original = value
        shell.closeDrawer()
        shell.setChat(!original && isChat)
        requestPage(history: history)
    }

    private func scheduleRefresh() {
        refreshJob?.cancel()
        guard active, isChat, !original else { return }
        let task = DispatchWorkItem { [weak self] in self?.requestPage() }
        refreshJob = task
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.75, execute: task)
    }

    // Query only the selected top-level browsing context. Never send page
    // content to a service or store conversation names on disk.
    private func requestPage(history: Bool = false) {
        guard active, session.isOpen(), !windowID.isEmpty else { return }
        revision += 1
        let token = revision
        let url = currentURL
        let enabled = !original && isChat
        let list = enabled && shell.showsHistory
        let dispatcher = GeckoEventDispatcherWrapper.lookup(byName: "chat-" + windowID)
        let message: [String: Any?] = ["enabled": enabled, "list": list, "history": history]
        Task { [weak self] in
            let response = try? await dispatcher.query(type: "MiniChat:Surface", message: message)
            guard let self, self.active, token == self.revision, self.currentURL == url,
                  list, let result = response as? String, let bytes = result.data(using: .utf8),
                  let rows = try? JSONDecoder().decode([[String:String]].self, from: bytes)
            else { return }
            let links = self.platform.links(rows, on: url)
            self.shell.history.update(links, current: self.platform.threadURL(url, on: url))
        }
    }

    private func configureSession() {
        session.navigationDelegate = self
        session.progressDelegate = self
        session.contentDelegate = self
        session.permissionDelegate = self
        session.promptDelegate = self
        session.selectionActionDelegate = selectionController
        let initialURL = platform.initialURL(reachedChatHome: UserDefaults.standard.bool(forKey: "MiniChat.didReachHome"))
        currentURL = initialURL
        updateUserAgent(for: initialURL)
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

    @objc private func reloadPage() {
        if !session.isOpen() { configureSession(); return }
        startWatchdog()
        session.reload()
    }

    @objc private func showDownloads() {
        let downloads = GPTDownloadsViewController(store: downloadStore)
        let navigation = UINavigationController(rootViewController: downloads)
        present(navigation, animated: true)
    }

    @objc private func downloadsDidChange() {
        updateDownloadsItem()
    }

    private func updateDownloadsItem() {
        let summary = downloadStore.summary()
        let highlighted = summary.activeCount > 0 || summary.hasUnviewedCompletedDownloads
        shell.setDownloads(highlighted)
    }

    private var watch: DispatchWorkItem?
    private var waitingForPaint = true
    private lazy var retry: UIButton = {
        var cfg = UIButton.Configuration.filled()
        cfg.title = "重新打开 \(platform.title)"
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

    func activate(_ active: Bool) {
        self.active = active
        if !active {
            revision += 1
            refreshJob?.cancel()
            shell.closeDrawer()
            shell.history.reset()
            viewIfLoaded?.endEditing(true)
            lastOrientation = .unknown
        }
        if session.isOpen() {
            session.setActive(active)
            session.setFocused(active)
        }
        if active {
            view.setNeedsLayout()
            view.layoutIfNeeded()
            syncViewport()
            if isChat { requestPage(); scheduleRefresh() }
        }
    }

    private func startWatchdog() {
        watch?.cancel()
        retry.isHidden = true
        waitingForPaint = true
        let w = DispatchWorkItem { [weak self] in
            guard self?.waitingForPaint == true else { return }
            self?.showRecovery()
        }
        watch = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 18, execute: w)
    }

    private func showRecovery() {
        retry.isHidden = false
        progressView.isHidden = true
    }

    @objc private func returnHome() {
        guard session.isOpen() else { configureSession(); return }
        startWatchdog()
        session.load(platform.homeURL.absoluteString)
    }

    @objc private func showSettings() {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        shell.closeDrawer()
        view.endEditing(true)
        let alert = UIAlertController(title: "MiniChat " + version, message: currentURL.host ?? platform.title, preferredStyle: .actionSheet)
        if let pop = alert.popoverPresentationController {
            pop.sourceView = view
            pop.sourceRect = CGRect(x: view.bounds.midX - 1, y: view.safeAreaInsets.top + 42, width: 2, height: 2)
        }
        if shell.canGoBack {
            alert.addAction(UIAlertAction(title: "返回上一页", style: .default) { [weak self] _ in self?.goBack() })
        }
        if isChat {
            alert.addAction(UIAlertAction(title: original ? "恢复 MiniChat 界面" : "网站原貌与模型选择", style: .default) { [weak self] _ in
                guard let self else { return }
                self.setOriginal(!self.original)
            })
        }
        alert.addAction(UIAlertAction(title: platform.title + " 新对话", style: .default) { [weak self] _ in self?.newChat() })
        alert.addAction(UIAlertAction(title: "登录 " + platform.title, style: .default) { [weak self] _ in
            guard let self else { return }
            guard self.session.isOpen() else { self.configureSession(); return }
            self.authenticationFlowActive = true
            self.startWatchdog()
            self.session.load(self.platform.loginURL.absoluteString)
        })
        alert.addAction(UIAlertAction(title: "刷新当前页面", style: .default) { [weak self] _ in self?.reloadPage() })
        alert.addAction(UIAlertAction(title: "查看下载", style: .default) { [weak self] _ in self?.showDownloads() })
        alert.addAction(UIAlertAction(title: "查看更新", style: .default) { _ in MiniUpdates.openReleases() })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        present(alert, animated: true)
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
            geckoVersion: GeckoRuntime.version
        )
        guard configuration != activeUserAgentConfiguration else { return }
        activeUserAgentConfiguration = configuration

        let currentSettings = session.settings
        session.updateSettings(
            GeckoSessionSettings(
                websiteMode: makeWebsiteModeSetting(for: configuration),
                pageZoom: currentSettings.pageZoom,
                language: currentSettings.language
            )
        )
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

    private func confirm(title: String, message: String?) async -> Bool {
        guard !view.isHidden, view.window != nil, presentedViewController == nil else { return false }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in
                continuation.resume(returning: false)
            })
            alert.addAction(UIAlertAction(title: "允许", style: .default) { _ in
                continuation.resume(returning: true)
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
        if !isChat || platform.startPage(from: previous) != platform.startPage(from: url) {
            shell.history.reset()
        }
        shell.setChat(isChat && !original)
        requestPage()
        scheduleRefresh()
        if platform == .chatGPT, url.host == "chatgpt.com", url.path.isEmpty || url.path == "/" || url.path.hasPrefix("/c/") {
            UserDefaults.standard.set(true, forKey: "MiniChat.didReachHome")
        }
        updateUserAgent(for: url)
        if policy.completesAuthenticationFlow(url) {
            authenticationFlowActive = false
        }
    }

    func onCanGoBack(session: GeckoSession, canGoBack: Bool) {
        shell.canGoBack = canGoBack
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
        revision += 1
        refreshJob?.cancel()
        shell.history.reset()
        if waitingForPaint { startWatchdog() }
        progressView.isHidden = false
        progressView.progress = 0.05
    }

    func onProgressChange(session: GeckoSession, progress: Int) {
        progressView.setProgress(Float(progress) / 100, animated: true)
    }

    func onPageStop(session: GeckoSession, success: Bool) {
        if success { requestPage(); scheduleRefresh() }
        if !success && waitingForPaint { showRecovery() }
        progressView.setProgress(1, animated: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
            self?.progressView.isHidden = true
            self?.progressView.progress = 0
        }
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
            if let allowed = GPTSitePermissionStore.decision(platform: platform,
                for: requestedPermission,
                host: host
            ) {
                let value: ContentPermission.Value = allowed ? .allow : .deny
                PermissionDelegate.setPermission(permission, value: value)
                return value
            }
            let allowed = await confirm(
                title: "Allow \(host)?",
                message: "当前 " + platform.title + " 页面请求使用此权限。"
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
        case (true, true): capabilities = "camera and microphone"
        case (true, false): capabilities = "camera"
        case (false, true): capabilities = "microphone"
        case (false, false): return false
        }
        let allowed = await confirm(
            title: "Allow \(request.host) to use the \(capabilities)?",
            message: "iOS may show an additional system permission prompt."
        )
        for permission in requested {
            GPTSitePermissionStore.setDecision(platform: platform, allowed, for: permission, host: request.host)
        }
        return allowed
    }
}

extension GPTBrowserViewController: ContentDelegate {
    func onSlowScript(session: GeckoSession, scriptFileName: String) async -> SlowScriptResponse {
        .resume
    }

    func onTitleChange(session: GeckoSession, title: String) {
        scheduleRefresh()
    }

    func onCrash(session: GeckoSession) {
        shell.history.reset()
        revision += 1
        session.close()
        showRecovery()
    }
    func onKill(session: GeckoSession) { onCrash(session: session) }
    func onFirstContentfulPaint(session: GeckoSession) {
        requestPage()
        scheduleRefresh()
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
            guard await confirm(title: "下载附件？", message: info.filename ?? info.mimeType),
                  downloadStore.begin(info) else { input.close(); return }
            let store = downloadStore
            DispatchQueue.global(qos: .utility).async {
                let ok = info.save(input) { n in
                    DispatchQueue.main.async { _ = store.update(localFilePath: info.localFilePath, bytesReceived: n) }
                }
                DispatchQueue.main.async { store.complete(localFilePath: info.localFilePath, succeeded: ok) }
            }
        }
    }
}

extension GPTBrowserViewController: PromptDelegate {
    func onPrompt(session: GeckoSession, request: PromptRequest) async -> PromptResponse? {
        guard !view.isHidden, view.window != nil else { return nil }
        switch request {
        case .alert(let request):
            _ = await confirm(title: request.title, message: request.message)
            return .button(0)
        case .button(let request):
            return await presentButtonPrompt(request)
        case .text(let request):
            return await presentTextPrompt(request)
        case .auth(let request):
            return await presentAuthPrompt(request)
        case .beforeUnload:
            return .beforeUnload(allowed: await confirm(title: "离开当前页面？", message: "未保存的输入可能会丢失。"))
        case .folderUpload:
            return .folderUpload(allowed: await confirm(
                title: "Upload this folder?",
                message: "将向 " + platform.title + " 上传所选文件夹的内容。"
            ))
        case .color(let request):
            return .color(request.value)
        case .dateTime(let request):
            return .dateTime(request.value)
        case .file(let request):
            let picker = GPTFilePicker()
            filePicker = picker
            let result = await picker.present(request: request, from: self)
            filePicker = nil
            return result.map(PromptResponse.files)
        case .choice(let request):
            return await presentChoicePrompt(request)
        case .share(let request):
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
        presentedViewController?.dismiss(animated: false)
    }

    private func presentButtonPrompt(_ request: ButtonPromptRequest) async -> PromptResponse? {
        await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: request.title, message: request.message, preferredStyle: .alert)
            let titles = request.buttonTitles + request.customButtonTitles
            for (index, title) in titles.enumerated() {
                alert.addAction(UIAlertAction(title: title, style: index == 1 ? .cancel : .default) { _ in
                    continuation.resume(returning: .button(index))
                })
            }
            if titles.isEmpty {
                alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
                    continuation.resume(returning: .button(0))
                })
            }
            present(alert, animated: true)
        }
    }

    private func presentTextPrompt(_ request: TextPromptRequest) async -> PromptResponse? {
        await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: request.title, message: request.message, preferredStyle: .alert)
            alert.addTextField { $0.text = request.value }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
                continuation.resume(returning: nil)
            })
            alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in
                continuation.resume(returning: .text(alert.textFields?.first?.text ?? ""))
            })
            present(alert, animated: true)
        }
    }

    private func presentAuthPrompt(_ request: AuthPromptRequest) async -> PromptResponse? {
        await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: request.title, message: request.message, preferredStyle: .alert)
            alert.addTextField {
                $0.placeholder = "Username"
                $0.text = request.username
                $0.textContentType = .username
            }
            alert.addTextField {
                $0.placeholder = "Password"
                $0.text = request.password
                $0.isSecureTextEntry = true
                $0.textContentType = .password
            }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
                continuation.resume(returning: nil)
            })
            alert.addAction(UIAlertAction(title: "Sign In", style: .default) { _ in
                continuation.resume(returning: .auth(
                    username: alert.textFields?[0].text ?? "",
                    password: alert.textFields?[1].text ?? ""
                ))
            })
            present(alert, animated: true)
        }
    }

    private func presentChoicePrompt(_ request: SelectPromptRequest) async -> PromptResponse? {
        let choices = request.choices.flatMap { $0.items ?? [$0] }.filter { !$0.separator && !$0.disabled }
        return await withCheckedContinuation { continuation in
            let alert = UIAlertController(title: nil, message: nil, preferredStyle: .actionSheet)
            for choice in choices {
                alert.addAction(UIAlertAction(title: choice.label, style: .default) { _ in
                    continuation.resume(returning: .choices([choice.id]))
                })
            }
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in
                continuation.resume(returning: nil)
            })
            if let popover = alert.popoverPresentationController {
                popover.sourceView = geckoView
                popover.sourceRect = request.anchor.rect ?? geckoView.bounds
            }
            present(alert, animated: true)
        }
    }
}
