// SPDX-License-Identifier: GPL-3.0
import GeckoView
import UIKit

@MainActor
private final class DisplayLinkProxy: NSObject {
    var onTick: ((CADisplayLink) -> Void)?
    @objc func tick(_ link: CADisplayLink) {
        onTick?(link)
    }
}

// 120Hz 原生弹性下拉刷新与 iOS 状态栏轻点平滑回顶组件
@MainActor
final class MiniOverscrollRefreshController: NSObject, UIScrollViewDelegate {
    private enum UX {
        static let bounceDecayRate: CGFloat = -0.01005
        static let bounceSettleDistance: CGFloat = 0.5
        static let refreshEndDelay: TimeInterval = 2.0
    }

    private let refreshScrollView = UIScrollView()
    private let refreshControl = UIRefreshControl()
    private let scrollToTopTriggerView = UIScrollView()
    private weak var geckoView: GeckoView?

    private var isPanning = false
    private var rubberBandCoefficient: CGFloat = 0.55
    private var overscrollOrigin: CGPoint?
    private var overscroll = CGPoint.zero
    private var velocity = CGPoint.zero
    private var bounceOffset = CGPoint.zero
    private var bounceDisplayLink: CADisplayLink?
    private var displayLinkProxy = DisplayLinkProxy()
    private var lastBounceTimestamp: CFTimeInterval = 0
    private var refreshResetJob: DispatchWorkItem?
    private var currentClipTop: CGFloat = 0
    private var refreshTopConstraint: NSLayoutConstraint?

    var isRefreshEnabled = true {
        didSet {
            guard isRefreshEnabled != oldValue else { return }
            updateRefreshControlAttachment()
        }
    }
    var onTriggerRefresh: (() -> Void)?
    var onScrollToTop: (() -> Void)?

    private var restingOffset: CGPoint {
        CGPoint(x: 0, y: -refreshScrollView.adjustedContentInset.top)
    }

    override init() {
        super.init()
        displayLinkProxy.onTick = { [weak self] link in
            self?.stepBounce(link)
        }

        scrollToTopTriggerView.translatesAutoresizingMaskIntoConstraints = false
        scrollToTopTriggerView.delegate = self
        scrollToTopTriggerView.isUserInteractionEnabled = false
        scrollToTopTriggerView.showsVerticalScrollIndicator = false
        scrollToTopTriggerView.showsHorizontalScrollIndicator = false
        scrollToTopTriggerView.contentInsetAdjustmentBehavior = .never
        scrollToTopTriggerView.scrollsToTop = false

        refreshScrollView.translatesAutoresizingMaskIntoConstraints = false
        refreshScrollView.delegate = self
        refreshScrollView.isUserInteractionEnabled = false
        refreshScrollView.scrollsToTop = false
        refreshScrollView.showsVerticalScrollIndicator = false
        refreshScrollView.showsHorizontalScrollIndicator = false
        refreshScrollView.contentInsetAdjustmentBehavior = .never
        refreshScrollView.backgroundColor = .clear
        refreshScrollView.clipsToBounds = true

        refreshControl.addAction(UIAction { [weak self] _ in
            self?.refreshControlTriggered()
        }, for: .valueChanged)
        refreshScrollView.refreshControl = refreshControl
    }

    deinit {
        bounceDisplayLink?.invalidate()
        refreshResetJob?.cancel()
    }

    func install(in hostView: UIView, geckoView: GeckoView) {
        self.geckoView = geckoView
        hostView.insertSubview(scrollToTopTriggerView, belowSubview: geckoView)
        hostView.insertSubview(refreshScrollView, aboveSubview: geckoView)

        let topConstraint = refreshScrollView.topAnchor.constraint(equalTo: geckoView.topAnchor)
        refreshTopConstraint = topConstraint

        NSLayoutConstraint.activate([
            scrollToTopTriggerView.topAnchor.constraint(equalTo: geckoView.topAnchor),
            scrollToTopTriggerView.bottomAnchor.constraint(equalTo: geckoView.bottomAnchor),
            scrollToTopTriggerView.leadingAnchor.constraint(equalTo: geckoView.leadingAnchor),
            scrollToTopTriggerView.trailingAnchor.constraint(equalTo: geckoView.trailingAnchor),

            topConstraint,
            refreshScrollView.bottomAnchor.constraint(equalTo: geckoView.bottomAnchor),
            refreshScrollView.leadingAnchor.constraint(equalTo: geckoView.leadingAnchor),
            refreshScrollView.trailingAnchor.constraint(equalTo: geckoView.trailingAnchor),
        ])
        updateRefreshControlAttachment()
    }

    func syncBounds() {
        let size = scrollToTopTriggerView.bounds.size
        guard size.width > 0, size.height > 0 else { return }
        scrollToTopTriggerView.contentSize = CGSize(width: size.width, height: size.height + 1)
        scrollToTopTriggerView.contentOffset = CGPoint(x: 0, y: 1)
    }

    func setScrollToTopActive(_ active: Bool) {
        scrollToTopTriggerView.scrollsToTop = active
    }

    func setVisibleTopBarHeight(_ height: CGFloat) {
        let clamped = max(0, height)
        if abs(clamped - currentClipTop) > 0.25 {
            currentClipTop = clamped
            refreshTopConstraint?.constant = clamped
            applyTranslation()
        }
    }

    func updateRefreshTint(isDarkBackground: Bool) {
        refreshControl.overrideUserInterfaceStyle = isDarkBackground ? .dark : .light
    }

    func beginPan(deviceCategory: UInt = 0) {
        isPanning = true
        rubberBandCoefficient = Self.rubberBandCoefficient(for: deviceCategory)
    }

    func endPan() {
        isPanning = false
    }

    func updateOverscroll(_ overscroll: CGPoint) {
        guard isRefreshEnabled else { return }
        stopBounce()
        let origin = overscrollOrigin ?? CGPoint(
            x: unbandedOffset(for: refreshScrollView.contentOffset.x, bound: restingOffset.x, range: refreshScrollView.bounds.width),
            y: unbandedOffsetY(for: refreshScrollView.contentOffset.y)
        )
        overscrollOrigin = origin
        self.overscroll = overscroll
        let offsetY = rubberBandedOffsetY(for: origin.y + overscroll.y)
        let targetY = overscroll.y > 0 ? max(offsetY, restingOffset.y) : offsetY
        refreshScrollView.contentOffset = CGPoint(
            x: rubberBandedOffset(for: origin.x + overscroll.x, bound: restingOffset.x, range: refreshScrollView.bounds.width),
            y: targetY
        )
        if overscroll == .zero {
            endOverscroll(velocity: .zero)
        }
    }

    func endOverscroll(velocity: CGPoint) {
        overscrollOrigin = nil
        self.velocity = velocity
        startBounce()
    }

    func endRefreshingIfNeeded() {
        refreshResetJob?.cancel()
        refreshResetJob = nil
        if refreshControl.isRefreshing {
            refreshControl.endRefreshing()
        }
    }

    func reset() {
        overscrollOrigin = nil
        velocity = .zero
        stopBounce()
        refreshResetJob?.cancel()
        refreshResetJob = nil
        if refreshControl.isRefreshing {
            UIView.performWithoutAnimation {
                refreshControl.endRefreshing()
            }
        }
        refreshScrollView.contentOffset = restingOffset
        applyTranslation()
    }

    // MARK: - UIScrollViewDelegate

    func scrollViewShouldScrollToTop(_ scrollView: UIScrollView) -> Bool {
        guard scrollView === scrollToTopTriggerView else { return false }
        onScrollToTop?()
        return false
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        guard scrollView === refreshScrollView else { return }
        applyTranslation()
    }

    private func applyTranslation() {
        let offset = refreshScrollView.contentOffset
        geckoView?.setContentTranslation(
            CGPoint(x: -offset.x, y: -offset.y),
            clipTop: currentClipTop
        )
    }

    private func updateRefreshControlAttachment() {
        if !isRefreshEnabled {
            reset()
            refreshScrollView.refreshControl = nil
        } else if refreshScrollView.refreshControl == nil {
            refreshScrollView.refreshControl = refreshControl
        }
    }

    private func refreshControlTriggered() {
        MiniHaptics.light()
        onTriggerRefresh?()
        refreshResetJob?.cancel()
        let job = DispatchWorkItem { [weak self] in
            self?.endRefreshingIfNeeded()
        }
        refreshResetJob = job
        DispatchQueue.main.asyncAfter(deadline: .now() + UX.refreshEndDelay, execute: job)
    }

    // MARK: - Rubber Band & 120Hz Bounce

    private static func rubberBandCoefficient(for deviceCategory: UInt) -> CGFloat {
        switch deviceCategory {
        case 1: return 0.715
        case 2, 4: return 0.17
        case 3: return 0.4
        case 5: return 0.5
        default: return 0.55
        }
    }

    private var refreshControlHeight: CGFloat {
        refreshControl.bounds.height
    }

    private var refreshControlDecoration: CGFloat {
        refreshScrollView.adjustedContentInset.top > 0 ? 0 : refreshControlHeight
    }

    private func rubberBandedOffsetY(for offset: CGFloat) -> CGFloat {
        let minimumOffset = restingOffset.y
        let isPastTop = offset < minimumOffset
        let followsFinger = offset > minimumOffset - refreshControlHeight
        if isPastTop && followsFinger { return offset }
        let decoration = isPastTop ? refreshControlDecoration : 0
        return rubberBandedOffset(for: offset + decoration, bound: minimumOffset, range: refreshScrollView.bounds.height) - decoration
    }

    private func unbandedOffsetY(for offset: CGFloat) -> CGFloat {
        let minimumOffset = restingOffset.y
        let isPastTop = offset < minimumOffset
        let followsFinger = offset > minimumOffset - refreshControlHeight
        if isPastTop && followsFinger { return offset }
        let decoration = isPastTop ? refreshControlDecoration : 0
        return unbandedOffset(for: offset + decoration, bound: minimumOffset, range: refreshScrollView.bounds.height) - decoration
    }

    private func rubberBandedOffset(for offset: CGFloat, bound: CGFloat, range: CGFloat) -> CGFloat {
        let safeRange = max(range, 1)
        let distance = rubberBandCoefficient * abs(offset - bound)
        let bandedDistance = safeRange * distance / (safeRange + distance)
        return offset < bound ? bound - bandedDistance : bound + bandedDistance
    }

    private func unbandedOffset(for offset: CGFloat, bound: CGFloat, range: CGFloat) -> CGFloat {
        let safeRange = max(range, 1)
        let bandedDistance = min(abs(offset - bound), safeRange - 1)
        let denom = max(0.001, rubberBandCoefficient * (safeRange - bandedDistance))
        let distance = safeRange * bandedDistance / denom
        return offset < bound ? bound - distance : bound + distance
    }

    private func startBounce() {
        stopBounce()
        guard refreshScrollView.contentOffset != restingOffset || velocity != .zero else {
            return
        }
        let link = CADisplayLink(target: displayLinkProxy, selector: #selector(DisplayLinkProxy.tick(_:)))
        link.preferredFrameRateRange = CAFrameRateRange(minimum: 80, maximum: 120, preferred: 120)
        link.add(to: .main, forMode: .common)
        bounceDisplayLink = link
        bounceOffset = refreshScrollView.contentOffset
        lastBounceTimestamp = CACurrentMediaTime()
    }

    private func stopBounce() {
        bounceDisplayLink?.invalidate()
        bounceDisplayLink = nil
    }

    private func stepBounce(_ displayLink: CADisplayLink) {
        let interval = CGFloat(displayLink.timestamp - lastBounceTimestamp) * 1000
        guard interval > 0 else { return }
        lastBounceTimestamp = displayLink.timestamp
        let resting = restingOffset
        let offset = CGPoint(
            x: bounceStep(from: bounceOffset.x, to: resting.x, velocity: &velocity.x, interval: interval),
            y: bounceStep(from: bounceOffset.y, to: resting.y, velocity: &velocity.y, interval: interval)
        )
        if offset == resting {
            stopBounce()
        }
        bounceOffset = offset
        refreshScrollView.contentOffset = offset
    }

    private func bounceStep(
        from offset: CGFloat,
        to restingOffset: CGFloat,
        velocity: inout CGFloat,
        interval: CGFloat
    ) -> CGFloat {
        let decelerationFactor = refreshScrollView.decelerationRate.rawValue
        let decay = exp(UX.bounceDecayRate * interval)
        let deceleration = pow(decelerationFactor, interval)
        var next = restingOffset + decay * (offset - restingOffset)
        next += decelerationFactor * decay * velocity * (1 - deceleration) / (1 - decelerationFactor)
        velocity *= deceleration * decay
        if abs(next - restingOffset) < UX.bounceSettleDistance {
            velocity = 0
            return restingOffset
        }
        return next
    }
}
