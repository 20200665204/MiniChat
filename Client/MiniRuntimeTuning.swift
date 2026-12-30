// SPDX-License-Identifier: GPL-3.0
import Foundation
import GeckoView
import UIKit

// 集中管理 Gecko 引擎默认偏好减负、Necko 预连接抢跑与预热触觉引擎
@MainActor
enum MiniRuntimeTuning {
    private static var appliedPrefs = false
    private static var lastPreconnectAt: [String: CFAbsoluteTime] = [:]
    private static let preconnectCooldown: CFAbsoluteTime = 25

    // 在首个会话打开前仅执行一次，关闭扩展更新/遥测等 MiniChat 无用后台服务并优化网络管道
    static func applyOnce() {
        guard !appliedPrefs else { return }
        appliedPrefs = true
        GeckoRuntime.setDefaultPrefs([
            "extensions.update.enabled": false,
            "extensions.systemAddon.update.enabled": false,
            "extensions.getAddons.cache.enabled": false,
            "extensions.webextensions.early_background_wakeup_on_request": false,
            "extensions.telemetry.EnvironmentAddonBuilder": false,
            "toolkit.telemetry.enabled": false,
            "media.throttle-cellular-regardless-of-download-rate": false,
            "network.http.http3.enable": true,
            "network.predictor.enabled": true,
            "network.dns.disablePrefetch": false,
            "dom.ipc.processPrelaunch.enabled": true,
            "apz.overscroll.enabled": true,
        ])
    }

    // 抢跑 DNS + TCP + TLS/QUIC 握手，隐藏 UIKit 布局与窗口初始化延迟
    static func preconnect(platform: ChatPlatform) {
        let now = CFAbsoluteTimeGetCurrent()
        for uri in platform.preconnectURLs {
            if let last = lastPreconnectAt[uri], now - last < preconnectCooldown {
                continue
            }
            lastPreconnectAt[uri] = now
            GeckoWebExecutor.speculativeConnect(uri)
        }
    }

    // 打开切换器或长按胶囊时，为未热驻留的候选站点预热连接
    static func preconnectCandidates(excluding current: ChatPlatform, hotPlatforms: [ChatPlatform]) {
        for platform in ChatPlatform.allCases where platform != current && !hotPlatforms.contains(platform) {
            preconnect(platform: platform)
        }
    }
}

// 复用并预热系统 Taptic Engine，消除临时实例化带来的 15~30ms 触觉唤醒延迟
@MainActor
enum MiniHaptics {
    private static let lightImpact = UIImpactFeedbackGenerator(style: .light)
    private static let rigidImpact = UIImpactFeedbackGenerator(style: .rigid)
    private static let selectionGenerator = UISelectionFeedbackGenerator()
    private static let notificationGenerator = UINotificationFeedbackGenerator()

    static func light() {
        lightImpact.impactOccurred()
        lightImpact.prepare()
    }

    static func rigid() {
        rigidImpact.impactOccurred()
        rigidImpact.prepare()
    }

    static func selection() {
        selectionGenerator.selectionChanged()
        selectionGenerator.prepare()
    }

    static func success() {
        notificationGenerator.notificationOccurred(.success)
        notificationGenerator.prepare()
    }
}
