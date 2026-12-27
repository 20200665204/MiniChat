// Derived from GPT-13 fcf6960. Modified by MiniChat, GPL-3.0. See NOTICE.md.
import Foundation

enum GPTUserAgentMode: Equatable {
    case standard
    case googleAuthentication
}

struct GPTUserAgentConfiguration: Equatable {
    static let unconfigured = GPTUserAgentConfiguration(
        mode: .standard,
        userAgentOverride: nil,
        platformOverride: nil,
        appVersionOverride: nil,
        oscpuOverride: nil,
        buildIDOverride: nil
    )

    let mode: GPTUserAgentMode
    let userAgentOverride: String?
    let platformOverride: String?
    let appVersionOverride: String?
    let oscpuOverride: String?
    let buildIDOverride: String?
}

struct GPTUserAgentPolicy {
    let device: ChatDevice

    func configuration(for url: URL?, geckoVersion: String) -> GPTUserAgentConfiguration {
        let geckoMajorVersion = geckoVersion
            .split(whereSeparator: { !$0.isNumber })
            .first
            .map(String.init) ?? "0"

        guard isGoogleAuthenticationURL(url) else {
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
                buildIDOverride: nil
            )
        }

        let chromeMajorVersion = (Int(geckoMajorVersion) ?? 0) + 4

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
            buildIDOverride: nil
        )
    }

    private static let googleAuthHosts: Set<String> = [
        "accounts.google.com",
        "accounts.google.cn",
        "consent.google.com",
        "myaccount.google.com",
    ]

    private func isGoogleAuthenticationURL(_ url: URL?) -> Bool {
        guard let host = url?.host?
            .lowercased()
            .trimmingCharacters(in: CharacterSet(charactersIn: ".")) else {
            return false
        }
        return Self.googleAuthHosts.contains(host)
    }
}
