import Foundation
import GeckoView

struct ExternalResponseInfo {
    let localFilePath: String
    let filename: String?
    let url: String
    let mimeType: String?
    let contentLength: Int64?

    init(_ r: WebResponse) {
        localFilePath = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString).path
        url = r.uri
        mimeType = r.header("Content-Type")
        contentLength = r.header("Content-Length").flatMap(Int64.init)
        filename = ContentDispositionParser.filename(from: r.header("Content-Disposition"))
    }

    func save(
        _ stream: InputStream,
        isCancelled: () -> Bool = { false },
        progress: (Int64) -> Void
    ) -> Bool {
        guard !isCancelled(),
              let output = OutputStream(toFileAtPath: localFilePath, append: false) else {
            stream.close()
            return false
        }
        stream.open()
        output.open()
        defer { stream.close(); output.close() }
        let bufferSize = 262_144
        var bytes = [UInt8](repeating: 0, count: bufferSize)
        var count: Int64 = 0
        var lastReportAt: CFAbsoluteTime = 0
        while true {
            if isCancelled() { return false }
            let n = stream.read(&bytes, maxLength: bufferSize)
            if isCancelled() { return false }
            if n <= 0 {
                if n == 0 && count > 0 {
                    progress(count)
                    return true
                }
                return false
            }
            var offset = 0
            while offset < n {
                if isCancelled() { return false }
                let wrote = bytes.withUnsafeBufferPointer { output.write($0.baseAddress! + offset, maxLength: n - offset) }
                if wrote <= 0 { return false }
                offset += wrote
            }
            count += Int64(n)
            let now = CFAbsoluteTimeGetCurrent()
            if now - lastReportAt >= 0.1 {
                lastReportAt = now
                progress(count)
            }
        }
    }
}
