import Foundation

let policy = GPTNavigationPolicy()
func check(_ raw: String, _ expected: GPTNavigationDecision, from: URL? = nil, tap: Bool = false, login: Bool = false) {
    let context = GPTNavigationContext(isTopLevel: true, target: .current, hasUserGesture: tap,
                                      isRedirect: !tap, triggerURL: from, authenticationFlowActive: login)
    precondition(policy.decision(for: URL(string: raw), context: context) == expected, raw)
}
precondition(ChatPlatform.chatGPT.loginURL.absoluteString == "https://chatgpt.com/auth/login")
check(ChatPlatform.chatGPT.loginURL.absoluteString, .allowInApp)
check(ChatPlatform.chatGPT.homeURL.absoluteString, .allowInApp)
check("https://auth.openai.com/log-in", .allowInApp, from: ChatPlatform.chatGPT.loginURL)
check("https://accounts.google.com/", .allowInApp, login: true)
check("https://appleid.apple.com/", .allowInApp, login: true)
check("https://login.microsoftonline.com/", .allowInApp, login: true)
check("https://chatgpt.com/c/example", .allowInApp, login: true)
check("https://example.org", .openExternally, tap: true)
check("https://chatgpt.com.invalid/", .deny)
check("http://chatgpt.com/", .deny)
print("PASS: login, home, identity providers, chat return, outbound navigation")

let gemini = GPTNavigationPolicy(.gemini)
func gem(_ raw: String, _ expected: GPTNavigationDecision, from: URL? = nil, tap: Bool = false, login: Bool = false) {
    let context = GPTNavigationContext(isTopLevel: true, target: .current, hasUserGesture: tap,
                                      isRedirect: !tap, triggerURL: from, authenticationFlowActive: login)
    precondition(gemini.decision(for: URL(string: raw), context: context) == expected, raw)
}
let first = ChatPlatform.gemini.homeURL
precondition(first.absoluteString == "https://gemini.google.com/app")
gem(first.absoluteString, .allowInApp)
gem(ChatPlatform.gemini.loginURL.absoluteString, .allowInApp, from: first)
gem("https://accounts.google.com/v3/signin/identifier", .allowInApp, login: true)
gem("https://consent.google.com/", .allowInApp, login: true)
gem("https://gemini.google.com/u/1/app/example", .allowInApp, login: true)
gem("https://chatgpt.com/", .openExternally, tap: true)
gem("https://gemini.google.com.fake.example", .deny)
gem("https://accounts.google.com.fake.example", .deny, from: first)
gem("https://accounts.google.com/", .deny, from: URL(string: "https://example.org")!)
check(first.absoluteString, .openExternally, tap: true)

// Antigravity, Google Drive & Google Photos policies
let antigravity = GPTNavigationPolicy(.antigravity)
func agy(_ raw: String, _ expected: GPTNavigationDecision, from: URL? = nil, tap: Bool = false, login: Bool = false) {
    let context = GPTNavigationContext(isTopLevel: true, target: .current, hasUserGesture: tap,
                                      isRedirect: !tap, triggerURL: from, authenticationFlowActive: login)
    precondition(antigravity.decision(for: URL(string: raw), context: context) == expected, "antigravity: " + raw)
}
let agyHome = ChatPlatform.antigravity.homeURL
precondition(agyHome.absoluteString == "https://antigravity.google.com/")
agy(agyHome.absoluteString, .allowInApp)
agy("https://antigravity.google.com/r/devbox-swift?p=c%2F123", .allowInApp)
agy("https://antigravity.google/r/devbox-swift", .allowInApp)
agy("https://accounts.google.com/v3/signin", .allowInApp, from: agyHome)
agy("https://github.com/login/oauth/authorize?client_id=abc", .allowInApp, from: agyHome)
agy("https://github.com/apps/google-antigravity/installations/new", .allowInApp, from: agyHome)
agy("https://github.com/20200665204/MiniChat", .openExternally, from: agyHome, tap: true)
agy("https://docs.google.com/picker", .allowInApp, from: agyHome)
agy("https://drive.google.com/drive/my-drive", .allowInApp, from: agyHome)
agy("https://demo.cloud.run/", .openExternally, from: agyHome, tap: true)
agy("https://antigravity.google.com.evil.example/", .deny, from: agyHome)

let drive = GPTNavigationPolicy(.googleDrive)
func drv(_ raw: String, _ expected: GPTNavigationDecision, from: URL? = nil, tap: Bool = false, login: Bool = false) {
    let context = GPTNavigationContext(isTopLevel: true, target: .current, hasUserGesture: tap,
                                      isRedirect: !tap, triggerURL: from, authenticationFlowActive: login)
    precondition(drive.decision(for: URL(string: raw), context: context) == expected, "drive: " + raw)
}
let drvHome = ChatPlatform.googleDrive.homeURL
drv(drvHome.absoluteString, .allowInApp)
drv("https://docs.google.com/document/d/abc/edit", .allowInApp, from: drvHome)
drv("https://sheets.google.com/spreadsheets/d/abc", .allowInApp, from: drvHome)
drv("https://slides.google.com/presentation/d/abc", .allowInApp, from: drvHome)
drv("https://drive.usercontent.google.com/download?id=123", .allowInApp, from: drvHome)
drv("https://accounts.google.com/ServiceLogin", .allowInApp, from: drvHome)
drv("https://example.org", .openExternally, from: drvHome, tap: true)

let photos = GPTNavigationPolicy(.googlePhotos)
func pho(_ raw: String, _ expected: GPTNavigationDecision, from: URL? = nil, tap: Bool = false, login: Bool = false) {
    let context = GPTNavigationContext(isTopLevel: true, target: .current, hasUserGesture: tap,
                                      isRedirect: !tap, triggerURL: from, authenticationFlowActive: login)
    precondition(photos.decision(for: URL(string: raw), context: context) == expected, "photos: " + raw)
}
let phoHome = ChatPlatform.googlePhotos.homeURL
pho(phoHome.absoluteString, .allowInApp)
pho("https://lh3.googleusercontent.com/pw/sample", .allowInApp, from: phoHome)
pho("https://video-downloads.googleusercontent.com/sample", .allowInApp, from: phoHome)
pho("https://accounts.google.com/v3/signin", .allowInApp, from: phoHome)
pho("https://photos.google.com.evil.example/", .deny, from: phoHome)
print("PASS: Antigravity, Google Drive and Google Photos navigation allowlists, OAuth and picker boundaries")

let suite = "test." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
precondition(ChatPlatform.restored(in: defaults) == .chatGPT)
for platform in ChatPlatform.allCases {
    defaults.set(platform.rawValue, forKey: ChatPlatform.lastKey)
    precondition(ChatPlatform.restored(in: defaults) == platform)
    let prefix: String
    switch platform {
    case .chatGPT: prefix = "MiniChatGPT-"
    case .gemini: prefix = "MiniChatGemini-"
    case .antigravity, .googleDrive, .googlePhotos: prefix = "MiniChatGoogle-"
    }
    precondition(platform.windowID().hasPrefix(prefix))
    precondition(platform.windowID() != platform.windowID())
    if platform == .chatGPT {
        precondition(platform.container == .default && platform.container.sessionContextId == nil)
    } else {
        precondition(platform.container == .google && platform.container.sessionContextId == "gvctx67656d696e69")
    }
}
for flag in [false, true] {
    defaults.set(flag, forKey: "MiniChat.didReachHome")
    precondition(ChatPlatform.chatGPT.initialURL(in: defaults) == ChatPlatform.chatGPT.homeURL)
}
let provider = ChatPlatform.gemini
precondition(provider.initialURL(in: defaults) == first)
provider.rememberHome(URL(string: "https://gemini.google.com/u/2/app/thread?token=private"), in: defaults)
precondition(provider.initialURL(in: defaults).absoluteString == "https://gemini.google.com/u/2/app")
precondition(defaults.string(forKey: "MiniChat.geminiProfileHome") == "/u/2/app")
precondition(ChatPlatform.chatGPT.initialURL(in: defaults) == ChatPlatform.chatGPT.homeURL)
for invalid in ["/u/1/app/secret", "//invalid.com/u/2/app", "/u/1/app?key=1", "/auth/login"] {
    defaults.set(invalid, forKey: "MiniChat.geminiProfileHome")
    precondition(provider.initialURL(in: defaults) == first)
}
provider.rememberHome(nil, in: defaults)
precondition(defaults.string(forKey: "MiniChat.geminiProfileHome") == nil)

// Desktop mode store
GPTDesktopModeStore.setPrefersDesktop(true, for: .googleDrive, in: defaults)
GPTDesktopModeStore.setPrefersDesktop(true, for: .chatGPT, in: defaults)
precondition(GPTDesktopModeStore.prefersDesktop(for: .googleDrive, in: defaults) == true)
precondition(GPTDesktopModeStore.prefersDesktop(for: .chatGPT, in: defaults) == false)
GPTDesktopModeStore.setPrefersDesktop(false, for: .googleDrive, in: defaults)
precondition(GPTDesktopModeStore.prefersDesktop(for: .googleDrive, in: defaults) == false)
defaults.removePersistentDomain(forName: suite)
print("PASS: container sharing, window prefixes, cold launch restoration and desktop mode store")

// Safe resume URLs
precondition(ChatPlatform.googleDrive.safeResumeURL(from: URL(string: "https://drive.google.com/drive/folders/abc?usp=sharing#top")).absoluteString == "https://drive.google.com/drive/folders/abc")
precondition(ChatPlatform.googleDrive.safeResumeURL(from: URL(string: "https://accounts.google.com/signin?continue=x")) == ChatPlatform.googleDrive.homeURL)
precondition(ChatPlatform.antigravity.safeResumeURL(from: URL(string: "https://antigravity.google.com/r/host?secret=1")).absoluteString == "https://antigravity.google.com/r/host")

// Pairing link parser
precondition(AntigravityPairingLink.extract(from: "Open https://antigravity.google.com/r/devbox-swift?p=c%2F123 on another device.")?.absoluteString == "https://antigravity.google.com/r/devbox-swift?p=c%2F123")
precondition(AntigravityPairingLink.extract(from: "Docs https://example.org then https://antigravity.google/r/devbox-1")?.absoluteString == "https://antigravity.google.com/r/devbox-1")
precondition(AntigravityPairingLink.extract(from: "https://antigravity.google/r/devbox-1")?.absoluteString == "https://antigravity.google.com/r/devbox-1")
precondition(AntigravityPairingLink.extract(from: "https://antigravity.google.com.evil.org/r/x") == nil)
precondition(AntigravityPairingLink.extract(from: "http://antigravity.google.com/r/x") == nil)

// Deep link parser
precondition(MiniDeepLink.parse(URL(string: "minichat://open/drive")!) == MiniDeepLink(platform: .googleDrive, targetURL: nil))
precondition(MiniDeepLink.parse(URL(string: "minichat://photos")!) == MiniDeepLink(platform: .googlePhotos, targetURL: nil))
precondition(MiniDeepLink.parse(URL(string: "minichat://open/antigravity?url=https%3A%2F%2Fantigravity.google.com%2Fr%2Fbox1")!) == MiniDeepLink(platform: .antigravity, targetURL: URL(string: "https://antigravity.google.com/r/box1")!))
precondition(MiniDeepLink.parse(URL(string: "minichat://open/antigravity?url=https%3A%2F%2Fevil.example%2Fphish")!) == MiniDeepLink(platform: .antigravity, targetURL: nil))
precondition(MiniDeepLink.parse(URL(string: "https://minichat.example/open/drive")!) == nil)

// LRU session pool tracker
var pool = SessionPoolTracker(capacity: 2)
precondition(pool.activate(.chatGPT).isEmpty)
precondition(pool.activate(.antigravity).isEmpty)
precondition(pool.activate(.googleDrive) == [.chatGPT])
precondition(pool.activeOrder == [.googleDrive, .antigravity])
precondition(pool.activate(.antigravity).isEmpty)
precondition(pool.activate(.googlePhotos) == [.googleDrive])
precondition(pool.evictBackground(keeping: .googlePhotos) == [.antigravity])
precondition(pool.activeOrder == [.googlePhotos])
print("PASS: safe resume URLs, Antigravity pairing link parser, minichat:// deep links and LRU session pool")

// User agent policies across phone/tablet, chat/google apps and desktop mode
for device in [ChatDevice.phone, .tablet] {
    let marker = device == .phone ? "Mobile" : "Tablet"
    for chatApp in [ChatPlatform.chatGPT, .gemini] {
        let agent = GPTUserAgentPolicy(device: device, platform: chatApp)
        let home = agent.configuration(for: chatApp.homeURL, geckoVersion: "162.0.2")
        precondition(home.mode == .standard)
        precondition(home.userAgentOverride?.contains("Android 15; \(marker); rv:162.0") == true)
        precondition(home.userAgentMode == 0 && home.viewportMode == 0)
        for authURL in [
            ChatPlatform.gemini.loginURL,
            URL(string: "https://accounts.google.cn/v3/signin")!,
            URL(string: "https://consent.google.com/m")!,
            URL(string: "https://myaccount.google.com/")!,
        ] {
            let google = agent.configuration(for: authURL, geckoVersion: "162.0.2")
            precondition(google.mode == .googleAuthentication)
            precondition(google.userAgentOverride?.contains("Mobile Safari/") == true)
        }
        let restored = agent.configuration(for: chatApp.homeURL, geckoVersion: "162.0.2")
        precondition(restored == home && restored.mode == .standard)
    }

    for googleApp in [ChatPlatform.antigravity, .googleDrive, .googlePhotos] {
        let agent = GPTUserAgentPolicy(device: device, platform: googleApp)
        let mobile = agent.configuration(for: googleApp.homeURL, geckoVersion: "162.0.2", prefersDesktopMode: false)
        precondition(mobile.mode == .googleMobileCompatibility)
        precondition(mobile.userAgentMode == 0 && mobile.viewportMode == 0)
        if device == .phone {
            precondition(mobile.userAgentOverride?.contains("Mobile Safari/") == true)
        } else {
            precondition(mobile.userAgentOverride?.contains("Pixel Tablet") == true)
            precondition(mobile.userAgentOverride?.contains("Mobile Safari/") == false)
        }

        let desktop = agent.configuration(for: googleApp.homeURL, geckoVersion: "162.0.2", prefersDesktopMode: true)
        precondition(desktop.mode == .desktop)
        precondition(desktop.userAgentMode == 1 && desktop.viewportMode == 1)
        precondition(desktop.userAgentOverride?.contains("Macintosh; Intel Mac OS X 10.15; rv:162.0") == true)

        // Google auth always overrides desktop mode for login compatibility.
        let authDuringDesktop = agent.configuration(for: googleApp.loginURL, geckoVersion: "162.0.2", prefersDesktopMode: true)
        precondition(authDuringDesktop.mode == .googleAuthentication && authDuringDesktop.viewportMode == 0)
    }
}
print("PASS: phone/tablet UA profiles, Google web-app compat, desktop mode and auth override")

MainActor.assumeIsolated { testChatLayout() }

let profile = URL(string: "https://gemini.google.com/u/1/app/thread1")!
precondition(ChatPlatform.gemini.startPage(from: profile).absoluteString == "https://gemini.google.com/u/1/app")
let rows = [
    ["url":"https://gemini.google.com/u/1/app/abcd?token=private", "title":"  新对话  ", "section":"今天"],
    ["url":"https://gemini.google.com/u/1/app/abcd", "title":"重复"],
    ["url":"https://gemini.google.com/u/2/app/other", "title":"其他账号"],
    ["url":"https://gemini.google.com/app/other", "title":"默认账号"],
    ["url":"https://accounts.google.com/signin", "title":"登录"],
    ["url":"https://gemini.google.com.fake.org/app/bad", "title":"伪造"],
    ["url":"https://chatgpt.com/c/normal-1#message", "title":"白茶"],
    ["url":"https://chatgpt.com/g/g-id/c/normal-2", "title":"绿茶"],
    ["url":"https://chatgpt.com/auth/login", "title":"登录"],
    ["url":"https://chatgpt.com/c/%2Foutside", "title":"斜线"],
    ["url":"https://evil@chatgpt.com/c/fake", "title":"用户名"],
    ["url":"javascript:alert(0)", "title":"脚本"]
]
let list = ChatPlatform.gemini.links(rows, on: profile)
precondition(list.count == 1 && list[0].title == "新对话" && list[0].section == "今天")
precondition(list[0].url.absoluteString == "https://gemini.google.com/u/1/app/abcd")
let chats = ChatPlatform.chatGPT.links(rows, on: ChatPlatform.chatGPT.homeURL)
precondition(chats.map(\.title) == ["白茶","绿茶"] && chats[0].url.fragment == nil)
precondition(ChatPlatform.chatGPT.links(rows, on: ChatPlatform.chatGPT.loginURL).isEmpty)
precondition(ChatPlatform.antigravity.chatPath(ChatPlatform.antigravity.homeURL) == nil)
precondition(ChatPlatform.googleDrive.chatPath(ChatPlatform.googleDrive.homeURL) == nil)
precondition(ChatPlatform.googlePhotos.chatPath(ChatPlatform.googlePhotos.homeURL) == nil)
precondition(ChatPlatform.chatGPT.chatPath(URL(string: "https://chatgpt.com/g/g-p-demo123/project")!) == "/g/g-p-demo123/project")
precondition(ChatPlatform.chatGPT.chatPath(URL(string: "https://chatgpt.com/g/../project")!) == nil)
let grouped = ChatPlatform.chatGPT.links([
    ["url":"https://chatgpt.com/c/p1", "title":"置顶对话", "section":"置顶"],
    ["url":"https://chatgpt.com/c/m1", "title":"月度对话", "section":"2026年12月"],
    ["url":"https://chatgpt.com/c/m2", "title":"英文月份", "section":"December 2026"],
    ["url":"https://chatgpt.com/c/x1", "title":"未知分组", "section":"<script>alert(1)</script>"],
], on: ChatPlatform.chatGPT.homeURL)
precondition(grouped.map(\.section) == ["置顶", "2026年12月", "December 2026", "最近对话"])
precondition(ContentDispositionParser.filename(from: "attachment; filename=\"fallback.pdf\"; filename*=UTF-8''%E6%B5%8B%E8%AF%95%E6%96%87%E6%A1%A3.pdf") == "测试文档.pdf")
precondition(ContentDispositionParser.filename(from: "attachment; filename=\"a;b.txt\"") == "a;b.txt")
precondition(ContentDispositionParser.filename(from: "attachment; filename=report.csv") == "report.csv")
precondition(ContentDispositionParser.filename(from: "attachment; filename=\"../../etc/passwd\"") == "passwd")
precondition(ContentDispositionParser.filename(from: "attachment; filename=\"..\"") == nil)
print("PASS: conversation scope, pinned provider, profile routes, sections, Content-Disposition and untrusted links")

func action(_ state: SurfaceReply.State, _ attempt: Int, list: Bool = true, found: Bool = false,
            open: Bool = false, requested: Bool = true) -> SurfaceStep {
    SurfaceStep.next(state, attempt: attempt, list: list, hasLinks: found,
                     openingWebsite: open, requested: requested)
}
precondition(action(.waiting, 0) == .retry(0.35))
precondition(action(.signin, 0) == .retry(0.35))
precondition(action(.ready, 1, found: true) == .done)
precondition(action(.ready, 1, list: false) == .done)
precondition(action(.ready, 3) == .showWebsite)
precondition(action(.ready, 3, requested: false) == .retry(2.5))
precondition(action(.ready, 5, requested: false) == .showWebsite)
precondition(action(.waiting, 5) == .showWebsite)
precondition(action(.waiting, 5, list: false) == .done)
precondition(action(.signin, 5, requested: false) == .unavailable)
precondition(action(.site, 0, open: true) == .done)
precondition(action(.waiting, 0, open: true) == .retry(0.7))
precondition(action(.waiting, 2, open: true) == .done)
print("PASS: delayed account and sidebar, pinned vs drawer, bounded retries and website fallback")
