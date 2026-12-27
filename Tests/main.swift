import Foundation
let policy = GPTNavigationPolicy()
func check(_ raw: String, _ expected: GPTNavigationDecision, from: URL? = nil, tap: Bool = false, login: Bool = false) {
    let context = GPTNavigationContext(isTopLevel: true, target: .current, hasUserGesture: tap,
                                      isRedirect: !tap, triggerURL: from, authenticationFlowActive: login)
    precondition(policy.decision(for: URL(string: raw), context: context) == expected, raw)
}
precondition(GPTNavigationPolicy.loginURL.absoluteString == "https://chatgpt.com/auth/login")
check(GPTNavigationPolicy.loginURL.absoluteString, .allowInApp)
check(GPTNavigationPolicy.homeURL.absoluteString, .allowInApp)
check("https://auth.openai.com/log-in", .allowInApp, from: GPTNavigationPolicy.loginURL)
check("https://accounts.google.com/", .allowInApp, login: true)
check("https://appleid.apple.com/", .allowInApp, login: true)
check("https://login.microsoftonline.com/", .allowInApp, login: true)
check("https://chatgpt.com/c/example", .allowInApp, login: true)
check("https://example.org", .openExternally, tap: true)
check("https://chatgpt.com.invalid/", .deny)
check("http://chatgpt.com/", .deny)
print("PASS: login, home, identity providers, chat return, outbound navigation")
