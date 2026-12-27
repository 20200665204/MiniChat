// Derived from GPT-13 fcf6960. Modified by MiniChat, GPL-3.0. See NOTICE.md.
import Foundation

enum GPTNavigationDecision: Equatable {
    case allowInApp
    case openExternally
    case deny
}

enum GPTNavigationTarget: Equatable {
    case current
    case newWindow
}

struct GPTNavigationContext: Equatable {
    let isTopLevel: Bool
    let target: GPTNavigationTarget
    let hasUserGesture: Bool
    let isRedirect: Bool
    let triggerURL: URL?
    let authenticationFlowActive: Bool
}

enum ChatPlatform: String, CaseIterable {
    case chatGPT, gemini

    var title: String { self == .chatGPT ? "ChatGPT" : "Gemini" }
    var homeURL: URL {
        switch self {
        case .chatGPT: return URL(string: "https://chatgpt.com/")!
        case .gemini: return URL(string: "https://gemini.google.com/app")!
        }
    }

    var loginURL: URL {
        switch self {
        case .chatGPT: return URL(string: "https://chatgpt.com/auth/login")!
        case .gemini: return URL(string: "https://accounts.google.com/ServiceLogin?continue=https%3A%2F%2Fgemini.google.com%2Fapp")!
        }
    }

    func initialURL(reachedChatHome: Bool) -> URL {
        self == .chatGPT && !reachedChatHome ? loginURL : homeURL
    }

    func windowID() -> String {
        let prefix = self == .chatGPT ? "MiniChatGPT-" : "MiniChatGemini-"
        return prefix + UUID().uuidString.replacingOccurrences(of: "-", with: "")
    }

    static let lastKey = "MiniChat.lastPlatform"
    static func restored(in defaults: UserDefaults = .standard) -> ChatPlatform {
        ChatPlatform(rawValue: defaults.string(forKey: lastKey) ?? "") ?? .chatGPT
    }
}

struct GPTNavigationPolicy {
    let platform: ChatPlatform

    init(_ platform: ChatPlatform = .chatGPT) { self.platform = platform }

    private static let chatGPTHosts: Set<String> = [
        "chatgpt.com",
        "chat.openai.com",
    ]

    private static let authenticationHosts: Set<String> = [
        "auth.openai.com",
        "auth0.openai.com",
        "accounts.google.com",
        "appleid.apple.com",
        "login.live.com",
        "login.microsoftonline.com",
    ]

    private static let challengeHosts: Set<String> = [
        "challenges.cloudflare.com",
    ]

    private static let chatGPTAssetDomains: Set<String> = [
        "oaistatic.com",
        "oaiusercontent.com",
    ]

    private static let externallyHandledSchemes: Set<String> = [
        "mailto",
        "tel",
        "sms",
        "facetime",
        "facetime-audio",
    ]

    func decision(for url: URL?, context: GPTNavigationContext) -> GPTNavigationDecision {
        guard let url,
              let scheme = url.scheme?.lowercased(),
              !scheme.isEmpty else {
            return .deny
        }

        // The restriction is deliberately top-level only. Both sites rely on
        // cross-origin APIs, scripts, frames, images and challenge resources.
        guard context.isTopLevel else {
            return .allowInApp
        }

        if scheme == "about" || scheme == "blob" || scheme == "data" {
            return .allowInApp
        }

        if Self.externallyHandledSchemes.contains(scheme) {
            return context.hasUserGesture ? .openExternally : .deny
        }

        guard scheme == "http" || scheme == "https",
              let host = normalizedHost(url) else {
            return .deny
        }

        guard scheme == "https" else { return context.hasUserGesture ? .openExternally : .deny }
        if isPlatformHost(host) {
            return .allowInApp
        }

        if isAuthenticationHost(host) {
            if context.authenticationFlowActive || beganFromPlatform(context.triggerURL) || (platform == .gemini && beganFromTrustedFlow(context.triggerURL)) {
                return .allowInApp
            }
            return context.hasUserGesture ? .openExternally : .deny
        }

        if isChallengeHost(host) {
            return beganFromTrustedFlow(context.triggerURL) ? .allowInApp : .deny
        }

        if isPlatformAssetHost(host) {
            return beganFromTrustedFlow(context.triggerURL) ? .allowInApp : .deny
        }

        // A link explicitly activated by the user is safe to hand to the
        // system browser. Silent redirects to an unrelated site are blocked.
        if context.hasUserGesture || context.target == .newWindow {
            return .openExternally
        }

        return .deny
    }

    func beginsAuthenticationFlow(_ url: URL?) -> Bool {
        guard let url,
              let host = normalizedHost(url) else {
            return false
        }
        return isAuthenticationHost(host)
    }

    func completesAuthenticationFlow(_ url: URL?) -> Bool {
        guard let url,
              let host = normalizedHost(url) else {
            return false
        }
        return isPlatformHost(host)
    }

    private func beganFromPlatform(_ triggerURL: URL?) -> Bool {
        guard let triggerURL,
              let host = normalizedHost(triggerURL) else {
            return false
        }
        return isPlatformHost(host)
    }

    private func beganFromTrustedFlow(_ triggerURL: URL?) -> Bool {
        guard let triggerURL,
              let host = normalizedHost(triggerURL) else {
            return false
        }
        return isPlatformHost(host) || isAuthenticationHost(host) || isChallengeHost(host)
    }

    private func normalizedHost(_ url: URL) -> String? {
        guard let host = url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")),
              !host.isEmpty else {
            return nil
        }
        return host
    }

    private func isPlatformHost(_ host: String) -> Bool {
        if platform == .gemini { return host == "gemini.google.com" }
        return Self.chatGPTHosts.contains(host) || host.hasSuffix(".chatgpt.com")
    }

    private func isAuthenticationHost(_ host: String) -> Bool {
        if platform == .gemini {
            return ["accounts.google.com", "accounts.google.cn", "consent.google.com",
                    "myaccount.google.com"].contains(host)
        }
        return Self.authenticationHosts.contains(host)
    }

    private func isChallengeHost(_ host: String) -> Bool {
        if platform == .gemini { return host == "recaptcha.google.com" }
        return Self.challengeHosts.contains(host)
    }

    private func isPlatformAssetHost(_ host: String) -> Bool {
        if platform == .gemini { return host == "googleusercontent.com" || host.hasSuffix(".googleusercontent.com") }
        return Self.chatGPTAssetDomains.contains { domain in
            host == domain || host.hasSuffix("." + domain)
        }
    }
}
