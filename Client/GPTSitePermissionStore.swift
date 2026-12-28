// Derived from GPT-13 fcf6960. Modified by MiniChat, GPL-3.0. See NOTICE.md.
import Foundation
import GeckoView

enum GPTSitePermissionStore {
    private static let defaultsKey = "GPTSitePermissions"

    static func decision(
        platform: ChatPlatform,
        for permission: ContentPermission.Permission,
        host: String
    ) -> Bool? {
        let values = UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Bool]
        return values?[key(for: permission, host: platform.container.permissionPrefix + host)]
    }

    static func setDecision(
        platform: ChatPlatform,
        _ allowed: Bool,
        for permission: ContentPermission.Permission,
        host: String
    ) {
        var values = UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Bool] ?? [:]
        values[key(for: permission, host: platform.container.permissionPrefix + host)] = allowed
        UserDefaults.standard.set(values, forKey: defaultsKey)
    }

    static func clear(platform: ChatPlatform) {
        guard var values = UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: Bool] else { return }
        if platform.container == .google {
            values = values.filter { !$0.key.hasPrefix("gemini:") }
        } else {
            values = values.filter { $0.key.hasPrefix("gemini:") }
        }
        UserDefaults.standard.set(values, forKey: defaultsKey)
    }

    static func clear() {
        UserDefaults.standard.removeObject(forKey: defaultsKey)
    }

    private static func key(for permission: ContentPermission.Permission, host: String) -> String {
        "\(host.lowercased())|\(permission.rawValue)"
    }
}
