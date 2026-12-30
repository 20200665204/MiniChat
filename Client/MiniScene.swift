// MiniChat • GPL-3.0. One window with container-isolated web app sessions.
import UIKit
import GeckoView

@objc(MiniChatSceneDelegate)
public final class MiniScene: UIResponder, UIWindowSceneDelegate {
    public var window: UIWindow?
    public func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        MiniRuntimeTuning.applyOnce()
        let incomingURL = connectionOptions.urlContexts.first?.url
        let launchPlatform = incomingURL.flatMap(MiniDeepLink.parse)?.platform ?? ChatPlatform.restored()
        MiniRuntimeTuning.preconnect(platform: launchPlatform)

        let win = UIWindow(windowScene: ws)
        win.backgroundColor = .systemBackground
        let host = PlatformHost()
        if let incomingURL {
            host.handleDeepLink(incomingURL)
        }
        win.rootViewController = host
        window = win
        win.makeKeyAndVisible()
    }
    public func scene(_ scene: UIScene, openURLContexts URLContexts: Set<UIOpenURLContext>) {
        guard let incomingURL = URLContexts.first?.url else { return }
        if let link = MiniDeepLink.parse(incomingURL) {
            MiniRuntimeTuning.preconnect(platform: link.platform)
        }
        (window?.rootViewController as? PlatformHost)?.handleDeepLink(incomingURL)
    }
    public func sceneDidBecomeActive(_ scene: UIScene) {
        (window?.rootViewController as? PlatformHost)?.activate(true)
    }
    public func sceneDidEnterBackground(_ scene: UIScene) {
        let host = window?.rootViewController as? PlatformHost
        host?.activate(false)
        host?.prepareForBackground()
    }
}

@MainActor
final class MiniUpdates {
    static let root = "https://github.com/20200665204/MiniChat/releases/latest"
    private static let skippedVersionKey = "MiniChat.skippedUpdateVersion"
    static func openReleases() {
        guard let url = URL(string: root) else { return }
        UIApplication.shared.open(url)
    }
    static func check(from host: UIViewController) {
        Task { [weak host] in
            // Give the selected site the first network requests on cold launch.
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard host != nil,
                  let feedURL = URL(string: root + "/download/updatefeed.json"),
                  let (data, response) = try? await URLSession.shared.data(from: feedURL),
                  (response as? HTTPURLResponse)?.statusCode == 200,
                  let doc = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let apps = doc["apps"] as? [[String: Any]],
                  let app = apps.first, app["bundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                  let versions = app["trollstore"] as? [[String: Any]],
                  let latest = versions.first?["version"] as? String,
                  let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                  latest.compare(current, options: .numeric) == .orderedDescending,
                  UserDefaults.standard.string(forKey: skippedVersionKey) != latest else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let host, host.viewIfLoaded?.window != nil, host.presentedViewController == nil else { return }
            let alert = UIAlertController(
                title: "MiniChat \(latest) 可用",
                message: "可在 TrollStore 中确认覆盖安装。",
                preferredStyle: .alert
            )
            alert.addAction(UIAlertAction(title: "稍后", style: .cancel))
            alert.addAction(UIAlertAction(title: "跳过此版本", style: .default) { _ in
                UserDefaults.standard.set(latest, forKey: skippedVersionKey)
            })
            alert.addAction(UIAlertAction(title: "查看版本", style: .default) { _ in openReleases() })
            alert.addAction(UIAlertAction(title: "打开 TrollStore", style: .default) { _ in
                guard let installURL = URL(string: "apple-magnifier://install?url=" + root + "/download/MiniChat.tipa") else {
                    openReleases()
                    return
                }
                UIApplication.shared.open(installURL) { ok in
                    if !ok { openReleases() }
                }
            })
            host.present(alert, animated: true)
        }
    }
}
