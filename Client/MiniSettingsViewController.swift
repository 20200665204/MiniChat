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
    let pullToRefreshEnabled: Bool
    let prefersAppRail: Bool
    let keepAwake: Bool
    let isInChat: Bool
    let isOriginalSite: Bool
    let hotPlatforms: [ChatPlatform]
    let warmPlatforms: [ChatPlatform]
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
    let onTogglePullToRefresh: (Bool) -> Void
    let onToggleAppRail: (Bool) -> Void
    let onToggleKeepAwake: (Bool) -> Void
    let onChangePoolCapacity: (Int) -> Void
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
        case pullToRefresh
        case tabletAppRail
        case keepAwake
    }

    private enum MemoryRow {
        case capacitySelector
        case hotApp(ChatPlatform)
        case warmApp(ChatPlatform)
        case releaseBackground
    }

    private enum CellID {
        static let standard = "mini.settings.standard"
        static let toggle = "mini.settings.toggle"
        static let zoom = "mini.settings.zoom"
        static let capacity = "mini.settings.capacity"
        static let shortcut = "mini.settings.shortcut"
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

    private func reloadSnapshot(section: Section? = nil) {
        snapshot = actions.fetchSnapshot()
        if let section {
            tableView.reloadSections(IndexSet(integer: section.rawValue), with: .none)
        } else {
            tableView.reloadData()
        }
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
        var rows: [InterfaceRow] = [.autoCollapseOnScroll, .pullToRefresh]
        if snapshot.device == .tablet {
            rows.append(.tabletAppRail)
        }
        rows.append(.keepAwake)
        return rows
    }

    private func memoryRows() -> [MemoryRow] {
        var rows: [MemoryRow] = [.capacitySelector]
        rows.append(contentsOf: snapshot.hotPlatforms.map { .hotApp($0) })
        let warmOnly = snapshot.warmPlatforms.filter { !snapshot.hotPlatforms.contains($0) }
        rows.append(contentsOf: warmOnly.map { .warmApp($0) })
        rows.append(.releaseBackground)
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
            return memoryRows().count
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
                return "120Hz 原生动态顶栏零重排跟手收起，轻点状态栏平滑回顶；iPad 横屏宽屏开启 54pt 左侧应用栏可释放顶栏高度。"
            }
            return "120Hz 原生动态顶栏随滚动无重排收起，轻点状态栏平滑回顶；悬浮胶囊轻点展开、反向快拂秒切上一个热驻留应用。"
        case .memoryPool:
            return "热驻留会话切回零重载；被淘汰会话自动保存低分快照与路由温态，切回无白屏闪现。可按设备内存选择 2 或 3 槽上限。"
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
            return cellForMemoryPool(row: memoryRows()[indexPath.row], tableView: tableView)
        case .shortcuts:
            return cellForShortcut(platform: ChatPlatform.allCases[indexPath.row], tableView: tableView)
        case .siteMaintenance:
            return cellForMaintenance(row: MaintenanceRow.allCases[indexPath.row], tableView: tableView)
        }
    }

    private func cellForCurrentApp(row: CurrentAppRow) -> UITableViewCell {
        switch row {
        case .pageZoom:
            let cell = tableView.dequeueReusableCell(withIdentifier: CellID.zoom)
                ?? UITableViewCell(style: .subtitle, reuseIdentifier: CellID.zoom)
            var config = cell.defaultContentConfiguration()
            config.text = "网页缩放"
            config.secondaryText = "实时生效 · 轻点选全部档位"
            config.secondaryTextProperties.color = .secondaryLabel
            config.image = UIImage(systemName: "textformat.size")
            cell.contentConfiguration = config
            cell.accessoryView = makeZoomAccessory()
            cell.accessoryType = .none
            cell.selectionStyle = .default
            return cell

        case .desktopMode:
            return makeSwitchCell(
                title: "桌面版视图",
                subtitle: "为 \(snapshot.platform.shortTitle) 请求桌面布局",
                symbol: "desktopcomputer",
                isOn: snapshot.prefersDesktopMode
            ) { [weak self] isOn in
                self?.actions.onToggleDesktopMode(isOn)
                self?.reloadSnapshot(section: .currentApp)
            }

        case .defaultCollapsed:
            return makeSwitchCell(
                title: "默认折叠顶栏（沉浸模式）",
                subtitle: "记忆 \(snapshot.platform.shortTitle) 的沉浸状态",
                symbol: "rectangle.compress.vertical",
                isOn: snapshot.defaultCollapsedHeader
            ) { [weak self] isOn in
                guard let self else { return }
                self.actions.onToggleDefaultCollapsed(isOn)
                self.snapshot = self.actions.fetchSnapshot()
            }

        case .originalSite:
            return makeSwitchCell(
                title: "网站原貌与模型选择",
                subtitle: "临时停用 MiniChat 侧栏增强样式",
                symbol: "globe",
                isOn: snapshot.isOriginalSite
            ) { [weak self] isOn in
                guard let self else { return }
                self.actions.onToggleOriginalSite(isOn)
                self.snapshot = self.actions.fetchSnapshot()
            }
        }
    }

    private func cellForInterface(row: InterfaceRow) -> UITableViewCell {
        switch row {
        case .autoCollapseOnScroll:
            return makeSwitchCell(
                title: "滚动自动折叠顶栏",
                subtitle: "120Hz 跟手收起为贴边悬浮胶囊",
                symbol: "arrow.up.and.down.text.horizontal",
                isOn: snapshot.autoCollapseOnScroll
            ) { [weak self] isOn in
                guard let self else { return }
                self.actions.onToggleAutoCollapseOnScroll(isOn)
                self.snapshot = self.actions.fetchSnapshot()
            }

        case .pullToRefresh:
            return makeSwitchCell(
                title: "顶部下拉刷新",
                subtitle: "在页面顶部下拉弹性刷新当前页",
                symbol: "arrow.clockwise.circle",
                isOn: snapshot.pullToRefreshEnabled
            ) { [weak self] isOn in
                guard let self else { return }
                self.actions.onTogglePullToRefresh(isOn)
                self.snapshot = self.actions.fetchSnapshot()
            }

        case .tabletAppRail:
            return makeSwitchCell(
                title: "横屏左侧 54pt 应用栏",
                subtitle: "开启时释放顶部横栏高度",
                symbol: "sidebar.leading",
                isOn: snapshot.prefersAppRail
            ) { [weak self] isOn in
                guard let self else { return }
                self.actions.onToggleAppRail(isOn)
                self.snapshot = self.actions.fetchSnapshot()
            }

        case .keepAwake:
            return makeSwitchCell(
                title: "保持屏幕常亮",
                subtitle: "适合长任务监控或大文件上传",
                symbol: "sun.max",
                isOn: snapshot.keepAwake
            ) { [weak self] isOn in
                guard let self else { return }
                self.actions.onToggleKeepAwake(isOn)
                self.snapshot = self.actions.fetchSnapshot()
            }
        }
    }

    private func cellForMemoryPool(row: MemoryRow, tableView: UITableView) -> UITableViewCell {
        switch row {
        case .capacitySelector:
            let cell = tableView.dequeueReusableCell(withIdentifier: CellID.capacity)
                ?? UITableViewCell(style: .subtitle, reuseIdentifier: CellID.capacity)
            var config = cell.defaultContentConfiguration()
            config.text = "热驻留槽位上限"
            config.secondaryText = snapshot.poolCapacity >= 3 ? "极速多开（3 槽）" : "均衡省内存（2 槽）"
            config.secondaryTextProperties.color = .secondaryLabel
            config.image = UIImage(systemName: "square.stack.3d.up")
            cell.contentConfiguration = config
            cell.selectionStyle = .none
            cell.accessoryType = .none

            let control = UISegmentedControl(items: MiniChromePreferences.validPoolCapacities.map { "\($0) 槽" })
            control.selectedSegmentIndex = MiniChromePreferences.validPoolCapacities.firstIndex(of: snapshot.poolCapacity) ?? 0
            control.addAction(UIAction { [weak self] action in
                guard let seg = action.sender as? UISegmentedControl,
                      MiniChromePreferences.validPoolCapacities.indices.contains(seg.selectedSegmentIndex) else { return }
                let nextCap = MiniChromePreferences.validPoolCapacities[seg.selectedSegmentIndex]
                MiniHaptics.selection()
                self?.actions.onChangePoolCapacity(nextCap)
                self?.reloadSnapshot(section: .memoryPool)
            }, for: .valueChanged)
            control.sizeToFit()
            cell.accessoryView = control
            return cell

        case .hotApp(let platform):
            let isCurrent = platform == snapshot.platform
            let cell = tableView.dequeueReusableCell(withIdentifier: CellID.standard)
                ?? UITableViewCell(style: .subtitle, reuseIdentifier: CellID.standard)
            var config = cell.defaultContentConfiguration()
            config.text = platform.title
            config.secondaryText = isCurrent ? "前台活跃会话" : "后台热驻留 · 轻扫/快拂秒切"
            config.secondaryTextProperties.color = isCurrent ? .tintColor : .systemGreen
            config.image = ChatPlatformIcon.image(for: platform, size: 22)
            cell.contentConfiguration = config
            cell.selectionStyle = .none
            cell.accessoryType = .none

            let dot = UIView(frame: CGRect(x: 0, y: 0, width: 9, height: 9))
            dot.layer.cornerRadius = 4.5
            dot.backgroundColor = isCurrent ? .tintColor : .systemGreen
            cell.accessoryView = dot
            return cell

        case .warmApp(let platform):
            let cell = tableView.dequeueReusableCell(withIdentifier: CellID.standard)
                ?? UITableViewCell(style: .subtitle, reuseIdentifier: CellID.standard)
            var config = cell.defaultContentConfiguration()
            config.text = platform.title
            config.secondaryText = "温态快照已释放内存 · 切回零白屏恢复"
            config.secondaryTextProperties.color = .systemOrange
            config.image = ChatPlatformIcon.image(for: platform, size: 22)
            cell.contentConfiguration = config
            cell.selectionStyle = .none
            cell.accessoryType = .none

            let dot = UIView(frame: CGRect(x: 0, y: 0, width: 9, height: 9))
            dot.layer.cornerRadius = 4.5
            dot.backgroundColor = .systemOrange
            cell.accessoryView = dot
            return cell

        case .releaseBackground:
            let cell = tableView.dequeueReusableCell(withIdentifier: CellID.standard)
                ?? UITableViewCell(style: .default, reuseIdentifier: CellID.standard)
            let hasBackground = snapshot.backgroundHotCount > 0
            var config = cell.defaultContentConfiguration()
            config.text = hasBackground
                ? "手动释放后台热会话（\(snapshot.backgroundHotCount) 个）"
                : "无后台热会话可释放"
            config.textProperties.color = hasBackground ? .systemRed : .tertiaryLabel
            config.image = UIImage(systemName: "memorychip")
            config.imageProperties.tintColor = hasBackground ? .systemRed : .tertiaryLabel
            cell.contentConfiguration = config
            cell.accessoryView = nil
            cell.accessoryType = .none
            cell.selectionStyle = hasBackground ? .default : .none
            return cell
        }
    }

    private func cellForShortcut(platform: ChatPlatform, tableView: UITableView) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: CellID.shortcut)
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: CellID.shortcut)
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
        cell.accessoryType = .none
        cell.selectionStyle = .default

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

    private func cellForMaintenance(row: MaintenanceRow, tableView: UITableView) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: CellID.standard)
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: CellID.standard)
        cell.accessoryView = nil
        cell.selectionStyle = .default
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
            cell.accessoryType = .none
        case .resetPermissions:
            config.text = "重置站点权限"
            config.secondaryText = "相机、麦克风与位置信息"
            config.secondaryTextProperties.color = .secondaryLabel
            config.image = UIImage(systemName: "hand.raised")
            cell.accessoryType = .none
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
        let cell = tableView.dequeueReusableCell(withIdentifier: CellID.toggle)
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: CellID.toggle)
        var config = cell.defaultContentConfiguration()
        config.text = title
        config.secondaryText = subtitle
        config.secondaryTextProperties.color = .secondaryLabel
        config.image = UIImage(systemName: symbol)
        cell.contentConfiguration = config
        cell.selectionStyle = .none
        cell.accessoryType = .none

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
            MiniHaptics.selection()
            self.snapshot = self.actions.fetchSnapshot()
            self.tableView.reloadRows(at: [IndexPath(row: 0, section: Section.currentApp.rawValue)], with: .none)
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
            MiniHaptics.selection()
            self.snapshot = self.actions.fetchSnapshot()
            self.tableView.reloadRows(at: [IndexPath(row: 0, section: Section.currentApp.rawValue)], with: .none)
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
            let rows = memoryRows()
            if rows.indices.contains(indexPath.row), case .releaseBackground = rows[indexPath.row], snapshot.backgroundHotCount > 0 {
                actions.onReleaseBackgroundSessions()
                MiniHaptics.success()
                reloadSnapshot(section: .memoryPool)
            }

        case .shortcuts:
            let platform = ChatPlatform.allCases[indexPath.row]
            UIPasteboard.general.string = platform.shortcutURLString
            MiniHaptics.success()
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
        MiniHaptics.selection()
        onSelect(target)
        tableView.reloadData()
    }
}
