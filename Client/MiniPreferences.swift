// SPDX-License-Identifier: GPL-3.0
import CoreGraphics
import Foundation

// 单应用网页缩放档位与持久化存储（跨平台，供 iOS 客户端与 macOS 单测共用）
enum MiniPageZoom {
    static let defaultLevel = 100
    static let levels = [50, 75, 85, 90, 100, 110, 125, 150, 175, 200]
    static let quickLevels = [85, 100, 110, 125, 150]
    static let keyPrefix = "MiniChat.pageZoom."

    static func clamped(_ level: Int) -> Int {
        min(max(level, levels.first ?? 50), levels.last ?? 200)
    }

    static func level(
        for platform: ChatPlatform,
        in defaults: UserDefaults = .standard
    ) -> Int {
        let key = keyPrefix + platform.rawValue
        guard defaults.object(forKey: key) != nil else { return defaultLevel }
        return clamped(defaults.integer(forKey: key))
    }

    static func setLevel(
        _ level: Int,
        for platform: ChatPlatform,
        in defaults: UserDefaults = .standard
    ) {
        let key = keyPrefix + platform.rawValue
        let normalized = clamped(level)
        if normalized == defaultLevel {
            defaults.removeObject(forKey: key)
        } else {
            defaults.set(normalized, forKey: key)
        }
    }

    static func step(from current: Int, delta: Int) -> Int {
        let clampedCurrent = clamped(current)
        guard delta != 0 else { return clampedCurrent }
        if delta > 0 {
            return levels.first(where: { $0 > clampedCurrent }) ?? (levels.last ?? defaultLevel)
        }
        return levels.last(where: { $0 < clampedCurrent }) ?? (levels.first ?? defaultLevel)
    }

    static func displayText(for level: Int) -> String {
        "\(clamped(level))%"
    }
}

// 迷你悬浮胶囊吸附边缘与位置比例
enum MiniCapsuleEdge: String, Equatable {
    case top
    case leading
    case trailing
}

struct MiniCapsuleAnchor: Equatable {
    static let `default` = MiniCapsuleAnchor(edge: .trailing, ratio: 0.04)

    var edge: MiniCapsuleEdge
    var ratio: CGFloat

    init(edge: MiniCapsuleEdge, ratio: CGFloat) {
        self.edge = edge
        self.ratio = min(max(ratio, 0), 1)
    }

    var encoded: String {
        String(format: "%@:%.4f", edge.rawValue, Double(ratio))
    }

    static func decode(_ raw: String?) -> MiniCapsuleAnchor {
        guard let raw, !raw.isEmpty else { return .default }
        let parts = raw.split(separator: ":", maxSplits: 1)
        guard parts.count == 2,
              let edge = MiniCapsuleEdge(rawValue: String(parts[0])),
              let value = Double(parts[1]),
              value.isFinite else {
            return .default
        }
        return MiniCapsuleAnchor(edge: edge, ratio: CGFloat(value))
    }
}

// 贴边吸附几何计算（保证悬浮胶囊始终停靠安全区内且不遮挡底部输入热区）
enum MiniCapsuleSnapper {
    static let edgeInset: CGFloat = 6
    static let topInset: CGFloat = 6
    static let bottomClearance: CGFloat = 64

    static func center(
        for anchor: MiniCapsuleAnchor,
        in safeBounds: CGRect,
        capsuleSize: CGSize
    ) -> CGPoint {
        let halfW = capsuleSize.width / 2
        let halfH = capsuleSize.height / 2
        let minX = safeBounds.minX + edgeInset + halfW
        let maxX = max(minX, safeBounds.maxX - edgeInset - halfW)
        let minY = safeBounds.minY + topInset + halfH
        let maxY = max(minY, safeBounds.maxY - bottomClearance - halfH)
        let r = min(max(anchor.ratio, 0), 1)

        switch anchor.edge {
        case .top:
            return CGPoint(x: minX + (maxX - minX) * r, y: minY)
        case .leading:
            return CGPoint(x: minX, y: minY + (maxY - minY) * r)
        case .trailing:
            return CGPoint(x: maxX, y: minY + (maxY - minY) * r)
        }
    }

    static func snap(
        center rawCenter: CGPoint,
        in safeBounds: CGRect,
        capsuleSize: CGSize
    ) -> (anchor: MiniCapsuleAnchor, center: CGPoint) {
        let halfW = capsuleSize.width / 2
        let halfH = capsuleSize.height / 2
        let minX = safeBounds.minX + edgeInset + halfW
        let maxX = max(minX, safeBounds.maxX - edgeInset - halfW)
        let minY = safeBounds.minY + topInset + halfH
        let maxY = max(minY, safeBounds.maxY - bottomClearance - halfH)

        let cx = min(max(rawCenter.x, minX), maxX)
        let cy = min(max(rawCenter.y, minY), maxY)

        let distTop = cy - minY
        let distLeading = cx - minX
        let distTrailing = maxX - cx

        let horizontalSpan = max(1, maxX - minX)
        let verticalSpan = max(1, maxY - minY)

        // 若拖至顶部安全区 32pt 内且远离左右角落，则吸附顶部边；否则吸附最近的左/右侧边
        let edge: MiniCapsuleEdge
        if distTop <= 32 && distTop < min(distLeading, distTrailing) {
            edge = .top
        } else if distLeading <= distTrailing {
            edge = .leading
        } else {
            edge = .trailing
        }

        let ratio: CGFloat
        switch edge {
        case .top:
            ratio = (cx - minX) / horizontalSpan
        case .leading, .trailing:
            ratio = (cy - minY) / verticalSpan
        }
        let anchor = MiniCapsuleAnchor(edge: edge, ratio: ratio)
        return (anchor, center(for: anchor, in: safeBounds, capsuleSize: capsuleSize))
    }
}

// 顶栏折叠、滚动自动折叠、iPad App Rail、内存池与胶囊位置偏好存储
enum MiniChromePreferences {
    static let collapsedHeaderKeyPrefix = "MiniChat.collapsedHeader."
    static let autoCollapseOnScrollKey = "MiniChat.autoCollapseOnScroll"
    static let tabletAppRailKey = "MiniChat.tabletAppRailEnabled"
    static let floatingCapsuleAnchorKey = "MiniChat.floatingCapsuleAnchor"
    static let sessionPoolCapacityKey = "MiniChat.sessionPoolCapacity"
    static let pullToRefreshKey = "MiniChat.pullToRefreshEnabled"
    static let validPoolCapacities = [2, 3]

    static func defaultCollapsed(
        for platform: ChatPlatform,
        in defaults: UserDefaults = .standard
    ) -> Bool {
        defaults.bool(forKey: collapsedHeaderKeyPrefix + platform.rawValue)
    }

    static func setDefaultCollapsed(
        _ collapsed: Bool,
        for platform: ChatPlatform,
        in defaults: UserDefaults = .standard
    ) {
        let key = collapsedHeaderKeyPrefix + platform.rawValue
        if collapsed {
            defaults.set(true, forKey: key)
        } else {
            defaults.removeObject(forKey: key)
        }
    }

    static func autoCollapseOnScroll(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: autoCollapseOnScrollKey) != nil else { return true }
        return defaults.bool(forKey: autoCollapseOnScrollKey)
    }

    static func setAutoCollapseOnScroll(
        _ enabled: Bool,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(enabled, forKey: autoCollapseOnScrollKey)
    }

    static func prefersAppRail(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: tabletAppRailKey) != nil else { return true }
        return defaults.bool(forKey: tabletAppRailKey)
    }

    static func setPrefersAppRail(
        _ enabled: Bool,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(enabled, forKey: tabletAppRailKey)
    }

    static func capsuleAnchor(in defaults: UserDefaults = .standard) -> MiniCapsuleAnchor {
        MiniCapsuleAnchor.decode(defaults.string(forKey: floatingCapsuleAnchorKey))
    }

    static func setCapsuleAnchor(
        _ anchor: MiniCapsuleAnchor,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(anchor.encoded, forKey: floatingCapsuleAnchorKey)
    }

    static func sessionPoolCapacity(in defaults: UserDefaults = .standard) -> Int {
        let stored = defaults.integer(forKey: sessionPoolCapacityKey)
        guard stored > 0 else { return 2 }
        return min(max(stored, validPoolCapacities.first ?? 2), validPoolCapacities.last ?? 3)
    }

    static func setSessionPoolCapacity(
        _ capacity: Int,
        in defaults: UserDefaults = .standard
    ) {
        let clamped = min(max(capacity, validPoolCapacities.first ?? 2), validPoolCapacities.last ?? 3)
        defaults.set(clamped, forKey: sessionPoolCapacityKey)
    }

    static func pullToRefreshEnabled(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: pullToRefreshKey) != nil else { return true }
        return defaults.bool(forKey: pullToRefreshKey)
    }

    static func setPullToRefreshEnabled(
        _ enabled: Bool,
        in defaults: UserDefaults = .standard
    ) {
        defaults.set(enabled, forKey: pullToRefreshKey)
    }
}

// 120Hz 连续动态顶栏位移状态机（跨平台可单测，供合成器滚动与 SPA 内滚手势共用）
struct MiniDynamicToolbarState: Equatable {
    private(set) var maxHeight: CGFloat
    private(set) var hiddenOffset: CGFloat = 0
    private(set) var lastScrollY: CGFloat?

    init(maxHeight: CGFloat = 46, initiallyCollapsed: Bool = false) {
        let clampedMax = max(0, maxHeight)
        self.maxHeight = clampedMax
        self.hiddenOffset = initiallyCollapsed ? clampedMax : 0
    }

    var progress: CGFloat {
        guard maxHeight > 0 else { return 0 }
        return min(max(hiddenOffset / maxHeight, 0), 1)
    }

    var isCollapsed: Bool {
        guard maxHeight > 0 else { return false }
        return hiddenOffset >= maxHeight - 0.5
    }

    var isExpanded: Bool {
        hiddenOffset <= 0.5
    }

    mutating func setMaxHeight(_ newHeight: CGFloat, preserveCollapsed: Bool? = nil) {
        let wasCollapsed = preserveCollapsed ?? isCollapsed
        maxHeight = max(0, newHeight)
        if maxHeight == 0 {
            hiddenOffset = 0
        } else if wasCollapsed {
            hiddenOffset = maxHeight
        } else {
            hiddenOffset = min(hiddenOffset, maxHeight)
        }
        lastScrollY = nil
    }

    mutating func setCollapsed(_ collapsed: Bool) {
        hiddenOffset = collapsed ? maxHeight : 0
        lastScrollY = nil
    }

    mutating func resetScrollTracking() {
        lastScrollY = nil
    }

    // 响应 Gecko 合成器 120Hz 绝对滚动位置，返回最新 hiddenOffset（无变化返回 nil）
    mutating func applyCompositorScroll(
        scrollY rawY: CGFloat,
        contentHeight: CGFloat,
        viewportHeight: CGFloat
    ) -> CGFloat? {
        guard maxHeight > 0 else { return nil }
        let clampedY = max(0, rawY)
        guard let previous = lastScrollY else {
            lastScrollY = clampedY
            return nil
        }
        let delta = clampedY - previous
        lastScrollY = clampedY
        guard abs(delta) > 0.01 else { return nil }

        // 页面回到顶部附近自动展开顶栏
        if clampedY <= 12 {
            guard hiddenOffset > 0 else { return nil }
            hiddenOffset = 0
            return 0
        }

        // 页面总高度不足以顺畅滚动时保持展开，避免误收起顶栏
        if contentHeight > 0, viewportHeight > 0, contentHeight <= viewportHeight + maxHeight * 0.5 {
            return nil
        }

        // 避开底部回弹抖动，在接近底部时忽略向下误推
        let maxScroll = max(0, contentHeight - viewportHeight)
        if delta > 0, maxScroll > 0, clampedY >= maxScroll + 1 {
            return nil
        }

        let next = min(max(hiddenOffset + delta, 0), maxHeight)
        guard abs(next - hiddenOffset) > 0.01 else { return nil }
        hiddenOffset = next
        return next
    }

    // 响应 SPA 内滚容器手势的增量位移（向上推内容 delta > 0 隐藏顶栏，下拉 delta < 0 展开顶栏）
    mutating func applyInteractiveDelta(_ delta: CGFloat) -> CGFloat? {
        guard maxHeight > 0, abs(delta) > 0.01 else { return nil }
        let next = min(max(hiddenOffset + delta, 0), maxHeight)
        guard abs(next - hiddenOffset) > 0.01 else { return nil }
        hiddenOffset = next
        return next
    }

    // 滚动或触摸结束时决定吸附目标（true = 吸附收起，false = 吸附展开；velocityY > 0 代表上推隐藏方向）
    func snapTargetCollapsed(velocityY: CGFloat = 0, scrollY: CGFloat? = nil) -> Bool {
        guard maxHeight > 0 else { return false }
        if let scrollY, scrollY <= 16 {
            return false
        }
        if velocityY > 0.35 {
            return true
        }
        if velocityY < -0.35 {
            return false
        }
        return progress >= 0.45
    }
}

// 网页滚动驱动顶栏折叠的迟滞状态机（过滤回弹抖动与微小位移）
struct MiniScrollCollapseTracker: Equatable {
    let collapseThreshold: Int
    let expandThreshold: Int
    let topRevealY: Int
    private(set) var lastScrollY: Int?
    private(set) var accumulatedDelta = 0

    init(collapseThreshold: Int = 56, expandThreshold: Int = 40, topRevealY: Int = 16) {
        self.collapseThreshold = max(12, collapseThreshold)
        self.expandThreshold = max(12, expandThreshold)
        self.topRevealY = max(0, topRevealY)
    }

    mutating func reset() {
        lastScrollY = nil
        accumulatedDelta = 0
    }

    // 返回 true 建议折叠，false 建议展开，nil 维持当前状态
    mutating func update(scrollY rawY: Int, isCollapsed: Bool) -> Bool? {
        let clampedY = max(0, rawY)
        guard let previous = lastScrollY else {
            lastScrollY = clampedY
            accumulatedDelta = 0
            return nil
        }

        let delta = clampedY - previous
        lastScrollY = clampedY
        guard delta != 0 else { return nil }

        // 滚回页面顶部附近时自动恢复顶栏
        if clampedY <= topRevealY {
            accumulatedDelta = 0
            return isCollapsed ? false : nil
        }

        // 滚动方向反转时清零累计位移，防止双向抖动
        if (accumulatedDelta > 0 && delta < 0) || (accumulatedDelta < 0 && delta > 0) {
            accumulatedDelta = delta
        } else {
            accumulatedDelta += delta
        }

        if !isCollapsed, accumulatedDelta >= collapseThreshold, clampedY >= collapseThreshold {
            accumulatedDelta = 0
            return true
        }
        if isCollapsed, accumulatedDelta <= -expandThreshold {
            accumulatedDelta = 0
            return false
        }
        return nil
    }
}

// 根据网页底色 RGBA 判断是否采用自适应底色及对应的明暗前景色调
enum MiniHeaderTone: Equatable {
    case lightBackground
    case darkBackground

    static func classify(red: CGFloat, green: CGFloat, blue: CGFloat, alpha: CGFloat) -> MiniHeaderTone? {
        guard alpha >= 0.85 else { return nil }
        let brightness = 0.299 * red + 0.587 * green + 0.114 * blue
        return brightness > 0.56 ? .lightBackground : .darkBackground
    }
}
