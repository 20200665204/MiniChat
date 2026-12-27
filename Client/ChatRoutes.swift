// SPDX-License-Identifier: GPL-3.0
import Foundation

struct ChatLink: Equatable {
    let url: URL
    let title: String
    let section: String
}

extension ChatPlatform {
    // Only expose normal chat routes in the native sidebar. Authentication
    // redirects, shared links, private query parameters and assets stay out.
    func chatPath(_ url: URL) -> String? {
        guard url.scheme == "https", url.host == homeURL.host, url.port == nil,
              url.user == nil, url.password == nil,
              let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath
        else { return nil }
        let pattern = self == .chatGPT
            ? #"^/(?:c/[A-Za-z0-9_-]+|g/[A-Za-z0-9_-]+(?:/c/[A-Za-z0-9_-]+)?)?/?$"#
            : #"^/(?:u/[0-9]+/)?app(?:/[A-Za-z0-9_-]+)?/?$"#
        return path.range(of: pattern, options: .regularExpression) == nil ? nil : path
    }

    func startPage(from url: URL) -> URL {
        guard self == .gemini, let path = chatPath(url), path.hasPrefix("/u/"),
              let range = path.range(of: "/app") else { return homeURL }
        return URL(string: String(path[..<range.upperBound]), relativeTo: homeURL)?.absoluteURL ?? homeURL
    }

    func threadURL(_ url: URL, on page: URL) -> URL? {
        guard let path = chatPath(url), chatPath(page) != nil,
              startPage(from: url) == startPage(from: page) else { return nil }
        if self == .chatGPT {
            guard path.contains("/c/") else { return nil }
        } else if path.hasSuffix("/app") || path.hasSuffix("/app/") { return nil }
        return URL(string: path, relativeTo: homeURL)?.absoluteURL
    }

    func links(_ rows: [[String: String]], on page: URL) -> [ChatLink] {
        var seen = Set<URL>()
        return rows.prefix(150).compactMap { item in
            guard let raw = item["url"], let url = URL(string: raw),
                  let safe = threadURL(url, on: page),
                  let title = item["title"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty, seen.insert(safe).inserted else { return nil }
            let section = ["今天", "昨天", "近 7 天", "近 30 天"].first { $0 == item["section"] } ?? "最近对话"
            return ChatLink(url: safe, title: String(title.prefix(150)), section: section)
        }
    }
}

extension ChatPlatform {
    // The website, not a previous-launch flag, determines whether sign-in is
    // necessary. Never persist a login URL, conversation ID or query string.
    private static let profileKey = "MiniChat.geminiProfileHome"
    func initialURL(in defaults: UserDefaults = .standard) -> URL {
        guard self == .gemini, let path = defaults.string(forKey: Self.profileKey),
              path.range(of: #"^/u/[0-9]{1,5}/app$"#, options: .regularExpression) != nil,
              let url = URL(string: path, relativeTo: homeURL)?.absoluteURL,
              chatPath(url) != nil else { return homeURL }
        return url
    }

    func rememberHome(_ page: URL?, in defaults: UserDefaults = .standard) {
        guard self == .gemini else { return }
        let base = page.map { startPage(from: $0) } ?? homeURL
        if base == homeURL {
            defaults.removeObject(forKey: Self.profileKey)
        } else if defaults.string(forKey: Self.profileKey) != base.path {
            defaults.set(base.path, forKey: Self.profileKey)
        }
    }
}

struct SurfaceReply: Decodable {
    enum State: String, Decodable { case ready, waiting, signin, site }
    let state: State
    let rows: [[String: String]]
}

// One bounded sequence per page or explicit history request. Merely getting
// an empty response during hydration is not proof of logout or empty history.
enum SurfaceStep: Equatable {
    case done, retry(TimeInterval), showWebsite, unavailable
    static func next(_ state: SurfaceReply.State, attempt: Int, list: Bool,
                     hasLinks: Bool, openingWebsite: Bool, requested: Bool) -> SurfaceStep {
        if openingWebsite {
            if state == .site || state == .signin || attempt >= 2 { return .done }
            return .retry(0.7)
        }
        if state == .ready && (!list || hasLinks) { return .done }
        let delays = [0.35, 0.75, 1.4, 2.5, 4.0]
        let limit = requested && state == .ready ? 3 : delays.count
        if attempt < limit { return .retry(delays[attempt]) }
        if !list { return .done }
        return state == .signin && !requested ? .unavailable : .showWebsite
    }
}
