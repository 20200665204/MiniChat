// Derived from GPT-13 fcf6960. Modified by MiniChat, GPL-3.0. See NOTICE.md.
import Foundation

enum GPTUserAgentMode: Equatable {
    case standard
    case desktop
    case googleAuthentication
    case googleMobileCompatibility
}

struct GPTUserAgentConfiguration: Equatable {
    static let unconfigured = GPTUserAgentConfiguration(
        mode: .standard,
        userAgentOverride: nil,
        platformOverride: nil,
        appVersionOverride: nil,
        oscpuOverride: nil,
        buildIDOverride: nil,
        userAgentMode: 0,
        viewportMode: 0
    )

    let mode: GPTUserAgentMode
    let userAgentOverride: String?
    let platformOverride: String?
    let appVersionOverride: String?
    let oscpuOverride: String?
    let buildIDOverride: String?
    let userAgentMode: Int
    let viewportMode: Int
}

enum GPTDesktopModeStore {
    private static let keyPrefix = "MiniChat.desktopMode."

    static func prefersDesktop(
        for platform: ChatPlatform,
        in defaults: UserDefaults = .standard
    ) -> Bool {
        guard !platform.usesEnhancedChatSurface else { return false }
        return defaults.bool(forKey: keyPrefix + platform.rawValue)
    }

    static func setPrefersDesktop(
        _ enabled: Bool,
        for platform: ChatPlatform,
        in defaults: UserDefaults = .standard
    ) {
        guard !platform.usesEnhancedChatSurface else { return }
        if enabled {
            defaults.set(true, forKey: keyPrefix + platform.rawValue)
        } else {
            defaults.removeObject(forKey: keyPrefix + platform.rawValue)
        }
    }
}

struct GPTUserAgentPolicy {
    let device: ChatDevice
    let platform: ChatPlatform

    init(device: ChatDevice, platform: ChatPlatform = .chatGPT) {
        self.device = device
        self.platform = platform
    }

    func configuration(
        for url: URL?,
        geckoVersion: String,
        prefersDesktopMode: Bool = false
    ) -> GPTUserAgentConfiguration {
        let geckoMajorVersion = geckoVersion
            .split(whereSeparator: { !$0.isNumber })
            .first
            .map(String.init) ?? "0"
        let chromeMajorVersion = (Int(geckoMajorVersion) ?? 0) + 4

        if isGoogleAuthenticationURL(url) {
            // Match Reynard's Google compatibility profile. Google otherwise sees
            // the unusual iOS + Gecko combination and can reject the sign-in page
            // before the user reaches the account authorization step.
            let userAgent = "Mozilla/5.0 (Linux; Android 15; Nexus 5 Build/MRA58N) "
                + "FxQuantum/\(geckoMajorVersion).0 AppleWebKit/537.36 (KHTML, like Gecko) "
                + "Chrome/\(chromeMajorVersion).0.0.0 Mobile Safari/537.36"

            return GPTUserAgentConfiguration(
                mode: .googleAuthentication,
                userAgentOverride: userAgent,
                platformOverride: "Linux armv81",
                appVersionOverride: "5.0 (Android 15)",
                oscpuOverride: "Linux armv81",
                buildIDOverride: nil,
                userAgentMode: 0,
                viewportMode: 0
            )
        }

        if prefersDesktopMode {
            return GPTUserAgentConfiguration(
                mode: .desktop,
                userAgentOverride: "Mozilla/5.0 (Macintosh; Intel Mac OS X 10.15; rv:\(geckoMajorVersion).0) "
                    + "Gecko/20100101 Firefox/\(geckoMajorVersion).0",
                platformOverride: "MacIntel",
                appVersionOverride: "5.0 (Macintosh)",
                oscpuOverride: "Intel Mac OS X 10.15",
                buildIDOverride: nil,
                userAgentMode: 1,
                viewportMode: 1
            )
        }

        // Google Drive, Photos and Antigravity use Reynard's verified Android
        // Chrome compatibility profile in mobile/tablet mode so responsive
        // toolbars, pickers and WebRTC/SPA flows render without legacy fallbacks.
        if platform.prefersGoogleMobileCompatUA, isGoogleServiceURL(url) {
            let userAgent: String
            if device == .tablet {
                userAgent = "Mozilla/5.0 (Linux; Android 15; Pixel Tablet) "
                    + "FxQuantum/\(geckoMajorVersion).0 AppleWebKit/537.36 (KHTML, like Gecko) "
                    + "Chrome/\(chromeMajorVersion).0.0.0 Safari/537.36"
            } else {
                userAgent = "Mozilla/5.0 (Linux; Android 15; Nexus 5 Build/MRA58N) "
                    + "FxQuantum/\(geckoMajorVersion).0 AppleWebKit/537.36 (KHTML, like Gecko) "
                    + "Chrome/\(chromeMajorVersion).0.0.0 Mobile Safari/537.36"
            }
            return GPTUserAgentConfiguration(
                mode: .googleMobileCompatibility,
                userAgentOverride: userAgent,
                platformOverride: "Linux armv81",
                appVersionOverride: "5.0 (Android 15)",
                oscpuOverride: "Linux armv81",
                buildIDOverride: nil,
                userAgentMode: 0,
                viewportMode: 0
            )
        }

        // Keep Gecko's responsive viewport on both devices. Desktop mode
        // would ignore the site's device-width viewport and shrink the page.
        let formFactor = device == .tablet ? "Tablet" : "Mobile"
        return GPTUserAgentConfiguration(
            mode: .standard,
            userAgentOverride: "Mozilla/5.0 (Android 15; \(formFactor); rv:\(geckoMajorVersion).0) "
                + "Gecko/\(geckoMajorVersion).0 Firefox/\(geckoMajorVersion).0",
            platformOverride: "Linux armv81",
            appVersionOverride: "5.0 (Android 15)",
            oscpuOverride: "Linux armv81",
            buildIDOverride: nil,
            userAgentMode: 0,
            viewportMode: 0
        )
    }

    private func normalizedHost(_ url: URL?) -> String? {
        guard let host = url?.host?
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: ".")),
              !host.isEmpty else {
            return nil
        }
        return host
    }

    private func isGoogleAuthenticationURL(_ url: URL?) -> Bool {
        guard let host = normalizedHost(url) else { return false }
        return GPTNavigationPolicy.googleAuthenticationHosts.contains(host)
    }

    private func isGoogleServiceURL(_ url: URL?) -> Bool {
        guard let host = normalizedHost(url) else { return false }
        return host == "google.com"
            || host.hasSuffix(".google.com")
            || host == "antigravity.google"
    }
}
