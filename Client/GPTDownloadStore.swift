// Derived from GPT-13 fcf6960. Modified by MiniChat, GPL-3.0. See NOTICE.md.
import Foundation
import GeckoView
import UIKit

extension Notification.Name {
    static let gptDownloadsDidChange = Notification.Name("GPTDownloadsDidChange")
}

@MainActor
final class MiniIdleTimerCoordinator {
    static let shared = MiniIdleTimerCoordinator()
    private var keepAwakeByUser = false
    private var keepAwakeByDownload = false

    var isUserKeepAwakeEnabled: Bool { keepAwakeByUser }

    func setUserKeepAwake(_ enabled: Bool) {
        keepAwakeByUser = enabled
        apply()
    }

    func setDownloadActive(_ active: Bool) {
        keepAwakeByDownload = active
        apply()
    }

    private func apply() {
        UIApplication.shared.isIdleTimerDisabled = keepAwakeByUser || keepAwakeByDownload
    }
}

struct GPTDownloadItem: Equatable {
    enum State: Equatable {
        case downloading
        case completed
    }

    let id: UUID
    let fileName: String
    let fileURL: URL?
    let mimeType: String?
    let addedAt: Date
    let downloadedBytes: Int64
    let expectedBytes: Int64?
    let state: State

    var progress: Double? {
        guard let expectedBytes, expectedBytes > 0 else { return nil }
        return min(max(Double(downloadedBytes) / Double(expectedBytes), 0), 1)
    }

    var isImageMedia: Bool {
        if let mime = mimeType?.lowercased(), mime.hasPrefix("image/") { return true }
        let ext = (fileName as NSString).pathExtension.lowercased()
        return ["jpg", "jpeg", "png", "webp", "gif", "heic", "heif", "bmp", "tif", "tiff"].contains(ext)
    }

    var isVideoMedia: Bool {
        if let mime = mimeType?.lowercased(), mime.hasPrefix("video/") { return true }
        let ext = (fileName as NSString).pathExtension.lowercased()
        return ["mp4", "mov", "m4v"].contains(ext)
    }
}

struct GPTDownloadSummary: Equatable {
    let items: [GPTDownloadItem]
    let activeCount: Int
    let hasUnviewedCompletedDownloads: Bool
}

private final class DownloadCancellationRegistry: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelledPaths = Set<String>()

    func markCancelled(_ path: String) {
        lock.lock()
        cancelledPaths.insert(path)
        lock.unlock()
    }

    func clear(_ path: String) {
        lock.lock()
        cancelledPaths.remove(path)
        lock.unlock()
    }

    func contains(_ path: String) -> Bool {
        lock.lock()
        let result = cancelledPaths.contains(path)
        lock.unlock()
        return result
    }

    func takeCancelled(_ path: String) -> Bool {
        lock.lock()
        let removed = cancelledPaths.remove(path) != nil
        lock.unlock()
        return removed
    }
}

@MainActor
final class GPTDownloadStore {
    static let shared = GPTDownloadStore()
    nonisolated private let cancellations = DownloadCancellationRegistry()

    private struct Record: Codable {
        let id: UUID
        let fileName: String
        let relativePath: String
        let sourceURL: String
        let mimeType: String?
        let fileSize: Int64
        let addedAt: Date
    }

    private struct ActiveDownload {
        let id: UUID
        let localFilePath: String
        let fileName: String
        let destinationURL: URL
        let sourceURL: String
        let mimeType: String?
        let addedAt: Date
        let expectedBytes: Int64?
        var downloadedBytes: Int64
    }

    private let fileManager = FileManager.default
    private let downloadsDirectory: URL
    private let manifestURL: URL
    private var records: [Record] = []
    private var activeDownloads: [String: ActiveDownload] = [:]
    private var hasUnviewedCompletedDownloads = false
    private var lastProgressNotification = Date.distantPast
    private var didLoadRecords = false

    // 供顶栏/胶囊/App Rail 读取红点状态，零磁盘 stat() 开销
    var hasHighlightBadge: Bool {
        !activeDownloads.isEmpty || hasUnviewedCompletedDownloads
    }

    private init() {
        guard let documents = fileManager.urls(for: .documentDirectory, in: .userDomainMask).first,
              let applicationSupport = fileManager.urls(
                for: .applicationSupportDirectory,
                in: .userDomainMask
              ).first else {
            fatalError("GPT download storage directories are unavailable")
        }

        downloadsDirectory = documents.appendingPathComponent("Downloads", isDirectory: true)
        let metadataDirectory = applicationSupport
            .appendingPathComponent("ReynardGPT", isDirectory: true)
        manifestURL = metadataDirectory.appendingPathComponent("Downloads.json")

        let downloadsDir = downloadsDirectory
        let metadataDir = metadataDirectory
        let manifest = manifestURL
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let fm = FileManager.default
            try? fm.createDirectory(at: downloadsDir, withIntermediateDirectories: true)
            try? fm.createDirectory(at: metadataDir, withIntermediateDirectories: true)
            var loaded: [Record] = []
            var pruned = false
            if let data = try? Data(contentsOf: manifest),
               let decoded = try? JSONDecoder().decode([Record].self, from: data) {
                loaded = decoded.filter { record in
                    fm.fileExists(atPath: downloadsDir.appendingPathComponent(record.relativePath).path)
                }
                pruned = loaded.count != decoded.count
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.didLoadRecords = true
                if self.records.isEmpty {
                    self.records = loaded
                } else {
                    let existingIDs = Set(self.records.map(\.id))
                    self.records.append(contentsOf: loaded.filter { !existingIDs.contains($0.id) })
                }
                if pruned {
                    self.saveRecords()
                }
                NotificationCenter.default.post(name: .gptDownloadsDidChange, object: self)
            }
        }
    }

    private func ensureDirectories() {
        try? fileManager.createDirectory(at: downloadsDirectory, withIntermediateDirectories: true)
        try? fileManager.createDirectory(at: manifestURL.deletingLastPathComponent(), withIntermediateDirectories: true)
    }

    func summary() -> GPTDownloadSummary {
        if !didLoadRecords {
            loadRecordsSyncIfNeeded()
        }
        let activeItems = activeDownloads.values.map { download in
            GPTDownloadItem(
                id: download.id,
                fileName: download.fileName,
                fileURL: nil,
                mimeType: download.mimeType,
                addedAt: download.addedAt,
                downloadedBytes: download.downloadedBytes,
                expectedBytes: download.expectedBytes,
                state: .downloading
            )
        }
        let completedItems = records.compactMap { record -> GPTDownloadItem? in
            let fileURL = downloadsDirectory.appendingPathComponent(record.relativePath)
            guard fileManager.fileExists(atPath: fileURL.path) else { return nil }
            return GPTDownloadItem(
                id: record.id,
                fileName: record.fileName,
                fileURL: fileURL,
                mimeType: record.mimeType,
                addedAt: record.addedAt,
                downloadedBytes: record.fileSize,
                expectedBytes: record.fileSize,
                state: .completed
            )
        }
        return GPTDownloadSummary(
            items: (activeItems + completedItems).sorted { $0.addedAt > $1.addedAt },
            activeCount: activeItems.count,
            hasUnviewedCompletedDownloads: hasUnviewedCompletedDownloads
        )
    }

    @discardableResult
    func begin(_ response: ExternalResponseInfo) -> Bool {
        if activeDownloads[response.localFilePath] != nil { return true }
        ensureDirectories()
        cancellations.clear(response.localFilePath)

        let fileName = uniqueFileName(
            suggestedName: response.filename,
            sourceURL: URL(string: response.url),
            mimeType: response.mimeType
        )
        let destinationURL = downloadsDirectory.appendingPathComponent(fileName)
        activeDownloads[response.localFilePath] = ActiveDownload(
            id: UUID(),
            localFilePath: response.localFilePath,
            fileName: fileName,
            destinationURL: destinationURL,
            sourceURL: response.url,
            mimeType: response.mimeType,
            addedAt: Date(),
            expectedBytes: response.contentLength,
            downloadedBytes: 0
        )
        notifyChange()
        return true
    }

    func update(localFilePath: String, bytesReceived: Int64) -> Bool {
        guard var active = activeDownloads[localFilePath] else { return false }
        active.downloadedBytes = max(0, bytesReceived)
        activeDownloads[localFilePath] = active

        let now = Date()
        if now.timeIntervalSince(lastProgressNotification) >= 0.1 {
            lastProgressNotification = now
            notifyChange()
        }
        return true
    }

    nonisolated func isCancelled(localFilePath: String) -> Bool {
        cancellations.contains(localFilePath)
    }

    func complete(localFilePath: String, succeeded: Bool) {
        let wasCancelled = cancellations.takeCancelled(localFilePath)
        guard let active = activeDownloads.removeValue(forKey: localFilePath) else {
            try? fileManager.removeItem(at: URL(fileURLWithPath: localFilePath))
            return
        }

        let temporaryURL = URL(fileURLWithPath: localFilePath)
        guard !wasCancelled, succeeded, importFile(from: temporaryURL, to: active.destinationURL) else {
            try? fileManager.removeItem(at: temporaryURL)
            notifyChange()
            return
        }

        let fileSize = ((try? fileManager.attributesOfItem(atPath: active.destinationURL.path)[.size])
            as? NSNumber)?.int64Value ?? active.downloadedBytes
        records.insert(
            Record(
                id: active.id,
                fileName: active.fileName,
                relativePath: active.destinationURL.lastPathComponent,
                sourceURL: active.sourceURL,
                mimeType: active.mimeType,
                fileSize: fileSize,
                addedAt: active.addedAt
            ),
            at: 0
        )
        hasUnviewedCompletedDownloads = true
        saveRecords()
        notifyChange()
    }

    func markCompletedAsViewed() {
        guard hasUnviewedCompletedDownloads else { return }
        hasUnviewedCompletedDownloads = false
        notifyChange()
    }

    func remove(id: UUID) {
        if let active = activeDownloads.first(where: { $0.value.id == id }) {
            cancellations.markCancelled(active.key)
            activeDownloads.removeValue(forKey: active.key)
            try? fileManager.removeItem(at: URL(fileURLWithPath: active.key))
            notifyChange()
            return
        }

        guard let index = records.firstIndex(where: { $0.id == id }) else { return }
        let record = records.remove(at: index)
        let fileURL = downloadsDirectory.appendingPathComponent(record.relativePath)
        try? fileManager.removeItem(at: fileURL)
        saveRecords()
        notifyChange()
    }

    func removeAllCompleted() {
        for record in records {
            let fileURL = downloadsDirectory.appendingPathComponent(record.relativePath)
            try? fileManager.removeItem(at: fileURL)
        }
        records.removeAll()
        hasUnviewedCompletedDownloads = false
        saveRecords()
        notifyChange()
    }

    private func loadRecordsSyncIfNeeded() {
        guard !didLoadRecords else { return }
        didLoadRecords = true
        ensureDirectories()
        guard let data = try? Data(contentsOf: manifestURL),
              let decoded = try? JSONDecoder().decode([Record].self, from: data) else {
            records = []
            return
        }
        records = decoded.filter { record in
            fileManager.fileExists(
                atPath: downloadsDirectory.appendingPathComponent(record.relativePath).path
            )
        }
        if records.count != decoded.count { saveRecords() }
    }

    private func saveRecords() {
        let snapshot = records
        let manifest = manifestURL
        DispatchQueue.global(qos: .utility).async {
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? FileManager.default.createDirectory(
                at: manifest.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            try? data.write(to: manifest, options: .atomic)
        }
    }

    private func importFile(from sourceURL: URL, to destinationURL: URL) -> Bool {
        guard fileManager.fileExists(atPath: sourceURL.path) else { return false }
        do {
            do {
                try fileManager.moveItem(at: sourceURL, to: destinationURL)
            } catch {
                try fileManager.copyItem(at: sourceURL, to: destinationURL)
                try? fileManager.removeItem(at: sourceURL)
            }
            return true
        } catch {
            try? fileManager.removeItem(at: destinationURL)
            return false
        }
    }

    private func uniqueFileName(
        suggestedName: String?,
        sourceURL: URL?,
        mimeType: String?
    ) -> String {
        let candidate = suggestedName?.trimmingCharacters(in: .whitespacesAndNewlines)
        let fallback = sourceURL?.lastPathComponent
        var name = sanitizedFileName(candidate?.isEmpty == false ? candidate! : fallback)
        if name.isEmpty { name = "Download" }
        if (name as NSString).pathExtension.isEmpty, let extensionName = fileExtension(for: mimeType) {
            name += ".\(extensionName)"
        }

        let base = (name as NSString).deletingPathExtension
        let pathExtension = (name as NSString).pathExtension
        var result = name
        var index = 2
        while fileManager.fileExists(atPath: downloadsDirectory.appendingPathComponent(result).path)
            || activeDownloads.values.contains(where: { $0.fileName == result }) {
            let suffix = pathExtension.isEmpty ? "" : ".\(pathExtension)"
            result = "\(base) (\(index))\(suffix)"
            index += 1
        }
        return result
    }

    private func sanitizedFileName(_ value: String?) -> String {
        guard let value else { return "" }
        let lastComponent = (value as NSString).lastPathComponent
        let forbidden = CharacterSet(charactersIn: "/\\:\0")
            .union(.controlCharacters)
        return lastComponent.unicodeScalars
            .map { forbidden.contains($0) ? "_" : String($0) }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func fileExtension(for mimeType: String?) -> String? {
        switch mimeType?.lowercased().split(separator: ";").first.map(String.init) {
        case "image/png": return "png"
        case "image/jpeg": return "jpg"
        case "image/webp": return "webp"
        case "image/gif": return "gif"
        case "image/heic": return "heic"
        case "image/heif": return "heif"
        case "image/svg+xml": return "svg"
        case "video/mp4": return "mp4"
        case "video/quicktime": return "mov"
        case "video/webm": return "webm"
        case "audio/mpeg": return "mp3"
        case "audio/mp4": return "m4a"
        case "audio/wav", "audio/x-wav": return "wav"
        case "application/pdf": return "pdf"
        case "application/zip": return "zip"
        case "application/gzip", "application/x-gzip": return "gz"
        case "application/json": return "json"
        case "text/plain": return "txt"
        case "text/csv": return "csv"
        case "text/markdown": return "md"
        case "application/vnd.openxmlformats-officedocument.wordprocessingml.document": return "docx"
        case "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet": return "xlsx"
        case "application/vnd.openxmlformats-officedocument.presentationml.presentation": return "pptx"
        default: return nil
        }
    }

    private func notifyChange() {
        MiniIdleTimerCoordinator.shared.setDownloadActive(!activeDownloads.isEmpty)
        NotificationCenter.default.post(name: .gptDownloadsDidChange, object: self)
    }
}
