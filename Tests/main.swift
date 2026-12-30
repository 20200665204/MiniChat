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
pho("https://www.google.com/photos/about/", .allowInApp, from: phoHome)
pho("https://accounts.google.com/v3/signin", .allowInApp, from: URL(string: "https://www.google.com/photos/about/")!)
pho("https://www.google.com/search?q=photos", .deny, from: phoHome)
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
precondition(pool.isHot(.chatGPT) && !pool.isHot(.gemini))
precondition(pool.hotNeighbor(from: .chatGPT, step: 1) == nil)
precondition(pool.hotNeighbor(from: .chatGPT, step: -1) == nil)
precondition(pool.activate(.antigravity).isEmpty)
precondition(pool.hotNeighbor(from: .chatGPT, step: 1) == .antigravity)
precondition(pool.hotNeighbor(from: .chatGPT, step: -1) == .antigravity)
precondition(pool.hotNeighbor(from: .antigravity, step: 1) == .chatGPT)
precondition(pool.activate(.googleDrive) == [.chatGPT])
precondition(pool.activeOrder == [.googleDrive, .antigravity])
precondition(pool.hotNeighbor(from: .googleDrive, step: 1) == .antigravity)
precondition(pool.activate(.antigravity).isEmpty)
precondition(pool.activate(.googlePhotos) == [.googleDrive])
precondition(pool.evictBackground(keeping: .googlePhotos) == [.antigravity])
precondition(pool.activeOrder == [.googlePhotos])
precondition(pool.hotNeighbor(from: .googlePhotos, step: 1) == nil)

var threePool = SessionPoolTracker(capacity: 3)
_ = threePool.activate(.googlePhotos)
_ = threePool.activate(.chatGPT)
_ = threePool.activate(.antigravity)
precondition(threePool.previousHot(from: .antigravity) == .chatGPT)
precondition(threePool.hotNeighbor(from: .chatGPT, step: 1) == .antigravity)
precondition(threePool.hotNeighbor(from: .antigravity, step: 1) == .googlePhotos)
precondition(threePool.hotNeighbor(from: .googlePhotos, step: 1) == .chatGPT)
precondition(threePool.hotNeighbor(from: .chatGPT, step: -1) == .googlePhotos)
let shrunk = threePool.setCapacity(2, keeping: .antigravity)
precondition(shrunk == [.googlePhotos] && threePool.activeOrder == [.antigravity, .chatGPT] && threePool.capacity == 2)
precondition(ChatPlatform.allCases.allSatisfy { !$0.preconnectURLs.isEmpty })

// Shortcut URL round-trip
for platform in ChatPlatform.allCases {
    let parsed = URL(string: platform.shortcutURLString).flatMap(MiniDeepLink.parse)
    precondition(parsed == MiniDeepLink(platform: platform, targetURL: nil), platform.shortcutURLString)
}

// Per-app page zoom, chrome collapse preferences, capsule snapping, scroll collapse & header tone
let prefSuite = "test.prefs." + UUID().uuidString
let prefDefaults = UserDefaults(suiteName: prefSuite)!
precondition(MiniPageZoom.level(for: .chatGPT, in: prefDefaults) == 100)
MiniPageZoom.setLevel(125, for: .googleDrive, in: prefDefaults)
MiniPageZoom.setLevel(10, for: .googlePhotos, in: prefDefaults)
MiniPageZoom.setLevel(999, for: .antigravity, in: prefDefaults)
precondition(MiniPageZoom.level(for: .googleDrive, in: prefDefaults) == 125)
precondition(MiniPageZoom.level(for: .googlePhotos, in: prefDefaults) == 50)
precondition(MiniPageZoom.level(for: .antigravity, in: prefDefaults) == 200)
precondition(MiniPageZoom.level(for: .chatGPT, in: prefDefaults) == 100)
MiniPageZoom.setLevel(100, for: .googleDrive, in: prefDefaults)
precondition(prefDefaults.object(forKey: MiniPageZoom.keyPrefix + ChatPlatform.googleDrive.rawValue) == nil)
precondition(MiniPageZoom.step(from: 100, delta: 1) == 110)
precondition(MiniPageZoom.step(from: 100, delta: -1) == 90)
precondition(MiniPageZoom.step(from: 50, delta: -1) == 50)
precondition(MiniPageZoom.step(from: 200, delta: 1) == 200)

precondition(MiniChromePreferences.defaultCollapsed(for: .googlePhotos, in: prefDefaults) == false)
MiniChromePreferences.setDefaultCollapsed(true, for: .googlePhotos, in: prefDefaults)
precondition(MiniChromePreferences.defaultCollapsed(for: .googlePhotos, in: prefDefaults) == true)
precondition(MiniChromePreferences.defaultCollapsed(for: .chatGPT, in: prefDefaults) == false)
MiniChromePreferences.setDefaultCollapsed(false, for: .googlePhotos, in: prefDefaults)
precondition(MiniChromePreferences.defaultCollapsed(for: .googlePhotos, in: prefDefaults) == false)

precondition(MiniChromePreferences.autoCollapseOnScroll(in: prefDefaults) == true)
MiniChromePreferences.setAutoCollapseOnScroll(false, in: prefDefaults)
precondition(MiniChromePreferences.autoCollapseOnScroll(in: prefDefaults) == false)
MiniChromePreferences.setAutoCollapseOnScroll(true, in: prefDefaults)
precondition(MiniChromePreferences.autoCollapseOnScroll(in: prefDefaults) == true)

precondition(MiniChromePreferences.prefersAppRail(in: prefDefaults) == true)
MiniChromePreferences.setPrefersAppRail(false, in: prefDefaults)
precondition(MiniChromePreferences.prefersAppRail(in: prefDefaults) == false)

precondition(MiniChromePreferences.sessionPoolCapacity(in: prefDefaults) == 2)
MiniChromePreferences.setSessionPoolCapacity(3, in: prefDefaults)
precondition(MiniChromePreferences.sessionPoolCapacity(in: prefDefaults) == 3)
MiniChromePreferences.setSessionPoolCapacity(99, in: prefDefaults)
precondition(MiniChromePreferences.sessionPoolCapacity(in: prefDefaults) == 3)
MiniChromePreferences.setSessionPoolCapacity(1, in: prefDefaults)
precondition(MiniChromePreferences.sessionPoolCapacity(in: prefDefaults) == 2)

precondition(MiniChromePreferences.pullToRefreshEnabled(in: prefDefaults) == true)
MiniChromePreferences.setPullToRefreshEnabled(false, in: prefDefaults)
precondition(MiniChromePreferences.pullToRefreshEnabled(in: prefDefaults) == false)

let savedAnchor = MiniCapsuleAnchor(edge: .leading, ratio: 0.35)
MiniChromePreferences.setCapsuleAnchor(savedAnchor, in: prefDefaults)
let loadedAnchor = MiniChromePreferences.capsuleAnchor(in: prefDefaults)
precondition(loadedAnchor.edge == .leading && abs(loadedAnchor.ratio - 0.35) < 0.001)
precondition(MiniCapsuleAnchor.decode("invalid") == .default)
prefDefaults.removePersistentDomain(forName: prefSuite)

let safeRect = CGRect(x: 0, y: 47, width: 375, height: 731)
let capSize = CGSize(width: 60, height: 30)
let defaultPt = MiniCapsuleSnapper.center(for: .default, in: safeRect, capsuleSize: capSize)
precondition(abs(defaultPt.x - (safeRect.maxX - MiniCapsuleSnapper.edgeInset - capSize.width / 2)) < 0.5)
let snapLeft = MiniCapsuleSnapper.snap(center: CGPoint(x: 40, y: 260), in: safeRect, capsuleSize: capSize)
precondition(snapLeft.anchor.edge == .leading && abs(snapLeft.center.x - (safeRect.minX + MiniCapsuleSnapper.edgeInset + capSize.width / 2)) < 0.5)
let snapTop = MiniCapsuleSnapper.snap(center: CGPoint(x: 190, y: 55), in: safeRect, capsuleSize: capSize)
precondition(snapTop.anchor.edge == .top && abs(snapTop.center.y - (safeRect.minY + MiniCapsuleSnapper.topInset + capSize.height / 2)) < 0.5)
let snapBottomClamped = MiniCapsuleSnapper.snap(center: CGPoint(x: 360, y: 900), in: safeRect, capsuleSize: capSize)
precondition(snapBottomClamped.anchor.edge == .trailing && snapBottomClamped.center.y <= safeRect.maxY - MiniCapsuleSnapper.bottomClearance - capSize.height / 2 + 0.5)

var scrollTracker = MiniScrollCollapseTracker()
precondition(scrollTracker.update(scrollY: 0, isCollapsed: false) == nil)
precondition(scrollTracker.update(scrollY: -20, isCollapsed: false) == nil)
precondition(scrollTracker.update(scrollY: 30, isCollapsed: false) == nil)
precondition(scrollTracker.update(scrollY: 60, isCollapsed: false) == true)
precondition(scrollTracker.update(scrollY: 120, isCollapsed: true) == nil)
precondition(scrollTracker.update(scrollY: 100, isCollapsed: true) == nil)
precondition(scrollTracker.update(scrollY: 70, isCollapsed: true) == false)
precondition(scrollTracker.update(scrollY: 160, isCollapsed: false) == true)
precondition(scrollTracker.update(scrollY: 10, isCollapsed: true) == false)
scrollTracker.reset()
precondition(scrollTracker.update(scrollY: 300, isCollapsed: false) == nil)

precondition(MiniHeaderTone.classify(red: 1, green: 1, blue: 1, alpha: 1) == .lightBackground)
precondition(MiniHeaderTone.classify(red: 0.08, green: 0.08, blue: 0.1, alpha: 1) == .darkBackground)
precondition(MiniHeaderTone.classify(red: 1, green: 1, blue: 1, alpha: 0.2) == nil)

// 120Hz dynamic toolbar continuous state machine
var dyn = MiniDynamicToolbarState(maxHeight: 46, initiallyCollapsed: false)
precondition(dyn.isExpanded && !dyn.isCollapsed && dyn.progress == 0)
precondition(dyn.applyCompositorScroll(scrollY: 0, contentHeight: 2400, viewportHeight: 800) == nil)
precondition(dyn.applyCompositorScroll(scrollY: 20, contentHeight: 2400, viewportHeight: 800) == 20)
precondition(dyn.applyCompositorScroll(scrollY: 60, contentHeight: 2400, viewportHeight: 800) == 46)
precondition(dyn.isCollapsed && dyn.snapTargetCollapsed(velocityY: 0, scrollY: 60) == true)
precondition(dyn.applyCompositorScroll(scrollY: 36, contentHeight: 2400, viewportHeight: 800) == 22)
precondition(dyn.snapTargetCollapsed(velocityY: -0.6, scrollY: 36) == false)
precondition(dyn.snapTargetCollapsed(velocityY: 0.6, scrollY: 36) == true)
precondition(dyn.applyCompositorScroll(scrollY: 8, contentHeight: 2400, viewportHeight: 800) == 0)
precondition(dyn.isExpanded)
precondition(dyn.applyInteractiveDelta(25) == 25)
precondition(dyn.snapTargetCollapsed(velocityY: 0) == true)
precondition(dyn.applyInteractiveDelta(-10) == 15)
precondition(dyn.snapTargetCollapsed(velocityY: 0) == false)
dyn.setMaxHeight(0)
precondition(dyn.hiddenOffset == 0 && dyn.progress == 0)

print("PASS: safe resume URLs, Antigravity pairing link parser, minichat:// deep links, LRU hot-swipe pool, page zoom, chrome preferences, capsule snapper, scroll collapse and 120Hz dynamic toolbar")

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
        precondition(mobile.mode == .standard)
        precondition(mobile.userAgentMode == 0 && mobile.viewportMode == 0)
        precondition(mobile.userAgentOverride?.contains("Android 15; \(marker); rv:162.0") == true)
        precondition(mobile.userAgentOverride?.contains("Mobile Safari/") == false)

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
