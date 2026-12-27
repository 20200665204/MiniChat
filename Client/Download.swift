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
        var bytes = [UInt8](repeating: 0, count: 65536)
        var count: Int64 = 0
        while true {
            if isCancelled() { return false }
            let n = stream.read(&bytes, maxLength: 65536)
            if isCancelled() { return false }
            if n <= 0 { return n == 0 && count > 0 }
            var offset = 0
            while offset < n {
                if isCancelled() { return false }
                let wrote = bytes.withUnsafeBufferPointer { output.write($0.baseAddress! + offset, maxLength: n - offset) }
                if wrote <= 0 { return false }
                offset += wrote
            }
            count += Int64(n)
            progress(count)
        }
    }
}
