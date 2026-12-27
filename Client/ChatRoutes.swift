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
            ? #"^/(?:c/[A-Za-z0-9_-]+|g/[A-Za-z0-9_-]+(?:/(?:c/[A-Za-z0-9_-]+|project))?)?/?$"#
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
        if trimmed.count <= 24,
           trimmed.range(of: #"^(?:\d{4}\s*年\s*\d{1,2}\s*月|(?:January|February|March|April|May|June|July|August|September|October|November|December)(?:\s+\d{4})?)$"#,
                         options: .regularExpression) != nil {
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
