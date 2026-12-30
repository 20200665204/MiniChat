// SPDX-License-Identifier: GPL-3.0
import UIKit

@MainActor
func chatButton(_ symbol: String, _ label: String, _ handler: @escaping () -> Void) -> UIButton {
    let button = UIButton(type: .system)
    button.setImage(UIImage(systemName: symbol, withConfiguration:
        UIImage.SymbolConfiguration(pointSize: 19, weight: .medium)), for: .normal)
    button.tintColor = .label
    button.accessibilityLabel = label
    button.addAction(UIAction { _ in handler() }, for: .touchUpInside)
    button.translatesAutoresizingMaskIntoConstraints = false
    button.widthAnchor.constraint(equalToConstant: 44).isActive = true
    button.heightAnchor.constraint(equalToConstant: 44).isActive = true
    return button
}

@MainActor
private final class HistoryDiffableDataSource: UITableViewDiffableDataSource<String, ChatLink> {
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        let sections = snapshot().sectionIdentifiers
        return sections.indices.contains(section) ? sections[section] : nil
    }
}

@MainActor
final class HistorySidebar: UIView, UITableViewDelegate, UISearchBarDelegate {
    var toggle: (() -> Void)?
    var newChat: (() -> Void)?
    var settings: (() -> Void)?
    var website: (() -> Void)?
    var select: ((URL) -> Void)?
    var refresh: (() -> Void)?
    let search = UISearchBar()
    private let table = UITableView(frame: .zero, style: .plain)
    private lazy var dataSource: HistoryDiffableDataSource = makeDataSource()
    private let empty = UILabel()
    private var status = "正在同步网站历史…"
    private var items: [ChatLink] = []
    private var current: URL?
    private let platform: ChatPlatform
    private let account = UIButton(type: .system)

    init(platform: ChatPlatform) {
        self.platform = platform
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        clipsToBounds = true
        backgroundColor = UIColor { traits in
            if traits.userInterfaceStyle == .dark { return UIColor(white: 0.105, alpha: 1) }
            return platform == .gemini ? UIColor(red: 0.93, green: 0.955, blue: 1, alpha: 1)
                                       : UIColor(white: 0.968, alpha: 1)
        }
        let collapse = chatButton("sidebar.left", "收起侧栏") { [weak self] in self?.toggle?() }
        let create = chatButton("square.and.pencil", "新对话") { [weak self] in self?.newChat?() }
        let controls = UIStackView(arrangedSubviews: [collapse, UIView(), create])
        search.searchBarStyle = .minimal
        search.placeholder = "搜索"
        search.searchTextField.font = .preferredFont(forTextStyle: .subheadline)
        search.delegate = self
        search.autocapitalizationType = .none
        search.autocorrectionType = .no
        table.delegate = self
        table.backgroundColor = .clear
        table.separatorStyle = .none
        table.sectionHeaderTopPadding = 4
        table.keyboardDismissMode = .onDrag
        table.scrollsToTop = false
        table.rowHeight = 46
        table.register(UITableViewCell.self, forCellReuseIdentifier: "chat")
        _ = dataSource
        table.refreshControl = UIRefreshControl()
        table.refreshControl?.addAction(UIAction { [weak self] _ in
            self?.refresh?()
        }, for: .valueChanged)
        empty.font = .preferredFont(forTextStyle: .subheadline)
        empty.textAlignment = .center
        empty.textColor = .secondaryLabel
        empty.numberOfLines = 0
        let original = UIButton(type: .system)
        original.setTitle("查看网站历史  ↗", for: .normal)
        original.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        original.addAction(UIAction { [weak self] _ in self?.website?() }, for: .touchUpInside)
        var config = UIButton.Configuration.plain()
        config.title = "账户与设置"
        config.image = UIImage(systemName: "person.crop.circle.fill")
        config.imagePadding = 9
        config.baseForegroundColor = .label
        account.configuration = config
        account.contentHorizontalAlignment = .leading
        account.addAction(UIAction { [weak self] _ in self?.settings?() }, for: .touchUpInside)
        let gear = chatButton("gearshape", "更多设置") { [weak self] in self?.settings?() }
        let footer = UIStackView(arrangedSubviews: [account, gear])
        let border = UIView()
        border.backgroundColor = .separator
        let stack = UIStackView(arrangedSubviews: [controls, search, table, original, footer])
        stack.axis = .vertical
        for child in [stack, border] {
            addSubview(child)
            child.translatesAutoresizingMaskIntoConstraints = false
        }
        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            controls.heightAnchor.constraint(equalToConstant: 46),
            original.heightAnchor.constraint(equalToConstant: 42),
            footer.heightAnchor.constraint(equalToConstant: 48),
            border.trailingAnchor.constraint(equalTo: trailingAnchor),
            border.topAnchor.constraint(equalTo: topAnchor),
            border.bottomAnchor.constraint(equalTo: bottomAnchor),
            border.widthAnchor.constraint(equalToConstant: 0.5)
        ])
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(dismissPanel))
        swipe.direction = .left
        addGestureRecognizer(swipe)
        filter()
    }

    required init?(coder: NSCoder) { fatalError("Programmatic only") }
    @objc private func dismissPanel() { toggle?() }

    func update(_ links: [ChatLink], current: URL?) {
        endRefreshing()
        let linksChanged = items != links
        let currentChanged = self.current != current
        guard linksChanged || currentChanged else { return }
        let previousCurrent = self.current
        items = links
        self.current = current
        if linksChanged {
            filter()
        } else {
            refreshSelectionHighlight(previous: previousCurrent, current: current)
        }
    }

    func updateCurrentOnly(_ current: URL?) {
        guard self.current != current else { return }
        let previous = self.current
        self.current = current
        refreshSelectionHighlight(previous: previous, current: current)
    }

    func showStatus(_ message: String) {
        endRefreshing()
        guard items.isEmpty, status != message else { return }
        status = message
        filter()
    }

    func endRefreshing() {
        if table.refreshControl?.isRefreshing == true {
            table.refreshControl?.endRefreshing()
        }
    }

    func setPrivacyRedacted(_ redacted: Bool) {
        table.isHidden = redacted
    }

    func reset() {
        endRefreshing()
        status = "正在同步网站历史…"
        search.text = nil
        items = []
        current = nil
        filter()
    }

    private func makeDataSource() -> HistoryDiffableDataSource {
        let ds = HistoryDiffableDataSource(tableView: table) { [weak self] tableView, indexPath, item in
            let cell = tableView.dequeueReusableCell(withIdentifier: "chat", for: indexPath)
            self?.configureCell(cell, with: item)
            return cell
        }
        ds.defaultRowAnimation = .fade
        return ds
    }

    private func configureCell(_ cell: UITableViewCell, with item: ChatLink) {
        let selected = item.url == current
        var content = cell.defaultContentConfiguration()
        content.text = item.title
        content.textProperties.numberOfLines = 1
        content.textProperties.font = .preferredFont(forTextStyle: .body)
        content.directionalLayoutMargins.leading = 14
        cell.contentConfiguration = content
        var bg = UIBackgroundConfiguration.clear()
        bg.cornerRadius = 12
        bg.backgroundInsets = .init(top: 1, leading: 3, bottom: 1, trailing: 3)
        if selected {
            bg.backgroundColor = platform == .gemini ? UIColor.systemBlue.withAlphaComponent(0.14) : .quaternaryLabel
        }
        cell.backgroundConfiguration = bg
        cell.accessibilityTraits = selected ? [.button, .selected] : [.button]
    }

    private func refreshSelectionHighlight(previous: URL?, current: URL?) {
        var snapshot = dataSource.snapshot()
        let affected = snapshot.itemIdentifiers.filter { $0.url == previous || $0.url == current }
        guard !affected.isEmpty else { return }
        snapshot.reconfigureItems(affected)
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    private func filter() {
        let query = (search.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var sectionOrder: [String] = []
        var grouped: [String: [ChatLink]] = [:]
        for link in items where query.isEmpty || link.title.localizedStandardContains(query) {
            if grouped[link.section] == nil {
                sectionOrder.append(link.section)
                grouped[link.section] = []
            }
            grouped[link.section]?.append(link)
        }
        empty.text = query.isEmpty ? status : "没有匹配的对话"
        table.backgroundView = sectionOrder.isEmpty ? empty : nil

        var snapshot = NSDiffableDataSourceSnapshot<String, ChatLink>()
        snapshot.appendSections(sectionOrder)
        for sec in sectionOrder {
            if let rows = grouped[sec] {
                snapshot.appendItems(rows, toSection: sec)
            }
        }
        dataSource.apply(snapshot, animatingDifferences: false)
    }

    func searchBar(_ searchBar: UISearchBar, textDidChange searchText: String) { filter() }
    func searchBarSearchButtonClicked(_ searchBar: UISearchBar) { searchBar.resignFirstResponder() }

    func tableView(_ tableView: UITableView, willDisplayHeaderView view: UIView, forSection section: Int) {
        guard let header = view as? UITableViewHeaderFooterView else { return }
        header.textLabel?.textColor = .secondaryLabel
        header.textLabel?.font = .preferredFont(forTextStyle: .footnote)
        header.contentView.backgroundColor = backgroundColor
    }

    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        endEditing(true)
        guard let item = dataSource.itemIdentifier(for: indexPath) else { return }
        select?(item.url)
    }
}
