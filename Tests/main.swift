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
let suite = "test." + UUID().uuidString
let defaults = UserDefaults(suiteName: suite)!
precondition(ChatPlatform.restored(in: defaults) == .chatGPT)
for platform in [ChatPlatform.gemini, .chatGPT, .gemini] {
    defaults.set(platform.rawValue, forKey: ChatPlatform.lastKey)
    precondition(ChatPlatform.restored(in: defaults) == platform)
    let prefix = platform == .chatGPT ? "MiniChatGPT-" : "MiniChatGemini-"
    precondition(platform.windowID().hasPrefix(prefix))
    precondition(platform.windowID() != platform.windowID())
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
defaults.removePersistentDomain(forName: suite)
print("PASS: cold launch uses provider home, never a forced login, profile slot only")
print("PASS: Gemini entry, Google login, account return, separate provider routes, window IDs and platform restore")

for device in [ChatDevice.phone, .tablet] {
    let agent = GPTUserAgentPolicy(device: device)
    let marker = device == .phone ? "Mobile" : "Tablet"
    for provider in ChatPlatform.allCases {
        let home = agent.configuration(for: provider.homeURL, geckoVersion: "162.0.2")
        precondition(home.userAgentOverride?.contains("Android 15; \(marker); rv:162.0") == true)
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
        let restored = agent.configuration(for: provider.homeURL, geckoVersion: "162.0.2")
        precondition(restored == home && restored.mode == .standard)
    }
}
print("PASS: ChatGPT and Gemini keep the device profile across Google authentication")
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
