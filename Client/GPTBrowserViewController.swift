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

private func makeInitialSession(_ platform: ChatPlatform) -> GeckoSession {
    let configuration = GPTUserAgentPolicy().configuration(
        for: platform.homeURL,
        geckoVersion: GeckoRuntime.version
    )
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
    private let toolbar = UIToolbar()
    private let progressView = UIProgressView(progressViewStyle: .bar)
    let platform: ChatPlatform
    var switchPlatform: ((ChatPlatform) -> Void)?
    private let policy: GPTNavigationPolicy
    private let userAgentPolicy = GPTUserAgentPolicy()
    private let selectionController = GPTSelectionController()
    private let session: GeckoSession
    private let downloadStore = GPTDownloadStore.shared
    private var geckoTopConstraint: NSLayoutConstraint?
    private var geckoBottomConstraint: NSLayoutConstraint?
    private var focusedInputOffset: CGFloat = 0
    private var filePicker: GPTFilePicker?
    private var authenticationFlowActive = false
    private lazy var activeUserAgentConfiguration = GPTUserAgentPolicy().configuration(
        for: platform.homeURL,
        geckoVersion: GeckoRuntime.version
    )
    private var currentURL: URL
    init(platform: ChatPlatform) {
        self.platform = platform
        policy = GPTNavigationPolicy(platform)
        session = makeInitialSession(platform)
        currentURL = platform.homeURL
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("Programmatic only") }
    private var lastExternalOpen: (url: URL, date: Date)?

    private lazy var backItem = UIBarButtonItem(
        image: UIImage(systemName: "chevron.backward"),
        style: .plain,
        target: self,
        action: #selector(goBack)
    )

    private lazy var downloadsItem = UIBarButtonItem(
        image: UIImage(systemName: "arrow.down.circle"),
        style: .plain,
        target: self,
        action: #selector(showDownloads)
    )

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        configureLayout()
        configureToolbar()
        configureSession()
        observeKeyboard()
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
        toolbar.translatesAutoresizingMaskIntoConstraints = false
        progressView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(geckoView)
        view.addSubview(toolbar)
        view.addSubview(progressView)

        let geckoTopConstraint = geckoView.topAnchor.constraint(
            equalTo: view.safeAreaLayoutGuide.topAnchor
        )
        let geckoBottomConstraint = geckoView.bottomAnchor.constraint(equalTo: toolbar.topAnchor)
        self.geckoTopConstraint = geckoTopConstraint
        self.geckoBottomConstraint = geckoBottomConstraint

        NSLayoutConstraint.activate([
            geckoTopConstraint,
            geckoView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            geckoView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            geckoBottomConstraint,
            progressView.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor),
            progressView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            toolbar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            toolbar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            toolbar.bottomAnchor.constraint(equalTo: view.safeAreaLayoutGuide.bottomAnchor),
        ])
    }

    private func observeKeyboard() {
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillShow(_:)),
            name: UIResponder.keyboardWillShowNotification,
            object: nil
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(keyboardWillHide(_:)),
            name: UIResponder.keyboardWillHideNotification,
            object: nil
        )
    }

    @objc private func keyboardWillShow(_ notification: Notification) {
        guard view.window != nil, !view.isHidden,
              focusedInputOffset == 0,
              let frameValue = notification.userInfo?[UIResponder.keyboardFrameEndUserInfoKey] as? NSValue else {
            return
        }

        let keyboardFrame = view.convert(frameValue.cgRectValue, from: nil)
        let isDockedAtBottom = keyboardFrame.maxY >= view.bounds.maxY - 1
            && keyboardFrame.width >= view.bounds.width * 0.8
        guard isDockedAtBottom, !session.isInHardwareKeyboardMode() else {
            resetFocusedInputRelocation(using: notification)
            return
        }

        relocateFocusedInput(above: keyboardFrame, using: notification)
    }

    @objc private func keyboardWillHide(_ notification: Notification) {
        resetFocusedInputRelocation(using: notification)
    }

    private func relocateFocusedInput(above keyboardFrame: CGRect, using notification: Notification) {
        view.layoutIfNeeded()
        let unshiftedFrame = geckoView.frame.offsetBy(dx: 0, dy: focusedInputOffset)
        let newOffset = max(0, unshiftedFrame.maxY - keyboardFrame.minY)
        guard abs(newOffset - focusedInputOffset) > 1 else { return }

        focusedInputOffset = newOffset
        updateFocusedInputConstraints()
        animateKeyboardLayout(keyboardAnimation(from: notification))
    }

    private func resetFocusedInputRelocation(using notification: Notification) {
        guard focusedInputOffset != 0 else { return }
        focusedInputOffset = 0
        updateFocusedInputConstraints()
        animateKeyboardLayout(keyboardAnimation(from: notification))
    }

    private func updateFocusedInputConstraints() {
        // Change both constants by the same amount. This translates Gecko's
        // surface without changing its size, keeping IME and touch coordinates stable.
        geckoTopConstraint?.constant = -focusedInputOffset
        geckoBottomConstraint?.constant = -focusedInputOffset
    }

    private func keyboardAnimation(from notification: Notification) -> (TimeInterval, UIView.AnimationOptions) {
        let duration = notification.userInfo?[UIResponder.keyboardAnimationDurationUserInfoKey]
            as? TimeInterval ?? 0.25
        let rawCurve = notification.userInfo?[UIResponder.keyboardAnimationCurveUserInfoKey]
            as? UInt ?? 7
        return (duration, UIView.AnimationOptions(rawValue: rawCurve << 16))
    }

    private func animateKeyboardLayout(_ animation: (TimeInterval, UIView.AnimationOptions)) {
        UIView.animate(
            withDuration: animation.0,
            delay: 0,
            options: [animation.1, .beginFromCurrentState, .allowUserInteraction]
        ) {
            self.view.layoutIfNeeded()
        }
    }

    private func configureToolbar() {
        backItem.isEnabled = false
        let flexible = UIBarButtonItem(barButtonSystemItem: .flexibleSpace, target: nil, action: nil)
        let settings = UIBarButtonItem(
            image: UIImage(systemName: "gearshape"), style: .plain, target: self, action: #selector(showSettings)
        )
        settings.accessibilityLabel = "登录与更新"
        let selector = UISegmentedControl(items: ChatPlatform.allCases.map(\.title))
        selector.selectedSegmentIndex = ChatPlatform.allCases.firstIndex(of: platform) ?? 0
        selector.accessibilityLabel = "切换对话平台"
        selector.addTarget(self, action: #selector(changePlatform(_:)), for: .valueChanged)
        selector.widthAnchor.constraint(equalToConstant: UIDevice.current.userInterfaceIdiom == .pad ? 206 : 158).isActive = true
        let switcher = UIBarButtonItem(customView: selector)
        let reload = UIBarButtonItem(barButtonSystemItem: .refresh, target: self, action: #selector(reloadPage))
        if UIDevice.current.userInterfaceIdiom == .pad {
            toolbar.items = [backItem, reload, flexible, switcher, flexible, downloadsItem, settings]
        } else {
            toolbar.items = [backItem, flexible, switcher, flexible, settings]
        }
    }

    @objc private func changePlatform(_ sender: UISegmentedControl) {
        let index = sender.selectedSegmentIndex
        sender.selectedSegmentIndex = ChatPlatform.allCases.firstIndex(of: platform) ?? 0
        guard ChatPlatform.allCases.indices.contains(index) else { return }
        switchPlatform?(ChatPlatform.allCases[index])
    }

    private func configureSession() {
        session.navigationDelegate = self
        session.progressDelegate = self
        session.contentDelegate = self
        session.permissionDelegate = self
        session.promptDelegate = self
        session.selectionActionDelegate = selectionController
        session.open(windowId: platform.windowID())
        guard session.isOpen() else { showRecovery(); return }
        geckoView.session = session
        session.setActive(true)
        session.setFocused(true)
        let initialURL = platform.initialURL(reachedChatHome: UserDefaults.standard.bool(forKey: "MiniChat.didReachHome")).absoluteString
        startWatchdog()
        if let url = URL(string: initialURL) {
            currentURL = url
        }
        session.load(initialURL)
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
        downloadsItem.image = UIImage(
            systemName: highlighted ? "arrow.down.circle.fill" : "arrow.down.circle"
        )
        downloadsItem.accessibilityLabel = "下载"
        downloadsItem.accessibilityValue = summary.activeCount > 0
            ? "\(summary.activeCount) 个下载进行中"
            : "\(summary.items.count) 个下载"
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
            b.bottomAnchor.constraint(equalTo: toolbar.topAnchor, constant: -12)
        ])
        return b
    }()

    func activate(_ active: Bool) {
        if !active {
            viewIfLoaded?.endEditing(true)
            focusedInputOffset = 0
            updateFocusedInputConstraints()
        }
        guard session.isOpen() else { return }
        session.setActive(active)
        session.setFocused(active)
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
        let alert = UIAlertController(title: "MiniChat " + version, message: currentURL.host ?? platform.title, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: platform.title + " 首页", style: .default) { [weak self] _ in self?.returnHome() })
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
        currentURL = url
        if platform == .chatGPT, url.host == "chatgpt.com", url.path.isEmpty || url.path == "/" || url.path.hasPrefix("/c/") {
            UserDefaults.standard.set(true, forKey: "MiniChat.didReachHome")
        }
        updateUserAgent(for: url)
        if policy.completesAuthenticationFlow(url) {
            authenticationFlowActive = false
        }
    }

    func onCanGoBack(session: GeckoSession, canGoBack: Bool) {
        backItem.isEnabled = canGoBack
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
        if waitingForPaint { startWatchdog() }
        progressView.isHidden = false
        progressView.progress = 0.05
    }

    func onProgressChange(session: GeckoSession, progress: Int) {
        progressView.setProgress(Float(progress) / 100, animated: true)
    }

    func onPageStop(session: GeckoSession, success: Bool) {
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

    func onCrash(session: GeckoSession) {
        session.close()
        showRecovery()
    }
    func onKill(session: GeckoSession) { onCrash(session: session) }
    func onFirstContentfulPaint(session: GeckoSession) {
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
