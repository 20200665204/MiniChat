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

enum MiniStorageContainer: String, Equatable {
    case `default`
    case google

    var sessionContextId: String? {
        self == .google ? "gvctx67656d696e69" : nil
    }

    // Consumed and cleared during GeckoView window init for popup child sessions.
    var childContextMarker: String? {
        self == .google ? "minichat-ctx:gvctx67656d696e69" : nil
    }

    var permissionPrefix: String {
        self == .google ? "gemini:" : ""
    }
}

enum MiniAppSurfaceMode: Equatable {
    case enhancedChat
    case antigravityMobile
    case webApp
}

enum MiniAppGroup: String, CaseIterable {
    case ai = "AI 与开发"
    case google = "Google 应用"
}

enum ChatPlatform: String, CaseIterable {
    case chatGPT
    case gemini
    case antigravity
    case googleDrive
    case googlePhotos

    var title: String {
        switch self {
        case .chatGPT: return "ChatGPT"
        case .gemini: return "Gemini"
        case .antigravity: return "Antigravity"
        case .googleDrive: return "Google 云端硬盘"
        case .googlePhotos: return "Google 相册"
        }
    }

    var shortTitle: String {
        switch self {
        case .chatGPT: return "ChatGPT"
        case .gemini: return "Gemini"
        case .antigravity: return "Antigravity"
        case .googleDrive: return "云端硬盘"
        case .googlePhotos: return "Google 相册"
        }
    }

    var container: MiniStorageContainer {
        self == .chatGPT ? .default : .google
    }

    var surfaceMode: MiniAppSurfaceMode {
        switch self {
        case .chatGPT, .gemini: return .enhancedChat
        case .antigravity: return .antigravityMobile
        case .googleDrive, .googlePhotos: return .webApp
        }
    }

    var usesEnhancedChatSurface: Bool {
        surfaceMode == .enhancedChat
    }

    var constrainsPhoneWidth: Bool {
        surfaceMode == .enhancedChat
    }

    var supportsPopupSessions: Bool {
        !usesEnhancedChatSurface
    }

    var preconnectURLs: [String] {
        switch self {
        case .chatGPT:
            return ["https://chatgpt.com", "https://cdn.oaistatic.com"]
        case .gemini:
            return ["https://gemini.google.com", "https://www.gstatic.com"]
        case .antigravity:
            return ["https://antigravity.google.com", "https://www.gstatic.com"]
        case .googleDrive:
            return ["https://drive.google.com", "https://www.gstatic.com"]
        case .googlePhotos:
            return ["https://photos.google.com", "https://www.gstatic.com", "https://lh3.googleusercontent.com"]
        }
    }

    var group: MiniAppGroup {
        switch self {
        case .chatGPT, .gemini, .antigravity: return .ai
        case .googleDrive, .googlePhotos: return .google
        }
    }

    var urlSlug: String {
        switch self {
        case .chatGPT: return "chatgpt"
        case .gemini: return "gemini"
        case .antigravity: return "antigravity"
        case .googleDrive: return "drive"
        case .googlePhotos: return "photos"
        }
    }

    static func fromSlug(_ raw: String) -> ChatPlatform? {
        switch raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "chatgpt", "gpt": return .chatGPT
        case "gemini": return .gemini
        case "antigravity", "agy": return .antigravity
        case "drive", "googledrive", "google-drive", "google_drive": return .googleDrive
        case "photos", "googlephotos", "google-photos", "google_photos": return .googlePhotos
        default: return nil
        }
    }

    var homeURL: URL {
        switch self {
        case .chatGPT: return URL(string: "https://chatgpt.com/")!
        case .gemini: return URL(string: "https://gemini.google.com/app")!
        case .antigravity: return URL(string: "https://antigravity.google.com/")!
        case .googleDrive: return URL(string: "https://drive.google.com/drive/my-drive")!
        case .googlePhotos: return URL(string: "https://photos.google.com/")!
        }
    }

    var loginURL: URL {
        switch self {
        case .chatGPT:
            return URL(string: "https://chatgpt.com/auth/login")!
        case .gemini:
            return URL(string: "https://accounts.google.com/ServiceLogin?continue=https%3A%2F%2Fgemini.google.com%2Fapp")!
        case .antigravity:
            return URL(string: "https://accounts.google.com/ServiceLogin?continue=https%3A%2F%2Fantigravity.google.com%2F")!
        case .googleDrive:
            return URL(string: "https://accounts.google.com/ServiceLogin?continue=https%3A%2F%2Fdrive.google.com%2Fdrive%2Fmy-drive")!
        case .googlePhotos:
            return URL(string: "https://accounts.google.com/ServiceLogin?continue=https%3A%2F%2Fphotos.google.com%2F")!
        }
    }

    func windowID() -> String {
        let prefix: String
        switch self {
        case .chatGPT: prefix = "MiniChatGPT-"
        case .gemini: prefix = "MiniChatGemini-"
        case .antigravity, .googleDrive, .googlePhotos: prefix = "MiniChatGoogle-"
        }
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

    private static let chatGPTAuthenticationHosts: Set<String> = [
        "auth.openai.com",
        "auth0.openai.com",
        "accounts.google.com",
        "appleid.apple.com",
        "login.live.com",
        "login.microsoftonline.com",
    ]

    static let googleAuthenticationHosts: Set<String> = [
        "accounts.google.com",
        "accounts.google.cn",
        "consent.google.com",
        "myaccount.google.com",
        "gds.google.com",
        "accounts.youtube.com",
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

        // The restriction is deliberately top-level only. Sites rely on
        // cross-origin APIs, scripts, frames, pickers, images and challenges.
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

        if isAuthenticationURL(url, host: host) {
            if context.authenticationFlowActive
                || beganFromPlatform(context.triggerURL)
                || (platform.container == .google && beganFromTrustedFlow(context.triggerURL)) {
                return .allowInApp
            }
            return context.hasUserGesture ? .openExternally : .deny
        }

        if isChallengeURL(url, host: host) {
            return beganFromTrustedFlow(context.triggerURL) ? .allowInApp : .deny
        }

        if isSupportingFlowURL(url, host: host) {
            if platform == .googlePhotos || beganFromTrustedFlow(context.triggerURL) || context.authenticationFlowActive {
                return .allowInApp
            }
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
        return isAuthenticationURL(url, host: host)
    }

    func completesAuthenticationFlow(_ url: URL?) -> Bool {
        guard let url,
              let host = normalizedHost(url) else {
            return false
        }
        return isPlatformHost(host)
    }

    func isPrimaryHost(_ url: URL?) -> Bool {
        guard let url,
              url.scheme?.lowercased() == "https",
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
        return isPlatformHost(host)
            || isAuthenticationURL(triggerURL, host: host)
            || isChallengeURL(triggerURL, host: host)
            || isSupportingFlowURL(triggerURL, host: host)
    }

    private func normalizedHost(_ url: URL) -> String? {
        guard let host = url.host?.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")),
              !host.isEmpty else {
            return nil
        }
        return host
    }

    private func isPlatformHost(_ host: String) -> Bool {
        switch platform {
        case .chatGPT:
            return Self.chatGPTHosts.contains(host) || host.hasSuffix(".chatgpt.com")
        case .gemini:
            return host == "gemini.google.com"
        case .antigravity:
            return host == "antigravity.google.com" || host == "antigravity.google"
        case .googleDrive:
            return host == "drive.google.com"
                || host == "docs.google.com"
                || host == "sheets.google.com"
                || host == "slides.google.com"
        case .googlePhotos:
            return host == "photos.google.com"
        }
    }

    private func isAuthenticationURL(_ url: URL, host: String) -> Bool {
        switch platform {
        case .chatGPT:
            return Self.chatGPTAuthenticationHosts.contains(host)
        case .gemini, .googleDrive, .googlePhotos:
            return Self.googleAuthenticationHosts.contains(host)
        case .antigravity:
            if Self.googleAuthenticationHosts.contains(host) {
                return true
            }
            if host == "github.com" {
                let path = url.path.lowercased()
                return path == "/login"
                    || path.hasPrefix("/login/")
                    || path == "/session"
                    || path.hasPrefix("/sessions/")
                    || path.hasPrefix("/apps/")
                    || path.hasPrefix("/settings/installations")
                    || path.hasPrefix("/settings/connections")
                    || path.hasPrefix("/oauth/")
            }
            return false
        }
    }

    private func isChallengeURL(_ url: URL, host: String) -> Bool {
        if platform == .chatGPT {
            return Self.challengeHosts.contains(host)
        }
        if host == "recaptcha.google.com" || host == "www.recaptcha.net" {
            return true
        }
        if host == "www.google.com" {
            let path = url.path.lowercased()
            return path.hasPrefix("/recaptcha/") || path.hasPrefix("/accounts/")
        }
        return false
    }

    // Google Photos unauthenticated visits redirect to www.google.com/photos/about/
    // before entering accounts.google.com; Antigravity Remote Agents can open
    // Drive/Docs file pickers or Google Cloud authorization sheets.
    private func isSupportingFlowURL(_ url: URL, host: String) -> Bool {
        switch platform {
        case .antigravity:
            return host == "docs.google.com"
                || host == "drive.google.com"
                || host == "console.cloud.google.com"
        case .googlePhotos:
            if host == "www.google.com" || host == "google.com" {
                let path = url.path.lowercased()
                return path == "/photos" || path.hasPrefix("/photos/")
            }
            return false
        case .chatGPT, .gemini, .googleDrive:
            return false
        }
    }

    private func isPlatformAssetHost(_ host: String) -> Bool {
        if platform == .chatGPT {
            return Self.chatGPTAssetDomains.contains { domain in
                host == domain || host.hasSuffix("." + domain)
            }
        }
        return host == "googleusercontent.com"
            || host.hasSuffix(".googleusercontent.com")
            || host == "drive.usercontent.google.com"
            || host == "storage.googleapis.com"
            || host == "gstatic.com"
            || host.hasSuffix(".gstatic.com")
    }
}
