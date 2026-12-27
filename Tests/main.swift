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
defaults.removePersistentDomain(forName: suite)
precondition(ChatPlatform.chatGPT.initialURL(reachedChatHome: false) == ChatPlatform.chatGPT.loginURL)
precondition(ChatPlatform.chatGPT.initialURL(reachedChatHome: true) == ChatPlatform.chatGPT.homeURL)
precondition(ChatPlatform.gemini.initialURL(reachedChatHome: false) == first)
print("PASS: Gemini entry, Google login, account return, separate provider routes, window IDs and platform restore")

for device in [ChatDevice.phone, .tablet] {
    let agent = GPTUserAgentPolicy(device: device)
    let marker = device == .phone ? "Mobile" : "Tablet"
    for provider in ChatPlatform.allCases {
        let home = agent.configuration(for: provider.homeURL, geckoVersion: "162.0.2")
        precondition(home.userAgentOverride?.contains("Android 15; \(marker); rv:162.0") == true)
        let google = agent.configuration(for: ChatPlatform.gemini.loginURL, geckoVersion: "162.0.2")
        precondition(google.mode == .googleAuthentication)
        precondition(google.userAgentOverride?.contains("Mobile Safari/") == true)
        let restored = agent.configuration(for: provider.homeURL, geckoVersion: "162.0.2")
        precondition(restored == home && restored.mode == .standard)
    }
}
print("PASS: ChatGPT and Gemini keep the device profile across Google authentication")
MainActor.assumeIsolated { testChatLayout() }
