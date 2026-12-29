// SPDX-License-Identifier: GPL-3.0
import UIKit

@MainActor
private final class RailAppButton: UIControl {
    let platform: ChatPlatform
    private let tileView = UIView()
    private let indicatorBar = UIView()
    private let iconView = UIImageView()
    private let hotBadge = UIView()

    init(platform: ChatPlatform) {
        self.platform = platform
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false

        tileView.translatesAutoresizingMaskIntoConstraints = false
        tileView.isUserInteractionEnabled = false
        tileView.layer.cornerRadius = 11
        tileView.layer.masksToBounds = true

        indicatorBar.translatesAutoresizingMaskIntoConstraints = false
        indicatorBar.isUserInteractionEnabled = false
        indicatorBar.backgroundColor = .tintColor
        indicatorBar.layer.cornerRadius = 1.5
        indicatorBar.isHidden = true

        iconView.translatesAutoresizingMaskIntoConstraints = false
        iconView.isUserInteractionEnabled = false
        iconView.contentMode = .scaleAspectFit
        iconView.image = ChatPlatformIcon.image(for: platform, size: 22)
        iconView.tintColor = .label

        hotBadge.translatesAutoresizingMaskIntoConstraints = false
        hotBadge.isUserInteractionEnabled = false
        hotBadge.backgroundColor = .systemGreen
        hotBadge.layer.cornerRadius = 3.5
        hotBadge.layer.borderWidth = 1.5
        hotBadge.layer.borderColor = UIColor.secondarySystemBackground.cgColor
        hotBadge.isHidden = true

        addSubview(indicatorBar)
        addSubview(tileView)
        tileView.addSubview(iconView)
        addSubview(hotBadge)

        NSLayoutConstraint.activate([
            widthAnchor.constraint(equalToConstant: ChatDevice.appRailWidth),
            heightAnchor.constraint(equalToConstant: 44),

            indicatorBar.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            indicatorBar.centerYAnchor.constraint(equalTo: centerYAnchor),
            indicatorBar.widthAnchor.constraint(equalToConstant: 3),
            indicatorBar.heightAnchor.constraint(equalToConstant: 18),

            tileView.centerXAnchor.constraint(equalTo: centerXAnchor),
            tileView.centerYAnchor.constraint(equalTo: centerYAnchor),
            tileView.widthAnchor.constraint(equalToConstant: 40),
            tileView.heightAnchor.constraint(equalToConstant: 40),

            iconView.centerXAnchor.constraint(equalTo: tileView.centerXAnchor),
            iconView.centerYAnchor.constraint(equalTo: tileView.centerYAnchor),
            iconView.widthAnchor.constraint(equalToConstant: 22),
            iconView.heightAnchor.constraint(equalToConstant: 22),

            hotBadge.topAnchor.constraint(equalTo: tileView.topAnchor, constant: 3),
            hotBadge.trailingAnchor.constraint(equalTo: tileView.trailingAnchor, constant: -3),
            hotBadge.widthAnchor.constraint(equalToConstant: 7),
            hotBadge.heightAnchor.constraint(equalToConstant: 7),
        ])

        isAccessibilityElement = true
        accessibilityTraits = .button
        accessibilityLabel = platform.title
        addInteraction(UIPointerInteraction(delegate: nil))
    }

    required init?(coder: NSCoder) { fatalError("Programmatic only") }

    override var isHighlighted: Bool {
        didSet {
            tileView.alpha = isHighlighted ? 0.65 : 1
        }
    }

    func update(isSelectedApp: Bool, isHot: Bool) {
        indicatorBar.isHidden = !isSelectedApp
        tileView.backgroundColor = isSelectedApp
            ? UIColor.tintColor.withAlphaComponent(0.14)
            : .clear
        iconView.tintColor = isSelectedApp ? .tintColor : .label
        hotBadge.isHidden = !isHot || isSelectedApp
        hotBadge.layer.borderColor = UIColor.secondarySystemBackground.cgColor
        accessibilityTraits = isSelectedApp ? [.button, .selected] : .button
        if isSelectedApp {
            accessibilityValue = "当前使用"
        } else if isHot {
            accessibilityValue = "后台热驻留"
        } else {
            accessibilityValue = nil
        }
    }

    func refreshBorderColor() {
        hotBadge.layer.borderColor = UIColor.secondarySystemBackground.cgColor
    }
}

// iPad 横屏可折叠 54pt 左侧应用栏：开启时释放顶部 46pt 横栏高度，底部收纳核心页面控制
@MainActor
final class MiniAppRailView: UIView {
    private var appButtons: [ChatPlatform: RailAppButton] = [:]
    private let historyButton = UIButton(type: .system)
    private let backOrHomeButton = UIButton(type: .system)
    private let reloadButton = UIButton(type: .system)
    private let moreButton = UIButton(type: .system)
    private let collapseButton = UIButton(type: .system)
    private let divider = UIView()

    var onSelectPlatform: ((ChatPlatform) -> Void)?
    var onToggleHistory: (() -> Void)?
    var onBackOrHome: (() -> Void)?
    var onReload: (() -> Void)?
    var onCollapseRail: (() -> Void)?
    var quickMenuProvider: (() -> UIMenu)?

    var moreAnchorView: UIView { moreButton }

    override init(frame: CGRect) {
        super.init(frame: frame)
        translatesAutoresizingMaskIntoConstraints = false
        backgroundColor = .secondarySystemBackground
        clipsToBounds = true
        configureHierarchy()
    }

    required init?(coder: NSCoder) { fatalError("Programmatic only") }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        for button in appButtons.values {
            button.refreshBorderColor()
        }
    }

    private func configureHierarchy() {
        let topStack = UIStackView()
        topStack.axis = .vertical
        topStack.alignment = .center
        topStack.spacing = 4
        topStack.translatesAutoresizingMaskIntoConstraints = false

        for (groupIndex, group) in MiniAppGroup.allCases.enumerated() {
            if groupIndex > 0 {
                let sep = UIView()
                sep.translatesAutoresizingMaskIntoConstraints = false
                sep.backgroundColor = .separator
                sep.widthAnchor.constraint(equalToConstant: 22).isActive = true
                sep.heightAnchor.constraint(equalToConstant: 0.5).isActive = true
                let holder = UIView()
                holder.translatesAutoresizingMaskIntoConstraints = false
                holder.addSubview(sep)
                NSLayoutConstraint.activate([
                    holder.widthAnchor.constraint(equalToConstant: ChatDevice.appRailWidth),
                    holder.heightAnchor.constraint(equalToConstant: 10),
                    sep.centerXAnchor.constraint(equalTo: holder.centerXAnchor),
                    sep.centerYAnchor.constraint(equalTo: holder.centerYAnchor),
                ])
                topStack.addArrangedSubview(holder)
            }

            for platform in ChatPlatform.allCases where platform.group == group {
                let button = RailAppButton(platform: platform)
                button.addAction(UIAction { [weak self] _ in
                    UISelectionFeedbackGenerator().selectionChanged()
                    self?.onSelectPlatform?(platform)
                }, for: .touchUpInside)
                appButtons[platform] = button
                topStack.addArrangedSubview(button)
            }
        }

        let bottomStack = UIStackView()
        bottomStack.axis = .vertical
        bottomStack.alignment = .center
        bottomStack.spacing = 2
        bottomStack.translatesAutoresizingMaskIntoConstraints = false

        let cfg = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        for button in [historyButton, backOrHomeButton, reloadButton, moreButton, collapseButton] {
            button.translatesAutoresizingMaskIntoConstraints = false
            button.tintColor = .label
            button.widthAnchor.constraint(equalToConstant: 40).isActive = true
            button.heightAnchor.constraint(equalToConstant: 38).isActive = true
            button.isPointerInteractionEnabled = true
        }

        historyButton.setImage(UIImage(systemName: "sidebar.left", withConfiguration: cfg), for: .normal)
        historyButton.accessibilityLabel = "切换聊天历史侧栏"
        historyButton.addAction(UIAction { [weak self] _ in self?.onToggleHistory?() }, for: .touchUpInside)

        backOrHomeButton.setImage(UIImage(systemName: "chevron.backward", withConfiguration: cfg), for: .normal)
        backOrHomeButton.accessibilityLabel = "返回上一页"
        backOrHomeButton.addAction(UIAction { [weak self] _ in self?.onBackOrHome?() }, for: .touchUpInside)

        reloadButton.setImage(UIImage(systemName: "arrow.clockwise", withConfiguration: cfg), for: .normal)
        reloadButton.accessibilityLabel = "刷新当前页面"
        reloadButton.addAction(UIAction { [weak self] _ in self?.onReload?() }, for: .touchUpInside)

        moreButton.setImage(UIImage(systemName: "ellipsis", withConfiguration: cfg), for: .normal)
        moreButton.accessibilityLabel = "更多操作与设置"
        moreButton.showsMenuAsPrimaryAction = true
        moreButton.menu = UIMenu(children: [
            UIDeferredMenuElement.uncached { [weak self] completion in
                guard let self, let menu = self.quickMenuProvider?() else {
                    completion([])
                    return
                }
                completion(menu.children)
            }
        ])

        collapseButton.setImage(UIImage(systemName: "arrow.left.to.line", withConfiguration: cfg), for: .normal)
        collapseButton.accessibilityLabel = "收起左侧应用栏"
        collapseButton.addAction(UIAction { [weak self] _ in
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            self?.onCollapseRail?()
        }, for: .touchUpInside)

        let bottomSep = UIView()
        bottomSep.translatesAutoresizingMaskIntoConstraints = false
        bottomSep.backgroundColor = .separator
        bottomSep.widthAnchor.constraint(equalToConstant: 22).isActive = true
        bottomSep.heightAnchor.constraint(equalToConstant: 0.5).isActive = true

        bottomStack.addArrangedSubview(historyButton)
        bottomStack.addArrangedSubview(backOrHomeButton)
        bottomStack.addArrangedSubview(reloadButton)
        bottomStack.addArrangedSubview(moreButton)
        bottomStack.addArrangedSubview(bottomSep)
        bottomStack.setCustomSpacing(6, after: moreButton)
        bottomStack.setCustomSpacing(4, after: bottomSep)
        bottomStack.addArrangedSubview(collapseButton)

        divider.translatesAutoresizingMaskIntoConstraints = false
        divider.backgroundColor = .separator

        addSubview(topStack)
        addSubview(bottomStack)
        addSubview(divider)

        let safe = safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            topStack.topAnchor.constraint(equalTo: safe.topAnchor, constant: 10),
            topStack.centerXAnchor.constraint(equalTo: centerXAnchor),

            bottomStack.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -8),
            bottomStack.centerXAnchor.constraint(equalTo: centerXAnchor),
            bottomStack.topAnchor.constraint(greaterThanOrEqualTo: topStack.bottomAnchor, constant: 8),

            divider.topAnchor.constraint(equalTo: topAnchor),
            divider.bottomAnchor.constraint(equalTo: bottomAnchor),
            divider.trailingAnchor.constraint(equalTo: trailingAnchor),
            divider.widthAnchor.constraint(equalToConstant: 0.5),
        ])
    }

    func update(
        selected: ChatPlatform?,
        hotPlatforms: [ChatPlatform],
        showsHistoryButton: Bool,
        historyActive: Bool,
        canGoBack: Bool,
        showsHomeWhenNoBack: Bool,
        hasDownloads: Bool
    ) {
        let cfg = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
        for (platform, button) in appButtons {
            button.update(
                isSelectedApp: platform == selected,
                isHot: hotPlatforms.contains(platform)
            )
        }

        historyButton.isHidden = !showsHistoryButton
        historyButton.tintColor = historyActive ? .tintColor : .label

        if canGoBack {
            backOrHomeButton.isHidden = false
            backOrHomeButton.setImage(UIImage(systemName: "chevron.backward", withConfiguration: cfg), for: .normal)
            backOrHomeButton.accessibilityLabel = "返回上一页"
        } else if showsHomeWhenNoBack {
            backOrHomeButton.isHidden = false
            backOrHomeButton.setImage(UIImage(systemName: "house", withConfiguration: cfg), for: .normal)
            backOrHomeButton.accessibilityLabel = "返回首页"
        } else {
            backOrHomeButton.isHidden = true
        }

        moreButton.setImage(
            UIImage(systemName: hasDownloads ? "ellipsis.circle.fill" : "ellipsis", withConfiguration: cfg),
            for: .normal
        )
        moreButton.tintColor = hasDownloads ? .tintColor : .label
    }
}
