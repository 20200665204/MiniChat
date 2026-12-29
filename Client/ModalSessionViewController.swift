// SPDX-License-Identifier: GPL-3.0
import GeckoView
import UIKit

// Single-layer modal sheet for window.open() flows such as GitHub OAuth,
// Google Drive file pickers and Google Docs previews without overwriting the
// parent app's live session or breaking window.opener communication.
@MainActor
final class ModalSessionViewController: UIViewController {
    private let platform: ChatPlatform
    private let policy: GPTNavigationPolicy
    private let userAgentPolicy: GPTUserAgentPolicy
    private let prefersDesktopMode: Bool
    private let geckoView = GeckoView()
    private let header = UIView()
    private let closeButton = UIButton(type: .system)
    private let backButton = UIButton(type: .system)
    private let titleLabel = UILabel()
    private let reloadButton = UIButton(type: .system)
    private let progressView = UIProgressView(progressViewStyle: .bar)
    private let selectionController = GPTSelectionController()
    private let downloadStore = GPTDownloadStore.shared
    private var filePicker: GPTFilePicker?
    private var activeUserAgentConfiguration: GPTUserAgentConfiguration
    private var currentURL: URL?
    private var didAttachSession = false
    private var lastOrientation: UIInterfaceOrientation = .unknown
    private var progressHideJob: DispatchWorkItem?
    private var authenticationFlowActive = true
    private var canGoBackState = false

    let session: GeckoSession
    var onDismissed: (() -> Void)?

    init(
        platform: ChatPlatform,
        initialURL: URL?,
        windowId: String,
        device: ChatDevice,
        prefersDesktopMode: Bool,
        pageZoomLevel: Int = MiniPageZoom.defaultLevel
    ) {
        self.platform = platform
        self.policy = GPTNavigationPolicy(platform)
        self.userAgentPolicy = GPTUserAgentPolicy(device: device, platform: platform)
        self.prefersDesktopMode = prefersDesktopMode
        self.currentURL = initialURL

        let initialConfig = userAgentPolicy.configuration(
            for: initialURL,
            geckoVersion: GeckoRuntime.version,
            prefersDesktopMode: prefersDesktopMode
        )
        self.activeUserAgentConfiguration = initialConfig

        // Pass the container marker via buildIDOverride for the init handoff;
        // geckoview.js consumes and clears it before GeckoViewSettings runs.
        let initWebsiteMode = WebsiteModeSetting(
            userAgentOverride: initialConfig.userAgentOverride,
            platformOverride: initialConfig.platformOverride,
            appVersionOverride: initialConfig.appVersionOverride,
            oscpuOverride: initialConfig.oscpuOverride,
            buildIDOverride: platform.container.childContextMarker,
            userAgentMode: initialConfig.userAgentMode,
            viewportMode: initialConfig.viewportMode
        )
        self.session = GeckoSession(
            settings: GeckoSessionSettings(
                websiteMode: initWebsiteMode,
                pageZoom: PageZoomSetting(level: MiniPageZoom.clamped(pageZoomLevel)),
                language: LanguageSetting(codes: ["zh-CN", "zh", "en"])
            )
        )
        super.init(nibName: nil, bundle: nil)

        session.navigationDelegate = self
        session.progressDelegate = self
        session.contentDelegate = self
        session.permissionDelegate = self
        session.promptDelegate = self
        session.selectionActionDelegate = selectionController
        session.open(windowId: windowId)

        modalPresentationStyle = .pageSheet
        preferredContentSize = CGSize(width: 720, height: 840)
    }

    required init?(coder: NSCoder) { fatalError("Programmatic only") }

    deinit {
        session.close()
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .systemBackground
        view.keyboardLayoutGuide.followsUndockedKeyboard = false
        configureLayout()
        updateTitle(for: currentURL)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        attachSessionIfReady()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        attachSessionIfReady()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            self?.syncOrientation()
        }
    }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        if isBeingDismissed || presentingViewController == nil {
            closeSessionAndNotify()
        }
    }

    private func configureLayout() {
        let safe = view.safeAreaLayoutGuide
        let cfg = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)

        header.translatesAutoresizingMaskIntoConstraints = false
        header.backgroundColor = .secondarySystemBackground

        closeButton.translatesAutoresizingMaskIntoConstraints = false
        closeButton.setImage(UIImage(systemName: "xmark", withConfiguration: cfg), for: .normal)
        closeButton.tintColor = .label
        closeButton.accessibilityLabel = "关闭弹窗"
        closeButton.addAction(UIAction { [weak self] _ in self?.closeModal() }, for: .touchUpInside)

        backButton.translatesAutoresizingMaskIntoConstraints = false
        backButton.setImage(UIImage(systemName: "chevron.backward", withConfiguration: cfg), for: .normal)
        backButton.tintColor = .label
        backButton.accessibilityLabel = "返回上一页"
        backButton.isHidden = !canGoBackState
        backButton.addAction(UIAction { [weak self] _ in self?.session.goBack() }, for: .touchUpInside)

        titleLabel.translatesAutoresizingMaskIntoConstraints = false
        titleLabel.font = .systemFont(ofSize: 15, weight: .semibold)
        titleLabel.textColor = .label
        titleLabel.textAlignment = .center
        titleLabel.lineBreakMode = .byTruncatingMiddle

        reloadButton.translatesAutoresizingMaskIntoConstraints = false
        reloadButton.setImage(UIImage(systemName: "arrow.clockwise", withConfiguration: cfg), for: .normal)
        reloadButton.tintColor = .label
        reloadButton.accessibilityLabel = "刷新"
        reloadButton.addAction(UIAction { [weak self] _ in self?.session.reload() }, for: .touchUpInside)

        let divider = UIView()
        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.backgroundColor = .separator

        geckoView.translatesAutoresizingMaskIntoConstraints = false
        geckoView.clipsToBounds = true

        progressView.translatesAutoresizingMaskIntoConstraints = false
        progressView.isHidden = true

        view.addSubview(header)
        view.addSubview(geckoView)
        view.addSubview(progressView)
        for child in [closeButton, backButton, titleLabel, reloadButton, divider] {
            header.addSubview(child)
        }

        let centerTitle = titleLabel.centerXAnchor.constraint(equalTo: header.centerXAnchor)
        centerTitle.priority = .defaultHigh
        let bottomRest = geckoView.bottomAnchor.constraint(equalTo: safe.bottomAnchor)
        bottomRest.priority = .defaultHigh

        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: safe.topAnchor),
            header.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            header.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            header.heightAnchor.constraint(equalToConstant: 46),

            closeButton.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 6),
            closeButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            closeButton.widthAnchor.constraint(equalToConstant: 44),
            closeButton.heightAnchor.constraint(equalToConstant: 44),

            backButton.leadingAnchor.constraint(equalTo: closeButton.trailingAnchor),
            backButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            backButton.widthAnchor.constraint(equalToConstant: 40),
            backButton.heightAnchor.constraint(equalToConstant: 44),

            reloadButton.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -6),
            reloadButton.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            reloadButton.widthAnchor.constraint(equalToConstant: 44),
            reloadButton.heightAnchor.constraint(equalToConstant: 44),

            centerTitle,
            titleLabel.centerYAnchor.constraint(equalTo: header.centerYAnchor),
            titleLabel.leadingAnchor.constraint(greaterThanOrEqualTo: backButton.trailingAnchor, constant: 6),
            titleLabel.trailingAnchor.constraint(lessThanOrEqualTo: reloadButton.leadingAnchor, constant: -6),

            divider.leadingAnchor.constraint(equalTo: header.leadingAnchor),
            divider.trailingAnchor.constraint(equalTo: header.trailingAnchor),
            divider.bottomAnchor.constraint(equalTo: header.bottomAnchor),
            divider.heightAnchor.constraint(equalToConstant: 0.5),

            geckoView.topAnchor.constraint(equalTo: header.bottomAnchor),
            geckoView.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            geckoView.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            geckoView.bottomAnchor.constraint(lessThanOrEqualTo: safe.bottomAnchor),
            geckoView.bottomAnchor.constraint(lessThanOrEqualTo: view.keyboardLayoutGuide.topAnchor),
            bottomRest,

            progressView.topAnchor.constraint(equalTo: geckoView.topAnchor),
            progressView.leadingAnchor.constraint(equalTo: geckoView.leadingAnchor),
            progressView.trailingAnchor.constraint(equalTo: geckoView.trailingAnchor),
        ])
    }

    private func attachSessionIfReady() {
        guard !didAttachSession,
              view.window != nil,
              geckoView.bounds.width > 0,
              geckoView.bounds.height > 0,
              session.isOpen() else {
            syncOrientation()
            return
        }
        didAttachSession = true
        geckoView.session = session
        session.setActive(true)
        session.setFocused(true)
        syncOrientation()
    }

    private func syncOrientation() {
        guard session.isOpen(),
              let orientation = view.window?.windowScene?.interfaceOrientation,
              orientation != .unknown,
              orientation != lastOrientation else { return }
        lastOrientation = orientation
        session.notifyScreenOrientationChanged(to: orientation)
    }

    private func updateTitle(for url: URL?) {
        titleLabel.text = url?.host ?? platform.shortTitle
    }

    private func updateUserAgent(for url: URL?) {
        let config = userAgentPolicy.configuration(
            for: url,
            geckoVersion: GeckoRuntime.version,
            prefersDesktopMode: prefersDesktopMode
        )
        guard config != activeUserAgentConfiguration else { return }
        activeUserAgentConfiguration = config
        let current = session.settings
        session.updateSettings(
            GeckoSessionSettings(
                websiteMode: WebsiteModeSetting(
                    userAgentOverride: config.userAgentOverride,
                    platformOverride: config.platformOverride,
                    appVersionOverride: config.appVersionOverride,
                    oscpuOverride: config.oscpuOverride,
                    buildIDOverride: nil,
                    userAgentMode: config.userAgentMode,
                    viewportMode: config.viewportMode
                ),
                pageZoom: current.pageZoom,
                language: current.language
            )
        )
    }

    private func closeModal() {
        dismiss(animated: true) { [weak self] in
            self?.closeSessionAndNotify()
        }
    }

    private func closeSessionAndNotify() {
        filePicker?.cancel()
        filePicker = nil
        progressHideJob?.cancel()
        progressHideJob = nil
        if session.isOpen() {
            geckoView.session = nil
            session.close()
        }
        let handler = onDismissed
        onDismissed = nil
        handler?()
    }
}

extension ModalSessionViewController: NavigationDelegate {
    func onLocationChange(session: GeckoSession, url: String?, permissions: [ContentPermission]) {
        guard let url = url.flatMap(URL.init(string:)) else { return }
        currentURL = url
        updateTitle(for: url)
        updateUserAgent(for: url)
    }

    func onCanGoBack(session: GeckoSession, canGoBack: Bool) {
        canGoBackState = canGoBack
        backButton.isHidden = !canGoBack
    }

    func onLoadRequest(session: GeckoSession, request: LoadRequest) async -> AllowOrDeny {
        evaluate(url: URL(string: request.uri), request: request)
    }

    func onPreNavigation(session: GeckoSession, request: LoadRequest) async -> AllowOrDeny {
        evaluate(url: URL(string: request.uri), request: request)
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
        guard let url = URL(string: uri) else { return nil }
        let context = GPTNavigationContext(
            isTopLevel: true,
            target: .newWindow,
            hasUserGesture: true,
            isRedirect: false,
            triggerURL: currentURL ?? platform.homeURL,
            authenticationFlowActive: authenticationFlowActive
        )
        switch policy.decision(for: url, context: context) {
        case .allowInApp:
            updateUserAgent(for: url)
            self.session.load(uri)
        case .openExternally:
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        case .deny:
            break
        }
        return nil
    }

    private func evaluate(url: URL?, request: LoadRequest) -> AllowOrDeny {
        let context = GPTNavigationContext(
            isTopLevel: true,
            target: request.target == .current ? .current : .newWindow,
            hasUserGesture: request.hasUserGesture || request.isUserInitiatedNavigation,
            isRedirect: request.isRedirect,
            triggerURL: request.triggerUri.flatMap(URL.init(string:)) ?? currentURL ?? platform.homeURL,
            authenticationFlowActive: authenticationFlowActive
        )
        switch policy.decision(for: url, context: context) {
        case .allowInApp:
            updateUserAgent(for: url)
            if policy.beginsAuthenticationFlow(url) { authenticationFlowActive = true }
            return .allow
        case .openExternally:
            if let url { UIApplication.shared.open(url, options: [:], completionHandler: nil) }
            return .deny
        case .deny:
            return .deny
        }
    }
}

extension ModalSessionViewController: ProgressDelegate {
    func onPageStart(session: GeckoSession, url: String) {
        progressHideJob?.cancel()
        progressView.isHidden = false
        progressView.progress = 0.08
    }

    func onProgressChange(session: GeckoSession, progress: Int) {
        progressView.setProgress(Float(progress) / 100, animated: true)
    }

    func onPageStop(session: GeckoSession, success: Bool) {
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

extension ModalSessionViewController: ContentDelegate {
    func onCloseRequest(session: GeckoSession) {
        closeModal()
    }

    func onCrash(session: GeckoSession) {
        closeModal()
    }

    func onKill(session: GeckoSession) {
        closeModal()
    }

    func onExternalResponse(session: GeckoSession, response: WebResponse) {
        guard let input = response.body else { return }
        let info = ExternalResponseInfo(response)
        Task { @MainActor [weak self] in
            guard let self, self.view.window != nil, self.presentedViewController == nil else {
                input.close()
                return
            }
            let allowed = await withCheckedContinuation { cont in
                let alert = UIAlertController(
                    title: "下载附件？",
                    message: info.filename ?? info.mimeType,
                    preferredStyle: .alert
                )
                alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in cont.resume(returning: false) })
                alert.addAction(UIAlertAction(title: "下载", style: .default) { _ in cont.resume(returning: true) })
                self.present(alert, animated: true)
            }
            guard allowed, self.downloadStore.begin(info) else {
                input.close()
                return
            }
            let store = self.downloadStore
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

extension ModalSessionViewController: PermissionEmbedderDelegate {
    func permissionDelegate(
        decideContentPermission permission: ContentPermission,
        session: GeckoSession
    ) async -> ContentPermission.Value {
        guard let requested = permission.permission else { return .deny }
        switch requested {
        case .persistentStorage, .storageAccess, .autoplay:
            return .allow
        default:
            return .deny
        }
    }
}

extension ModalSessionViewController: PromptDelegate {
    func onPrompt(session: GeckoSession, request: PromptRequest) async -> PromptResponse? {
        guard view.window != nil, presentedViewController == nil else { return nil }
        switch request {
        case .file(let request):
            let picker = GPTFilePicker()
            filePicker = picker
            let result = await picker.present(request: request, from: self)
            filePicker = nil
            return result.map(PromptResponse.files)
        case .alert(let request):
            return await withCheckedContinuation { cont in
                let alert = UIAlertController(title: request.title, message: request.message, preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "好", style: .default) { _ in cont.resume(returning: .button(0)) })
                present(alert, animated: true)
            }
        case .beforeUnload:
            return .beforeUnload(allowed: true)
        default:
            return nil
        }
    }

    func onPromptDismiss(session: GeckoSession, promptId: String) {
        filePicker?.cancel()
        filePicker = nil
    }
}
