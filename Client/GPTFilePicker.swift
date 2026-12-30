// Derived from GPT-13 fcf6960. Modified by MiniChat, GPL-3.0. See NOTICE.md.
import GeckoView
import PhotosUI
import UIKit
import UniformTypeIdentifiers

private final class UploadNameAllocator: @unchecked Sendable {
    private let lock = NSLock()
    private var used = Set<String>()

    func reserve(in root: URL, preferredName: String, fallbackExtension: String?) -> URL {
        let baseRaw = (preferredName as NSString).lastPathComponent
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var candidate = baseRaw.isEmpty ? UUID().uuidString : baseRaw
        if (candidate as NSString).pathExtension.isEmpty,
           let ext = fallbackExtension, !ext.isEmpty {
            candidate += ".\(ext)"
        }
        let stem = (candidate as NSString).deletingPathExtension
        let ext = (candidate as NSString).pathExtension
        let fm = FileManager.default

        lock.lock()
        defer { lock.unlock() }
        var name = candidate
        var suffix = 2
        while used.contains(name) || fm.fileExists(atPath: root.appendingPathComponent(name).path) {
            name = ext.isEmpty ? "\(stem) (\(suffix))" : "\(stem) (\(suffix)).\(ext)"
            suffix += 1
        }
        used.insert(name)
        return root.appendingPathComponent(name)
    }
}

@MainActor
final class GPTFilePicker: NSObject {
    private weak var presenter: UIViewController?
    private var continuation: CheckedContinuation<[String: Any]?, Never>?
    private var allowsMultipleSelection = false
    private var isFolderMode = false
    private var mimeTypes: [String] = []
    private var anchorRect: CGRect?
    private var stagingOverlay: UIView?

    nonisolated static func cleanupStaleUploads(maxAge: TimeInterval = 24 * 3600) {
        let fm = FileManager.default
        let cutoff = Date().addingTimeInterval(-maxAge)
        for folder in ["MiniChatUploads", "ReynardGPTUploads"] {
            let dir = fm.temporaryDirectory.appendingPathComponent(folder, isDirectory: true)
            guard let children = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.contentModificationDateKey],
                options: .skipsHiddenFiles
            ) else { continue }
            for item in children {
                let modified = (try? item.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
                    ?? .distantPast
                if modified < cutoff {
                    try? fm.removeItem(at: item)
                }
            }
        }
    }

    func present(
        request: FilePickerPromptRequest,
        from presenter: UIViewController
    ) async -> [String: Any]? {
        guard presenter.viewIfLoaded?.window != nil,
              presenter.presentedViewController == nil else {
            return nil
        }
        self.presenter = presenter
        allowsMultipleSelection = request.mode == "multiple"
        isFolderMode = request.mode == "folder"
        mimeTypes = request.mimeTypes
        anchorRect = request.anchor.rect

        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            if isFolderMode {
                presentDocumentPicker()
            } else {
                presentSourceMenu()
            }
        }
    }

    func cancel() {
        hideStagingOverlay()
        presenter?.presentedViewController?.dismiss(animated: false)
        finish(nil)
    }

    private func presentSourceMenu() {
        guard let presenter, presenter.presentedViewController == nil else {
            finish(nil)
            return
        }

        let alert = UIAlertController(title: "添加附件", message: nil, preferredStyle: .actionSheet)
        alert.addAction(UIAlertAction(title: "照片图库", style: .default) { [weak self] _ in
            self?.presentPhotoPicker()
        })
        if UIImagePickerController.isSourceTypeAvailable(.camera) {
            alert.addAction(UIAlertAction(title: "拍照", style: .default) { [weak self] _ in
                self?.presentCameraPicker()
            })
        }
        alert.addAction(UIAlertAction(title: "选取文件", style: .default) { [weak self] _ in
            self?.presentDocumentPicker()
        })
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { [weak self] _ in
            self?.finish(nil)
        })

        if let popover = alert.popoverPresentationController {
            popover.sourceView = presenter.view
            if let rect = anchorRect, !rect.isEmpty, presenter.view.bounds.intersects(rect) {
                popover.sourceRect = rect
            } else {
                popover.sourceRect = CGRect(
                    x: presenter.view.bounds.midX,
                    y: presenter.view.bounds.maxY - 24,
                    width: 1,
                    height: 1
                )
            }
            popover.delegate = self
        }
        presenter.present(alert, animated: true)
    }

    private func presentDocumentPicker() {
        guard let presenter, presenter.presentedViewController == nil else {
            finish(nil)
            return
        }
        let picker: UIDocumentPickerViewController
        if isFolderMode {
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [.folder], asCopy: false)
        } else {
            picker = UIDocumentPickerViewController(forOpeningContentTypes: [.item], asCopy: true)
            picker.allowsMultipleSelection = allowsMultipleSelection
        }
        picker.delegate = self
        picker.presentationController?.delegate = self
        presenter.present(picker, animated: true)
    }

    private func presentPhotoPicker() {
        guard let presenter, presenter.presentedViewController == nil else {
            finish(nil)
            return
        }
        var configuration = PHPickerConfiguration()
        configuration.selectionLimit = allowsMultipleSelection ? 0 : 1
        // Preserve original HEIC / RAW / video assets whenever possible instead of forcing re-encoding.
        configuration.preferredAssetRepresentationMode = .current
        let normalized = mimeTypes.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
            .filter { !$0.isEmpty }
        if !normalized.isEmpty {
            let hasImages = normalized.contains { $0.hasPrefix("image/") || $0 == "*/*" }
            let hasVideos = normalized.contains { $0.hasPrefix("video/") || $0 == "*/*" }
            if hasImages && !hasVideos {
                configuration.filter = .images
            } else if hasVideos && !hasImages {
                configuration.filter = .videos
            } else if hasImages && hasVideos {
                configuration.filter = .any(of: [.images, .videos])
            }
        }
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = self
        picker.presentationController?.delegate = self
        presenter.present(picker, animated: true)
    }

    private func presentCameraPicker() {
        guard let presenter, presenter.presentedViewController == nil else {
            finish(nil)
            return
        }
        let picker = UIImagePickerController()
        picker.delegate = self
        picker.sourceType = .camera
        picker.presentationController?.delegate = self
        presenter.present(picker, animated: true)
    }

    private func showStagingOverlay(_ text: String) {
        guard let hostView = presenter?.view, stagingOverlay == nil else { return }
        let overlay = UIView()
        overlay.translatesAutoresizingMaskIntoConstraints = false
        overlay.backgroundColor = UIColor.black.withAlphaComponent(0.28)

        let card = UIVisualEffectView(effect: UIBlurEffect(style: .systemThickMaterial))
        card.translatesAutoresizingMaskIntoConstraints = false
        card.layer.cornerRadius = 16
        card.clipsToBounds = true

        let spinner = UIActivityIndicatorView(style: .medium)
        spinner.startAnimating()
        let label = UILabel()
        label.text = text
        label.font = .preferredFont(forTextStyle: .subheadline)
        label.textColor = .label
        label.numberOfLines = 2
        label.textAlignment = .center

        let stack = UIStackView(arrangedSubviews: [spinner, label])
        stack.axis = .vertical
        stack.alignment = .center
        stack.spacing = 10
        stack.translatesAutoresizingMaskIntoConstraints = false

        card.contentView.addSubview(stack)
        overlay.addSubview(card)
        hostView.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.topAnchor.constraint(equalTo: hostView.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: hostView.bottomAnchor),
            overlay.leadingAnchor.constraint(equalTo: hostView.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: hostView.trailingAnchor),
            card.centerXAnchor.constraint(equalTo: overlay.centerXAnchor),
            card.centerYAnchor.constraint(equalTo: overlay.centerYAnchor),
            card.widthAnchor.constraint(lessThanOrEqualTo: overlay.widthAnchor, constant: -48),
            stack.topAnchor.constraint(equalTo: card.contentView.topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: card.contentView.bottomAnchor, constant: -18),
            stack.leadingAnchor.constraint(equalTo: card.contentView.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: card.contentView.trailingAnchor, constant: -22),
        ])
        stagingOverlay = overlay
    }

    private func hideStagingOverlay() {
        stagingOverlay?.removeFromSuperview()
        stagingOverlay = nil
    }

    nonisolated private static func makeStagingDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("MiniChatUploads", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    nonisolated private static func copyIntoStaging(
        source: URL,
        root: URL,
        fallbackExtension: String?,
        allocator: UploadNameAllocator
    ) -> String? {
        let accessed = source.startAccessingSecurityScopedResource()
        defer { if accessed { source.stopAccessingSecurityScopedResource() } }
        let destination = allocator.reserve(
            in: root,
            preferredName: source.lastPathComponent,
            fallbackExtension: fallbackExtension
        )
        do {
            try FileManager.default.copyItem(at: source, to: destination)
            return destination.path
        } catch {
            return nil
        }
    }

    nonisolated private static func sanitizeFolderName(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/\\:\n\0")
        let joined = name.components(separatedBy: invalid).joined(separator: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? "Folder" : joined
    }

    nonisolated private static func mimeType(for fileURL: URL) -> String {
        let ext = fileURL.pathExtension
        if !ext.isEmpty, let type = UTType(filenameExtension: ext), let mime = type.preferredMIMEType {
            return mime
        }
        return "application/octet-stream"
    }

    nonisolated private static func stageFolderSync(from sourceURL: URL) -> [String: Any]? {
        Self.cleanupStaleUploads()
        let root = Self.makeStagingDirectory()
        let fm = FileManager.default
        let folderName = sanitizeFolderName(sourceURL.lastPathComponent)
        let destination = root.appendingPathComponent(folderName, isDirectory: true)
        do {
            try fm.createDirectory(at: root, withIntermediateDirectories: true)
            let accessed = sourceURL.startAccessingSecurityScopedResource()
            defer { if accessed { sourceURL.stopAccessingSecurityScopedResource() } }
            try fm.copyItem(at: sourceURL, to: destination)

            let enumerator = fm.enumerator(
                at: destination,
                includingPropertiesForKeys: [.isRegularFileKey, .contentModificationDateKey],
                options: [.skipsHiddenFiles]
            )
            var entries: [[String: Any]] = []
            let prefix = destination.path + "/"
            while let fileURL = enumerator?.nextObject() as? URL {
                let values = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .contentModificationDateKey])
                guard values?.isRegularFile == true else { continue }
                let relative = fileURL.path.hasPrefix(prefix)
                    ? String(fileURL.path.dropFirst(prefix.count))
                    : fileURL.lastPathComponent
                entries.append([
                    "filePath": fileURL.path,
                    "relativePath": folderName + "/" + relative,
                    "name": fileURL.lastPathComponent,
                    "type": mimeType(for: fileURL),
                    "lastModified": (values?.contentModificationDate ?? Date()).timeIntervalSince1970 * 1000.0,
                ])
            }
            return [
                "files": [destination.path],
                "filesInWebKitDirectory": entries,
            ]
        } catch {
            try? fm.removeItem(at: root)
            return nil
        }
    }

    nonisolated private static func writeImage(
        _ image: UIImage,
        root: URL,
        allocator: UploadNameAllocator
    ) -> String? {
        guard let data = image.jpegData(compressionQuality: 0.92) else { return nil }
        let destination = allocator.reserve(
            in: root,
            preferredName: "photo.jpg",
            fallbackExtension: "jpg"
        )
        do {
            try data.write(to: destination, options: .atomic)
            return destination.path
        } catch {
            return nil
        }
    }

    nonisolated private static func preferredTypeIdentifier(for provider: NSItemProvider) -> String? {
        let ids = provider.registeredTypeIdentifiers
        if let media = ids.first(where: { id in
            guard let type = UTType(id) else { return false }
            return type.conforms(to: .image) || type.conforms(to: .movie)
        }) {
            return media
        }
        return ids.first
    }

    private func stageDocuments(urls: [URL]) {
        guard !urls.isEmpty else {
            finish(nil)
            return
        }
        if isFolderMode, let folderURL = urls.first {
            showStagingOverlay("正在准备文件夹…")
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Self.stageFolderSync(from: folderURL)
                DispatchQueue.main.async { [weak self] in
                    self?.hideStagingOverlay()
                    self?.finish(result)
                }
            }
            return
        }

        if urls.count > 1 {
            showStagingOverlay("正在准备 \(urls.count) 个文件…")
        }
        DispatchQueue.global(qos: .userInitiated).async {
            Self.cleanupStaleUploads()
            let root = Self.makeStagingDirectory()
            let allocator = UploadNameAllocator()
            var result: [String: Any]?
            if (try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)) != nil {
                var paths: [String] = []
                for source in urls {
                    if let path = Self.copyIntoStaging(source: source, root: root, fallbackExtension: nil, allocator: allocator) {
                        paths.append(path)
                    }
                }
                if !paths.isEmpty { result = ["files": paths] }
            }
            DispatchQueue.main.async { [weak self] in
                self?.hideStagingOverlay()
                self?.finish(result)
            }
        }
    }

    private func stage(image: UIImage) {
        showStagingOverlay("正在准备照片…")
        DispatchQueue.global(qos: .userInitiated).async {
            Self.cleanupStaleUploads()
            let root = Self.makeStagingDirectory()
            let allocator = UploadNameAllocator()
            var result: [String: Any]?
            if (try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)) != nil,
               let path = Self.writeImage(image, root: root, allocator: allocator) {
                result = ["files": [path]]
            }
            DispatchQueue.main.async { [weak self] in
                self?.hideStagingOverlay()
                self?.finish(result)
            }
        }
    }

    private func stage(results: [PHPickerResult]) {
        guard !results.isEmpty else {
            finish(nil)
            return
        }
        showStagingOverlay(results.count > 1 ? "正在准备 \(results.count) 项媒体…" : "正在准备媒体…")
        DispatchQueue.global(qos: .utility).async {
            Self.cleanupStaleUploads()
        }
        let root = Self.makeStagingDirectory()
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        } catch {
            hideStagingOverlay()
            finish(nil)
            return
        }

        let group = DispatchGroup()
        let lock = NSLock()
        let allocator = UploadNameAllocator()
        var staged: [(Int, String)] = []

        for (index, result) in results.enumerated() {
            let provider = result.itemProvider
            group.enter()
            if let typeId = Self.preferredTypeIdentifier(for: provider) {
                _ = provider.loadFileRepresentation(forTypeIdentifier: typeId) { url, _ in
                    let fallbackExt = UTType(typeId)?.preferredFilenameExtension
                    if let url,
                       let path = Self.copyIntoStaging(source: url, root: root, fallbackExtension: fallbackExt, allocator: allocator) {
                        lock.lock()
                        staged.append((index, path))
                        lock.unlock()
                        group.leave()
                    } else if provider.canLoadObject(ofClass: UIImage.self) {
                        _ = provider.loadObject(ofClass: UIImage.self) { object, _ in
                            if let image = object as? UIImage,
                               let path = Self.writeImage(image, root: root, allocator: allocator) {
                                lock.lock()
                                staged.append((index, path))
                                lock.unlock()
                            }
                            group.leave()
                        }
                    } else {
                        group.leave()
                    }
                }
            } else if provider.canLoadObject(ofClass: UIImage.self) {
                _ = provider.loadObject(ofClass: UIImage.self) { object, _ in
                    if let image = object as? UIImage,
                       let path = Self.writeImage(image, root: root, allocator: allocator) {
                        lock.lock()
                        staged.append((index, path))
                        lock.unlock()
                    }
                    group.leave()
                }
            } else {
                group.leave()
            }
        }

        group.notify(queue: .main) { [weak self] in
            lock.lock()
            let paths = staged.sorted { $0.0 < $1.0 }.map(\.1)
            lock.unlock()
            Task { @MainActor [weak self] in
                self?.hideStagingOverlay()
                self?.finish(paths.isEmpty ? nil : ["files": paths])
            }
        }
    }

    private func finish(_ result: [String: Any]?) {
        hideStagingOverlay()
        guard let continuation else { return }
        self.continuation = nil
        continuation.resume(returning: result)
    }
}

extension GPTFilePicker: UIPopoverPresentationControllerDelegate {
    func presentationControllerDidDismiss(_ presentationController: UIPresentationController) {
        finish(nil)
    }
}

extension GPTFilePicker: PHPickerViewControllerDelegate {
    nonisolated func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        Task { @MainActor [weak self] in
            picker.dismiss(animated: true)
            self?.stage(results: results)
        }
    }
}

extension GPTFilePicker: UIDocumentPickerDelegate {
    nonisolated func documentPicker(
        _ controller: UIDocumentPickerViewController,
        didPickDocumentsAt urls: [URL]
    ) {
        Task { @MainActor [weak self] in
            self?.stageDocuments(urls: urls)
        }
    }

    nonisolated func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Task { @MainActor [weak self] in self?.finish(nil) }
    }
}

extension GPTFilePicker: UIImagePickerControllerDelegate, UINavigationControllerDelegate {
    nonisolated func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
        Task { @MainActor [weak self] in
            picker.dismiss(animated: true)
            self?.finish(nil)
        }
    }

    nonisolated func imagePickerController(
        _ picker: UIImagePickerController,
        didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
    ) {
        let mediaURL = info[.mediaURL] as? URL
        let imageURL = info[.imageURL] as? URL
        let image = info[.originalImage] as? UIImage
        Task { @MainActor [weak self] in
            picker.dismiss(animated: true)
            if let mediaURL {
                self?.stageDocuments(urls: [mediaURL])
            } else if let imageURL {
                self?.stageDocuments(urls: [imageURL])
            } else if let image {
                self?.stage(image: image)
            } else {
                self?.finish(nil)
            }
        }
    }
}
