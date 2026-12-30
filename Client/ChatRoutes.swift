// SPDX-License-Identifier: GPL-3.0
import Foundation

struct ChatLink: Equatable, Hashable {
    let url: URL
    let title: String
    let section: String
}

private enum ChatRouteRegex {
    static let chatGPTPath = try! NSRegularExpression(
        pattern: #"^/(?:c/[A-Za-z0-9_-]+|g/[A-Za-z0-9_-]+(?:/(?:c/[A-Za-z0-9_-]+|project))?)?/?$"#
    )
    static let geminiPath = try! NSRegularExpression(
        pattern: #"^/(?:u/[0-9]+/)?app(?:/[A-Za-z0-9_-]+)?/?$"#
    )
    static let monthSection = try! NSRegularExpression(
        pattern: #"^(?:\d{4}\s*年\s*\d{1,2}\s*月|(?:January|February|March|April|May|June|July|August|September|October|November|December)(?:\s+\d{4})?)$"#
    )
    static let geminiProfileHome = try! NSRegularExpression(
        pattern: #"^/u/[0-9]{1,5}/app$"#
    )
    static let urlExtract = try! NSRegularExpression(
        pattern: #"https?://[^\s"'<>]+"#,
        options: [.caseInsensitive]
    )

    static func matches(_ regex: NSRegularExpression, in text: String) -> Bool {
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.firstMatch(in: text, range: range) != nil
    }
}

extension ChatPlatform {
    // Only expose normal chat routes in the native sidebar. Authentication
    // redirects, shared links, private query parameters and assets stay out.
    func chatPath(_ url: URL) -> String? {
        guard usesEnhancedChatSurface,
              url.scheme == "https", url.host == homeURL.host, url.port == nil,
              url.user == nil, url.password == nil,
              let path = URLComponents(url: url, resolvingAgainstBaseURL: false)?.percentEncodedPath
        else { return nil }
        let regex = self == .chatGPT ? ChatRouteRegex.chatGPTPath : ChatRouteRegex.geminiPath
        return ChatRouteRegex.matches(regex, in: path) ? path : nil
    }

    func startPage(from url: URL) -> URL {
        guard self == .gemini, let path = chatPath(url), path.hasPrefix("/u/"),
              let range = path.range(of: "/app") else { return homeURL }
        return URL(string: String(path[..<range.upperBound]), relativeTo: homeURL)?.absoluteURL ?? homeURL
    }

    func threadURL(_ url: URL, on page: URL) -> URL? {
        guard usesEnhancedChatSurface,
              let path = chatPath(url), chatPath(page) != nil,
              startPage(from: url) == startPage(from: page) else { return nil }
        if self == .chatGPT {
            guard path.contains("/c/") else { return nil }
        } else if path.hasSuffix("/app") || path.hasSuffix("/app/") { return nil }
        return URL(string: path, relativeTo: homeURL)?.absoluteURL
    }

    func links(_ rows: [[String: String]], on page: URL) -> [ChatLink] {
        guard usesEnhancedChatSurface else { return [] }
        var seen = Set<URL>()
        return rows.prefix(150).compactMap { item in
            guard let raw = item["url"], let url = URL(string: raw),
                  let safe = threadURL(url, on: page),
                  let title = item["title"]?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty, seen.insert(safe).inserted else { return nil }
            let section = Self.normalizedSection(item["section"])
            return ChatLink(url: safe, title: String(title.prefix(150)), section: section)
        }
    }

    private static let fixedSections: Set<String> = [
        "置顶", "今天", "昨天", "近 7 天", "近 30 天", "最近对话"
    ]

    static func normalizedSection(_ raw: String?) -> String {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return "最近对话" }
        if fixedSections.contains(trimmed) { return trimmed }
        if trimmed.count <= 24, ChatRouteRegex.matches(ChatRouteRegex.monthSection, in: trimmed) {
            return trimmed
        }
        return "最近对话"
    }
}

enum ContentDispositionParser {
    // Parse RFC 5987 filename*= (UTF-8''...) first, then standard filename=.
    static func filename(from header: String?) -> String? {
        guard let header, !header.isEmpty else { return nil }
        let parts = splitParameters(header)
        var extended: String?
        var fallback: String?

        for part in parts.dropFirst() {
            guard let eq = part.firstIndex(of: "=") else { continue }
            let key = part[..<eq].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let rawValue = part[part.index(after: eq)...].trimmingCharacters(in: .whitespacesAndNewlines)
            if key == "filename*" {
                if let decoded = decodeRFC5987(unquote(rawValue)), !decoded.isEmpty {
                    extended = decoded
                }
            } else if key == "filename" {
                let value = unquote(rawValue)
                if !value.isEmpty { fallback = value }
            }
        }
        let chosen = extended ?? fallback
        guard let chosen else { return nil }
        let cleaned = chosen
            .replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/")
            .last
            .map(String.init)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard let cleaned, !cleaned.isEmpty, cleaned != ".", cleaned != ".." else { return nil }
        return cleaned
    }

    private static func splitParameters(_ header: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        var escaped = false
        for ch in header {
            if escaped {
                current.append(ch)
                escaped = false
            } else if ch == "\\" && inQuotes {
                escaped = true
            } else if ch == "\"" {
                inQuotes.toggle()
                current.append(ch)
            } else if ch == ";" && !inQuotes {
                result.append(current)
                current = ""
            } else {
                current.append(ch)
            }
        }
        result.append(current)
        return result
    }

    private static func unquote(_ value: String) -> String {
        if value.count >= 2, value.first == "\"", value.last == "\"" {
            return String(value.dropFirst().dropLast())
        }
        return value
    }

    private static func decodeRFC5987(_ value: String) -> String? {
        guard let firstQuote = value.firstIndex(of: "'") else { return nil }
        let rest = value[value.index(after: firstQuote)...]
        guard let secondQuote = rest.firstIndex(of: "'") else { return nil }
        let encoded = String(rest[rest.index(after: secondQuote)...])
        return encoded.removingPercentEncoding
    }
}

extension ChatPlatform {
    // The website, not a previous-launch flag, determines whether sign-in is
    // necessary. Never persist a login URL, conversation ID or query string.
    private static let profileKey = "MiniChat.geminiProfileHome"
    func initialURL(in defaults: UserDefaults = .standard) -> URL {
        guard self == .gemini, let path = defaults.string(forKey: Self.profileKey),
              ChatRouteRegex.matches(ChatRouteRegex.geminiProfileHome, in: path),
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

    var shortcutURLString: String {
        "minichat://open/\(urlSlug)"
    }

    // Safe in-memory restoration target after LRU or memory-pressure suspension.
    // Strips queries and fragments so tokens or private params are never retained.
    func safeResumeURL(from page: URL?) -> URL {
        guard !usesEnhancedChatSurface, let page,
              GPTNavigationPolicy(self).isPrimaryHost(page),
              page.port == nil, page.user == nil, page.password == nil,
              var components = URLComponents(url: page, resolvingAgainstBaseURL: false) else {
            return initialURL()
        }
        components.query = nil
        components.fragment = nil
        return components.url ?? homeURL
    }
}

enum AntigravityPairingLink {
    // Accept raw QR content or pasted terminal lines containing an
    // antigravity.google.com or antigravity.google remote-control link.
    static func extract(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return nil
        }

        let fullRange = NSRange(trimmed.startIndex..<trimmed.endIndex, in: trimmed)
        for match in ChatRouteRegex.urlExtract.matches(in: trimmed, range: fullRange) {
            guard let range = Range(match.range, in: trimmed) else { continue }
            var candidate = String(trimmed[range])
            while let last = candidate.last, ".,;)]}".contains(last) {
                candidate.removeLast()
            }
            guard let url = URL(string: candidate),
                  url.scheme?.lowercased() == "https",
                  url.port == nil,
                  url.user == nil,
                  url.password == nil,
                  let host = url.host?.lowercased(),
                  host == "antigravity.google.com" || host == "antigravity.google",
                  var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
                continue
            }

            // Normalize short antigravity.google /r/ or /remote/ handoff links onto
            // the web dashboard origin while keeping any pairing query intact.
            if host == "antigravity.google" {
                let path = components.path.lowercased()
                if path == "/r" || path.hasPrefix("/r/") || path == "/remote" || path.hasPrefix("/remote/") {
                    components.host = "antigravity.google.com"
                }
            }
            if let resolved = components.url {
                return resolved
            }
        }
        return nil
    }
}

struct MiniDeepLink: Equatable {
    let platform: ChatPlatform
    let targetURL: URL?

    // Supported formats:
    // - minichat://open/<slug>[?url=<https-url>]
    // - minichat://<slug>[?url=<https-url>]
    static func parse(_ url: URL) -> MiniDeepLink? {
        guard url.scheme?.lowercased() == "minichat",
              let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let host = (components.host ?? "").lowercased()
        let pathParts = components.path
            .split(separator: "/")
            .map(String.init)
            .filter { !$0.isEmpty }

        let slug: String?
        if host == "open" {
            slug = pathParts.first
        } else if !host.isEmpty {
            slug = host
        } else {
            slug = pathParts.first
        }

        guard let slug, let platform = ChatPlatform.fromSlug(slug) else {
            return nil
        }

        let rawTarget = components.queryItems?.first(where: { $0.name == "url" })?.value
        var resolvedTarget: URL?
        if let rawTarget, !rawTarget.isEmpty {
            if platform == .antigravity, let pairing = AntigravityPairingLink.extract(from: rawTarget) {
                resolvedTarget = pairing
            } else if let candidate = URL(string: rawTarget),
                      GPTNavigationPolicy(platform).isPrimaryHost(candidate),
                      candidate.port == nil, candidate.user == nil, candidate.password == nil {
                resolvedTarget = candidate
            }
        }

        return MiniDeepLink(platform: platform, targetURL: resolvedTarget)
    }
}

struct SessionPoolTracker: Equatable {
    private(set) var capacity: Int
    private(set) var activeOrder: [ChatPlatform] = []

    init(capacity: Int = 2) {
        self.capacity = max(1, capacity)
    }

    mutating func setCapacity(_ newCapacity: Int, keeping current: ChatPlatform?) -> [ChatPlatform] {
        capacity = max(1, newCapacity)
        if let current, activeOrder.contains(current) {
            activeOrder.removeAll { $0 == current }
            activeOrder.insert(current, at: 0)
        }
        guard activeOrder.count > capacity else { return [] }
        let evicted = Array(activeOrder[capacity...])
        activeOrder.removeSubrange(capacity...)
        return evicted
    }

    mutating func activate(_ platform: ChatPlatform) -> [ChatPlatform] {
        activeOrder.removeAll { $0 == platform }
        activeOrder.insert(platform, at: 0)
        guard activeOrder.count > capacity else { return [] }
        let evicted = Array(activeOrder[capacity...])
        activeOrder.removeSubrange(capacity...)
        return evicted
    }

    mutating func evictBackground(keeping current: ChatPlatform?) -> [ChatPlatform] {
        let evicted = activeOrder.filter { $0 != current }
        activeOrder = current.map { [$0] } ?? []
        return evicted
    }

    func isHot(_ platform: ChatPlatform) -> Bool {
        activeOrder.contains(platform)
    }

    // 返回最近使用的上一个后台热驻留应用（供悬浮胶囊快拂 / 长按菜单 Alt-Tab 秒切）
    func previousHot(from current: ChatPlatform) -> ChatPlatform? {
        activeOrder.first(where: { $0 != current })
    }

    // 在热驻留应用间左右轻扫秒切；仅 1 个热会话时返回 nil，避免意外触发冷启动。
    func hotNeighbor(from current: ChatPlatform, step: Int) -> ChatPlatform? {
        guard step != 0, activeOrder.count >= 2 else { return nil }
        let ordered = ChatPlatform.allCases.filter { activeOrder.contains($0) }
        guard ordered.count >= 2, let index = ordered.firstIndex(of: current) else { return nil }
        let count = ordered.count
        let targetIndex = ((index + step) % count + count) % count
        let candidate = ordered[targetIndex]
        return candidate == current ? nil : candidate
    }
}

struct SurfaceReply: Decodable {
    enum State: String, Decodable { case ready, waiting, signin, site }
    let state: State
    let rows: [[String: String]]
    let bg: [Int]?
    let hash: String?
    let unchanged: Bool?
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
