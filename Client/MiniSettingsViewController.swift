// SPDX-License-Identifier: GPL-3.0
import UIKit

@MainActor
struct MiniSettingsSnapshot {
    let platform: ChatPlatform
    let device: ChatDevice
    let hostDisplay: String
    let pageZoomLevel: Int
    let prefersDesktopMode: Bool
    let defaultCollapsedHeader: Bool
    let autoCollapseOnScroll: Bool
    let prefersAppRail: Bool
    let keepAwake: Bool
    let isInChat: Bool
    let isOriginalSite: Bool
    let hotPlatforms: [ChatPlatform]
    let poolCapacity: Int
    let hasActiveOrUnreadDownloads: Bool
    let appVersion: String
    let reynardVersion: String
    let geckoVersion: String

    var backgroundHotCount: Int {
        hotPlatforms.filter { $0 != platform }.count
    }
}

@MainActor
struct MiniSettingsActions {
    let fetchSnapshot: () -> MiniSettingsSnapshot
    let onChangePageZoom: (Int) -> Void
    let onToggleDesktopMode: (Bool) -> Void
    let onToggleDefaultCollapsed: (Bool) -> Void
    let onToggleOriginalSite: (Bool) -> Void
    let onToggleAutoCollapseOnScroll: (Bool) -> Void
    let onToggleAppRail: (Bool) -> Void
    let onToggleKeepAwake: (Bool) -> Void
    let onReleaseBackgroundSessions: () -> Void
    let onLogin: () -> Void
    let onOpenDownloads: () -> Void
    let onClearSiteCache: () -> Void
    let onResetSitePermissions: () -> Void
    let onCheckUpdates: () -> Void
}

// 原生 .insetGrouped 分组设置页：替代膨胀 ActionSheet，集中管理缩放、沉浸、内存池与快捷指令
@MainActor
final class MiniSettingsViewController: UITableViewController {
    private enum Section: Int, CaseIterable {
        case currentApp
        case interfaceAndGestures
        case memoryPool
        case shortcuts
        case siteMaintenance
    }

    private enum CurrentAppRow {
        case pageZoom
        case desktopMode
        case defaultCollapsed
        case originalSite
    }

    private enum InterfaceRow {
        case autoCollapseOnScroll
        case tabletAppRail
        case keepAwake
    }

    private enum MaintenanceRow: CaseIterable {
        case login
        case downloads
        case clearCache
        case resetPermissions
        case checkUpdates
    }

    private let actions: MiniSettingsActions
    private var snapshot: MiniSettingsSnapshot
    private var copiedPlatform: ChatPlatform?
    private var copiedResetJob: DispatchWorkItem?

    init(actions: MiniSettingsActions) {
        self.actions = actions
        self.snapshot = actions.fetchSnapshot()
        super.init(style: .insetGrouped)
        title = "设置"
    }

    required init?(coder: NSCoder) { fatalError("Programmatic only") }

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        copiedResetJob?.cancel()
        copiedResetJob = nil
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: self,
            action: #selector(closeSettings)
        )
        tableView.cellLayoutMarginsFollowReadableWidth = true
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        reloadSnapshot()
    }

    @objc private func closeSettings() {
        dismiss(animated: true)
    }

    private func reloadSnapshot() {
        snapshot = actions.fetchSnapshot()
        tableView.reloadData()
    }

    private func currentAppRows() -> [CurrentAppRow] {
        var rows: [CurrentAppRow] = [.pageZoom]
        if !snapshot.platform.usesEnhancedChatSurface {
            rows.append(.desktopMode)
        }
        rows.append(.defaultCollapsed)
        if snapshot.platform.usesEnhancedChatSurface && snapshot.isInChat {
            rows.append(.originalSite)
        }
        return rows
    }

    private func interfaceRows() -> [InterfaceRow] {
        var rows: [InterfaceRow] = [.autoCollapseOnScroll]
        if snapshot.device == .tablet {
            rows.append(.tabletAppRail)
        }
        rows.append(.keepAwake)
        return rows
    }

    // MARK: - UITableViewDataSource

    override func numberOfSections(in tableView: UITableView) -> Int {
        Section.allCases.count
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        guard let sec = Section(rawValue: section) else { return 0 }
        switch sec {
        case .currentApp:
            return currentAppRows().count
        case .interfaceAndGestures:
            return interfaceRows().count
        case .memoryPool:
            return snapshot.hotPlatforms.count + 1
        case .shortcuts:
            return ChatPlatform.allCases.count
        case .siteMaintenance:
            return MaintenanceRow.allCases.count
        }
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        guard let sec = Section(rawValue: section) else { return nil }
        switch sec {
        case .currentApp:
            return "当前应用 · \(snapshot.platform.title)"
        case .interfaceAndGestures:
            return "界面与手势"
        case .memoryPool:
            return "内存池状态（热驻留 \(snapshot.hotPlatforms.count) / \(snapshot.poolCapacity)）"
        case .shortcuts:
            return "快捷指令启动 URL（轻点复制）"
        case .siteMaintenance:
            return "站点与维护"
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        guard let sec = Section(rawValue: section) else { return nil }
        switch sec {
        case .currentApp:
            return "网页缩放与默认折叠状态按应用独立记忆，修改缩放会立即生效无需刷新。"
        case .interfaceAndGestures:
            if snapshot.device == .tablet {
                return "滚动自动折叠适用于主文档滚动；iPad 横屏宽屏下开启 54pt 左侧应用栏可释放顶部横栏高度，窄屏自动回落。"
            }
            return "开启后下滑自动收起顶栏并显示贴边悬浮胶囊，上滑恢复；内滚页面可通过菜单或胶囊切换。顶栏左右轻扫可在热驻留应用间秒切。"
        case .memoryPool:
            return "最多同时保持 \(snapshot.poolCapacity) 个热驻留会话，切换应用零重载；可随时手动释放后台热会话以节省内存。"
        case .shortcuts:
            return "在系统「快捷指令」中使用「打开 URL」并添加到主屏幕，即可为每个应用创建独立桌面图标。"
        case .siteMaintenance:
            let parts = [
                snapshot.appVersion.isEmpty ? nil : "MiniChat \(snapshot.appVersion)",
                snapshot.reynardVersion.isEmpty ? nil : "Reynard \(snapshot.reynardVersion)",
                snapshot.geckoVersion.isEmpty ? nil : "Gecko \(snapshot.geckoVersion)"
            ].compactMap { $0 }
            return parts.joined(separator: " · ")
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard let sec = Section(rawValue: indexPath.section) else {
            return UITableViewCell()
        }

        switch sec {
        case .currentApp:
            return cellForCurrentApp(row: currentAppRows()[indexPath.row])
        case .interfaceAndGestures:
            return cellForInterface(row: interfaceRows()[indexPath.row])
        case .memoryPool:
            return cellForMemoryPool(rowIndex: indexPath.row)
        case .shortcuts:
            return cellForShortcut(platform: ChatPlatform.allCases[indexPath.row])
        case .siteMaintenance:
            return cellForMaintenance(row: MaintenanceRow.allCases[indexPath.row])
        }
    }

    private func cellForCurrentApp(row: CurrentAppRow) -> UITableViewCell {
        switch row {
        case .pageZoom:
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
            var config = cell.defaultContentConfiguration()
            config.text = "网页缩放"
            config.secondaryText = "实时生效 · 轻点选全部档位"
            config.secondaryTextProperties.color = .secondaryLabel
            config.image = UIImage(systemName: "textformat.size")
            cell.contentConfiguration = config
            cell.accessoryView = makeZoomAccessory()
            return cell

        case .desktopMode:
            return makeSwitchCell(
                title: "桌面版视图",
                subtitle: "为 \(snapshot.platform.shortTitle) 请求桌面布局",
                symbol: "desktopcomputer",
                isOn: snapshot.prefersDesktopMode
            ) { [weak self] isOn in
                self?.actions.onToggleDesktopMode(isOn)
                self?.reloadSnapshot()
            }

        case .defaultCollapsed:
            return makeSwitchCell(
                title: "默认折叠顶栏（沉浸模式）",
                subtitle: "记忆 \(snapshot.platform.shortTitle) 的沉浸状态",
                symbol: "rectangle.compress.vertical",
                isOn: snapshot.defaultCollapsedHeader
            ) { [weak self] isOn in
                self?.actions.onToggleDefaultCollapsed(isOn)
                self?.reloadSnapshot()
            }

        case .originalSite:
            return makeSwitchCell(
                title: "网站原貌与模型选择",
                subtitle: "临时停用 MiniChat 侧栏增强样式",
                symbol: "globe",
                isOn: snapshot.isOriginalSite
            ) { [weak self] isOn in
                self?.actions.onToggleOriginalSite(isOn)
                self?.reloadSnapshot()
            }
        }
    }

    private func cellForInterface(row: InterfaceRow) -> UITableViewCell {
        switch row {
        case .autoCollapseOnScroll:
            return makeSwitchCell(
                title: "滚动自动折叠顶栏",
                subtitle: "下滑收起为贴边悬浮胶囊",
                symbol: "arrow.up.and.down.text.horizontal",
                isOn: snapshot.autoCollapseOnScroll
            ) { [weak self] isOn in
                self?.actions.onToggleAutoCollapseOnScroll(isOn)
                self?.reloadSnapshot()
            }

        case .tabletAppRail:
            return makeSwitchCell(
                title: "横屏左侧 54pt 应用栏",
                subtitle: "开启时释放顶部横栏高度",
                symbol: "sidebar.leading",
                isOn: snapshot.prefersAppRail
            ) { [weak self] isOn in
                self?.actions.onToggleAppRail(isOn)
                self?.reloadSnapshot()
            }

        case .keepAwake:
            return makeSwitchCell(
                title: "保持屏幕常亮",
                subtitle: "适合长任务监控或大文件上传",
                symbol: "sun.max",
                isOn: snapshot.keepAwake
            ) { [weak self] isOn in
                self?.actions.onToggleKeepAwake(isOn)
                self?.reloadSnapshot()
            }
        }
    }

    private func cellForMemoryPool(rowIndex: Int) -> UITableViewCell {
        if rowIndex < snapshot.hotPlatforms.count {
            let platform = snapshot.hotPlatforms[rowIndex]
            let isCurrent = platform == snapshot.platform
            let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
            var config = cell.defaultContentConfiguration()
            config.text = platform.title
            config.secondaryText = isCurrent ? "前台活跃会话" : "后台热驻留 · 顶栏轻扫秒切"
            config.secondaryTextProperties.color = isCurrent ? .tintColor : .systemGreen
            config.image = ChatPlatformIcon.image(for: platform, size: 22)
            cell.contentConfiguration = config
            cell.selectionStyle = .none

            let dot = UIView(frame: CGRect(x: 0, y: 0, width: 9, height: 9))
            dot.layer.cornerRadius = 4.5
            dot.backgroundColor = isCurrent ? .tintColor : .systemGreen
            cell.accessoryView = dot
            return cell
        }

        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        let hasBackground = snapshot.backgroundHotCount > 0
        var config = cell.defaultContentConfiguration()
        config.text = hasBackground
            ? "手动释放后台热会话（\(snapshot.backgroundHotCount) 个）"
            : "无后台热会话可释放"
        config.textProperties.color = hasBackground ? .systemRed : .tertiaryLabel
        config.image = UIImage(systemName: "memorychip")
        config.imageProperties.tintColor = hasBackground ? .systemRed : .tertiaryLabel
        cell.contentConfiguration = config
        cell.selectionStyle = hasBackground ? .default : .none
        return cell
    }

    private func cellForShortcut(platform: ChatPlatform) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        var config = cell.defaultContentConfiguration()
        config.text = platform == snapshot.platform ? "\(platform.title) · 当前" : platform.title
        if copiedPlatform == platform {
            config.secondaryText = "已复制到剪贴板 ✓"
            config.secondaryTextProperties.color = .systemGreen
        } else {
            config.secondaryText = platform.shortcutURLString
            config.secondaryTextProperties.color = .secondaryLabel
        }
        config.image = ChatPlatformIcon.image(for: platform, size: 22)
        cell.contentConfiguration = config

        let copyIcon = UIImageView(
            image: UIImage(
                systemName: copiedPlatform == platform ? "checkmark.circle.fill" : "doc.on.doc",
                withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
            )
        )
        copyIcon.tintColor = copiedPlatform == platform ? .systemGreen : .secondaryLabel
        cell.accessoryView = copyIcon
        return cell
    }

    private func cellForMaintenance(row: MaintenanceRow) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        var config = cell.defaultContentConfiguration()
        switch row {
        case .login:
            config.text = "登录 \(snapshot.platform.shortTitle)"
            config.image = UIImage(systemName: "person.crop.circle")
            cell.accessoryType = .disclosureIndicator
        case .downloads:
            config.text = "查看下载"
            config.secondaryText = snapshot.hasActiveOrUnreadDownloads ? "有进行中或未查看文件" : nil
            config.secondaryTextProperties.color = .tintColor
            config.image = UIImage(
                systemName: snapshot.hasActiveOrUnreadDownloads ? "arrow.down.circle.fill" : "arrow.down.circle"
            )
            cell.accessoryType = .disclosureIndicator
        case .clearCache:
            config.text = "清理本站缓存（保留登录）"
            config.secondaryText = snapshot.hostDisplay
            config.secondaryTextProperties.color = .secondaryLabel
            config.image = UIImage(systemName: "trash")
        case .resetPermissions:
            config.text = "重置站点权限"
            config.secondaryText = "相机、麦克风与位置信息"
            config.secondaryTextProperties.color = .secondaryLabel
            config.image = UIImage(systemName: "hand.raised")
        case .checkUpdates:
            config.text = "查看版本与更新"
            config.image = UIImage(systemName: "arrow.down.app")
            cell.accessoryType = .disclosureIndicator
        }
        cell.contentConfiguration = config
        return cell
    }

    private func makeSwitchCell(
        title: String,
        subtitle: String?,
        symbol: String,
        isOn: Bool,
        onChange: @escaping (Bool) -> Void
    ) -> UITableViewCell {
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        var config = cell.defaultContentConfiguration()
        config.text = title
        config.secondaryText = subtitle
        config.secondaryTextProperties.color = .secondaryLabel
        config.image = UIImage(systemName: symbol)
        cell.contentConfiguration = config
        cell.selectionStyle = .none

        let toggle = UISwitch()
        toggle.isOn = isOn
        toggle.addAction(UIAction { action in
            guard let control = action.sender as? UISwitch else { return }
            onChange(control.isOn)
        }, for: .valueChanged)
        cell.accessoryView = toggle
        return cell
    }

    private func makeZoomAccessory() -> UIView {
        let current = snapshot.pageZoomLevel
        let minus = UIButton(type: .system)
        minus.setImage(
            UIImage(systemName: "minus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)),
            for: .normal
        )
        minus.isEnabled = current > (MiniPageZoom.levels.first ?? 50)
        minus.accessibilityLabel = "缩小网页"
        minus.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let next = MiniPageZoom.step(from: self.snapshot.pageZoomLevel, delta: -1)
            self.actions.onChangePageZoom(next)
            UISelectionFeedbackGenerator().selectionChanged()
            self.reloadSnapshot()
        }, for: .touchUpInside)

        let valueButton = UIButton(type: .system)
        valueButton.setTitle(MiniPageZoom.displayText(for: current), for: .normal)
        valueButton.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 14, weight: .semibold)
        valueButton.accessibilityLabel = "当前缩放 \(MiniPageZoom.displayText(for: current))，轻点选择档位"
        valueButton.addAction(UIAction { [weak self] _ in
            self?.pushZoomPicker()
        }, for: .touchUpInside)

        let plus = UIButton(type: .system)
        plus.setImage(
            UIImage(systemName: "plus", withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)),
            for: .normal
        )
        plus.isEnabled = current < (MiniPageZoom.levels.last ?? 200)
        plus.accessibilityLabel = "放大网页"
        plus.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let next = MiniPageZoom.step(from: self.snapshot.pageZoomLevel, delta: 1)
            self.actions.onChangePageZoom(next)
            UISelectionFeedbackGenerator().selectionChanged()
            self.reloadSnapshot()
        }, for: .touchUpInside)

        let stack = UIStackView(arrangedSubviews: [minus, valueButton, plus])
        stack.axis = .horizontal
        stack.alignment = .center
        stack.spacing = 4
        minus.widthAnchor.constraint(equalToConstant: 30).isActive = true
        minus.heightAnchor.constraint(equalToConstant: 30).isActive = true
        valueButton.widthAnchor.constraint(greaterThanOrEqualToConstant: 48).isActive = true
        valueButton.heightAnchor.constraint(equalToConstant: 30).isActive = true
        plus.widthAnchor.constraint(equalToConstant: 30).isActive = true
        plus.heightAnchor.constraint(equalToConstant: 30).isActive = true
        stack.frame = CGRect(x: 0, y: 0, width: 118, height: 32)
        return stack
    }

    private func pushZoomPicker() {
        let picker = MiniPageZoomPickerViewController(
            platformTitle: snapshot.platform.title,
            selectedLevel: snapshot.pageZoomLevel
        ) { [weak self] level in
            self?.actions.onChangePageZoom(level)
            self?.reloadSnapshot()
        }
        navigationController?.pushViewController(picker, animated: true)
    }

    // MARK: - UITableViewDelegate

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard let sec = Section(rawValue: indexPath.section) else { return }

        switch sec {
        case .currentApp:
            if currentAppRows()[indexPath.row] == .pageZoom {
                pushZoomPicker()
            }

        case .interfaceAndGestures:
            break

        case .memoryPool:
            if indexPath.row == snapshot.hotPlatforms.count && snapshot.backgroundHotCount > 0 {
                actions.onReleaseBackgroundSessions()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                reloadSnapshot()
            }

        case .shortcuts:
            let platform = ChatPlatform.allCases[indexPath.row]
            UIPasteboard.general.string = platform.shortcutURLString
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            copiedPlatform = platform
            copiedResetJob?.cancel()
            tableView.reloadSections(IndexSet(integer: Section.shortcuts.rawValue), with: .none)
            let job = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.copiedPlatform = nil
                self.tableView.reloadSections(IndexSet(integer: Section.shortcuts.rawValue), with: .none)
            }
            copiedResetJob = job
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.6, execute: job)

        case .siteMaintenance:
            let row = MaintenanceRow.allCases[indexPath.row]
            switch row {
            case .login:
                dismiss(animated: true) { [actions] in actions.onLogin() }
            case .downloads:
                dismiss(animated: true) { [actions] in actions.onOpenDownloads() }
            case .clearCache:
                dismiss(animated: true) { [actions] in actions.onClearSiteCache() }
            case .resetPermissions:
                dismiss(animated: true) { [actions] in actions.onResetSitePermissions() }
            case .checkUpdates:
                actions.onCheckUpdates()
            }
        }
    }
}

// 单应用完整网页缩放档位选择器
@MainActor
private final class MiniPageZoomPickerViewController: UITableViewController {
    private let platformTitle: String
    private var selectedLevel: Int
    private let onSelect: (Int) -> Void

    init(platformTitle: String, selectedLevel: Int, onSelect: @escaping (Int) -> Void) {
        self.platformTitle = platformTitle
        self.selectedLevel = MiniPageZoom.clamped(selectedLevel)
        self.onSelect = onSelect
        super.init(style: .insetGrouped)
        title = "\(platformTitle) 缩放"
    }

    required init?(coder: NSCoder) { fatalError("Programmatic only") }

    override func numberOfSections(in tableView: UITableView) -> Int { 2 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        section == 0 ? MiniPageZoom.levels.count : 1
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        var config = cell.defaultContentConfiguration()
        if indexPath.section == 0 {
            let level = MiniPageZoom.levels[indexPath.row]
            config.text = level == MiniPageZoom.defaultLevel
                ? "\(MiniPageZoom.displayText(for: level))（默认）"
                : MiniPageZoom.displayText(for: level)
            cell.accessoryType = level == selectedLevel ? .checkmark : .none
        } else {
            config.text = "恢复默认（100%）"
            config.textProperties.color = selectedLevel == MiniPageZoom.defaultLevel ? .tertiaryLabel : .tintColor
            cell.selectionStyle = selectedLevel == MiniPageZoom.defaultLevel ? .none : .default
        }
        cell.contentConfiguration = config
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let target = indexPath.section == 0 ? MiniPageZoom.levels[indexPath.row] : MiniPageZoom.defaultLevel
        guard target != selectedLevel else { return }
        selectedLevel = target
        UISelectionFeedbackGenerator().selectionChanged()
        onSelect(target)
        tableView.reloadData()
    }
}
