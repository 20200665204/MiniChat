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
        filename = r.header("Content-Disposition")?.components(separatedBy: "filename=").dropFirst().first?
            .components(separatedBy: ";").first?.trimmingCharacters(in: CharacterSet(charactersIn: "\" "))
    }

    func save(_ stream: InputStream, progress: (Int64) -> Void) -> Bool {
        guard let output = OutputStream(toFileAtPath: localFilePath, append: false) else { return false }
        stream.open()
        output.open()
        defer { stream.close(); output.close() }
        var bytes = [UInt8](repeating: 0, count: 65536)
        var count: Int64 = 0
        while true {
            let n = stream.read(&bytes, maxLength: 65536)
            if n <= 0 { return n == 0 && count > 0 }
            var offset = 0
            while offset < n {
                let wrote = bytes.withUnsafeBufferPointer { output.write($0.baseAddress! + offset, maxLength: n - offset) }
                if wrote <= 0 { return false }
                offset += wrote
            }
            count += Int64(n)
            progress(count)
        }
    }
}
