// Derived from GPT-13 fcf6960. Modified by MiniChat, GPL-3.0. See NOTICE.md.
import Photos
import UIKit

@MainActor
final class GPTDownloadsViewController: UITableViewController {
    private let store: GPTDownloadStore
    private var items: [GPTDownloadItem] = []
    private let emptyLabel: UILabel = {
        let label = UILabel()
        label.text = "暂无下载\n已下载文件也可在系统「文件」→ MiniChat → Downloads 中查看"
        label.textAlignment = .center
        label.textColor = .secondaryLabel
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.numberOfLines = 0
        return label
    }()

    init(store: GPTDownloadStore = .shared) {
        self.store = store
        super.init(style: .insetGrouped)
        title = "下载"
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        navigationItem.rightBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .done,
            target: self,
            action: #selector(done)
        )
        navigationItem.leftBarButtonItem = UIBarButtonItem(
            barButtonSystemItem: .trash,
            target: self,
            action: #selector(clearCompleted)
        )
        NotificationCenter.default.addObserver(
            self,
            selector: #selector(downloadsDidChange),
            name: .gptDownloadsDidChange,
            object: store
        )
        reloadDownloads()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        store.markCompletedAsViewed()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    override func numberOfSections(in tableView: UITableView) -> Int { 1 }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        items.count
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        items.isEmpty ? nil : "所有已完成文件保存在系统「文件」App → MiniChat → Downloads。"
    }

    private static let dateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.dateStyle = .short
        formatter.timeStyle = .short
        return formatter
    }()

    override func tableView(
        _ tableView: UITableView,
        cellForRowAt indexPath: IndexPath
    ) -> UITableViewCell {
        let item = items[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "download")
            ?? UITableViewCell(style: .subtitle, reuseIdentifier: "download")
        var config = cell.defaultContentConfiguration()
        config.text = item.fileName
        config.textProperties.lineBreakMode = .byTruncatingMiddle
        config.image = UIImage(
            systemName: iconName(for: item),
            withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)
        )
        config.imageProperties.tintColor = .label

        switch item.state {
        case .downloading:
            let progressText = item.progress.map { "\(Int($0 * 100))%" } ?? "下载中"
            config.secondaryText = "\(progressText) · \(byteCount(item.downloadedBytes))"
            config.secondaryTextProperties.color = .secondaryLabel
            let spinner = (cell.accessoryView as? UIActivityIndicatorView) ?? UIActivityIndicatorView(style: .medium)
            spinner.startAnimating()
            cell.accessoryView = spinner
            cell.accessoryType = .none
            cell.selectionStyle = .none
        case .completed:
            config.secondaryText = "\(byteCount(item.downloadedBytes)) · \(dateText(item.addedAt))"
            config.secondaryTextProperties.color = .secondaryLabel
            cell.accessoryView = nil
            cell.accessoryType = .disclosureIndicator
            cell.selectionStyle = .default
        }
        cell.contentConfiguration = config
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let item = items[indexPath.row]
        guard item.state == .completed, let fileURL = item.fileURL else { return }

        if item.isImageMedia || item.isVideoMedia {
            let sheet = UIAlertController(title: item.fileName, message: nil, preferredStyle: .actionSheet)
            sheet.addAction(UIAlertAction(title: "保存到系统相册", style: .default) { [weak self] _ in
                self?.saveToPhotos(fileURL: fileURL, isVideo: item.isVideoMedia)
            })
            sheet.addAction(UIAlertAction(title: "分享 / 存到“文件”", style: .default) { [weak self] _ in
                self?.share(fileURL: fileURL, at: indexPath)
            })
            sheet.addAction(UIAlertAction(title: "取消", style: .cancel))
            if let popover = sheet.popoverPresentationController {
                popover.sourceView = tableView
                popover.sourceRect = tableView.rectForRow(at: indexPath)
            }
            present(sheet, animated: true)
            return
        }

        share(fileURL: fileURL, at: indexPath)
    }

    override func tableView(
        _ tableView: UITableView,
        trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath
    ) -> UISwipeActionsConfiguration? {
        let item = items[indexPath.row]
        let title = item.state == .downloading ? "取消" : "删除"
        let action = UIContextualAction(style: .destructive, title: title) { [weak self] _, _, finish in
            self?.store.remove(id: item.id)
            finish(true)
        }
        return UISwipeActionsConfiguration(actions: [action])
    }

    private func share(fileURL: URL, at indexPath: IndexPath) {
        let activity = UIActivityViewController(activityItems: [fileURL], applicationActivities: nil)
        if let popover = activity.popoverPresentationController {
            popover.sourceView = tableView
            popover.sourceRect = tableView.rectForRow(at: indexPath)
        }
        present(activity, animated: true)
    }

    private func saveToPhotos(fileURL: URL, isVideo: Bool) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { [weak self] status in
            guard status == .authorized || status == .limited else {
                Task { @MainActor [weak self] in
                    self?.presentNotice(
                        title: "无法写入相册",
                        message: "请在系统设置中允许 MiniChat 添加照片权限。"
                    )
                }
                return
            }
            PHPhotoLibrary.shared().performChanges({
                if isVideo {
                    PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: fileURL)
                } else {
                    PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: fileURL)
                }
            }) { [weak self] success, error in
                Task { @MainActor [weak self] in
                    if success {
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                        self?.presentNotice(title: "已保存到系统相册", message: nil)
                    } else {
                        self?.presentNotice(
                            title: "保存失败",
                            message: error?.localizedDescription ?? "此媒体格式暂不支持直接写入系统相册，可通过分享菜单保存。"
                        )
                    }
                }
            }
        }
    }

    private func presentNotice(title: String, message: String?) {
        guard presentedViewController == nil else { return }
        let alert = UIAlertController(title: title, message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "好", style: .default))
        present(alert, animated: true)
    }

    @objc private func downloadsDidChange() {
        reloadDownloads()
    }

    private func reloadDownloads() {
        let summary = store.summary()
        items = summary.items
        tableView.backgroundView = items.isEmpty ? emptyLabel : nil
        navigationItem.leftBarButtonItem?.isEnabled = items.contains { $0.state == .completed }
        tableView.reloadData()
    }

    @objc private func clearCompleted() {
        let alert = UIAlertController(
            title: "删除所有已完成的下载？",
            message: "文件会从 MiniChat 的下载目录中永久删除。",
            preferredStyle: .alert
        )
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            self?.store.removeAllCompleted()
        })
        present(alert, animated: true)
    }

    @objc private func done() {
        dismiss(animated: true)
    }

    private func iconName(for item: GPTDownloadItem) -> String {
        if item.isImageMedia { return "photo" }
        if item.isVideoMedia { return "film" }
        guard let mimeType = item.mimeType?.lowercased() else { return "doc" }
        if mimeType.hasPrefix("audio/") { return "waveform" }
        if mimeType == "application/pdf" { return "doc.richtext" }
        if mimeType.contains("zip") || mimeType.contains("archive") || mimeType.contains("gzip") { return "archivebox" }
        return "doc"
    }

    private func byteCount(_ value: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, value), countStyle: .file)
    }

    private func dateText(_ date: Date) -> String {
        Self.dateFormatter.string(from: date)
    }
}
