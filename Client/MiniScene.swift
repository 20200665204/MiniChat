// MiniChat • GPL-3.0. One window with two persistent provider sessions.
import UIKit
import GeckoView

@objc(MiniChatSceneDelegate)
public final class MiniScene: UIResponder, UIWindowSceneDelegate {
    public var window: UIWindow?
    public func scene(_ scene: UIScene, willConnectTo session: UISceneSession,
               options connectionOptions: UIScene.ConnectionOptions) {
        guard let ws = scene as? UIWindowScene else { return }
        let win = UIWindow(windowScene: ws)
        win.backgroundColor = .systemBackground
        win.rootViewController = PlatformHost()
        window = win
        win.makeKeyAndVisible()
    }
    public func sceneDidBecomeActive(_ scene: UIScene) {
        (window?.rootViewController as? PlatformHost)?.activate(true)
    }
    public func sceneDidEnterBackground(_ scene: UIScene) {
        (window?.rootViewController as? PlatformHost)?.activate(false)
    }
}

@MainActor
final class MiniUpdates {
    static let root = "https://github.com/20200665204/MiniChat/releases/latest"
    static func openReleases() { UIApplication.shared.open(URL(string: root)!) }
    static func check(from host: UIViewController) {
        Task { [weak host] in
            // Give the selected site the first network requests on cold launch.
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard host != nil, let (data, _) = try? await URLSession.shared.data(from: URL(string: root + "/download/updatefeed.json")!),
                  let doc = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let apps = doc["apps"] as? [[String: Any]],
                  let app = apps.first, app["bundleIdentifier"] as? String == Bundle.main.bundleIdentifier,
                  let versions = app["trollstore"] as? [[String: Any]],
                  let latest = versions.first?["version"] as? String,
                  let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String,
                  latest.compare(current, options: .numeric) == .orderedDescending else { return }
            try? await Task.sleep(nanoseconds: 4_000_000_000)
            guard let host, host.viewIfLoaded?.window != nil, host.presentedViewController == nil else { return }
            let alert = UIAlertController(title: "MiniChat 有新版本", message: "可在 TrollStore 中确认覆盖安装。", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "稍后", style: .cancel))
            alert.addAction(UIAlertAction(title: "查看版本", style: .default) { _ in openReleases() })
            alert.addAction(UIAlertAction(title: "打开 TrollStore", style: .default) { _ in
                UIApplication.shared.open(URL(string: "apple-magnifier://install?url=" + root + "/download/MiniChat.tipa")!) { ok in
                    if !ok { openReleases() }
                }
            })
            host.present(alert, animated: true)
        }
    }
}
