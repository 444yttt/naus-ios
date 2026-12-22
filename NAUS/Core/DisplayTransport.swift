import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Transport only. The caller validates the complete display schema before staging a change.
enum DisplayTransport {
    static let endpoint = URL(string: "https://naus.studio/app-config/v1/demo.json")!
    static let maxBytes = 32 * 1024

    private enum Failure: LocalizedError {
        case file, network, response, redirect, type, size, empty

        var errorDescription: String? {
            switch self {
            case .file: return "設定ファイルを開けません。通常の JSON ファイルを選んでください。"
            case .network: return "表示設定を取得できません。通信状況を確認するか、ファイルから読み込んでください。"
            case .response: return "配信先の表示設定を確認できませんでした。"
            case .redirect: return "転送先からは表示設定を取得できません。"
            case .type: return "配信先の形式が JSON と異なります。"
            case .size: return "表示設定は 32 KB 以下にしてください。"
            case .empty: return "表示設定が空です。"
            }
        }
    }

    static func readFile(_ url: URL) throws -> Data {
        guard url.isFileURL, url.pathExtension.lowercased() == "json" else { throw Failure.file }
        #if canImport(Darwin)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #endif
        do {
            let info = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard info.isRegularFile == true, info.isSymbolicLink != true else { throw Failure.file }
            if let size = info.fileSize, size > maxBytes { throw Failure.size }
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            var data = Data()
            while let chunk = try handle.read(upToCount: maxBytes - data.count + 1), !chunk.isEmpty {
                guard chunk.count <= maxBytes - data.count else { throw Failure.size }
                data.append(chunk)
            }
            guard !data.isEmpty else { throw Failure.empty }
            return data
        } catch let error as Failure { throw error }
        catch { throw Failure.file }
    }

    static func fetch() async throws -> Data {
        try await fetch(using: nil)
    }

    /// A protocol stub lets unit tests exercise the real HTTP delegate offline.
    static func fetch(using stub: URLProtocol.Type?) async throws -> Data {
        try Task.checkCancellation()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForResource = 8
        config.timeoutIntervalForRequest = 8
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.httpCookieAcceptPolicy = .never
        if let stub { config.protocolClasses = [stub] }

        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        request.httpShouldHandleCookies = false
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.setValue("no-store, no-cache", forHTTPHeaderField: "Cache-Control")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")

        let (stream, continuation) = AsyncThrowingStream<Data, Error>.makeStream()
        let delegate = Receiver(continuation)
        // A nil delegate queue creates a private serial operation queue for this session.
        let session = URLSession(configuration: config, delegate: delegate, delegateQueue: nil)
        defer { session.invalidateAndCancel() }
        session.dataTask(with: request).resume()
        for try await data in stream {
            try Task.checkCancellation()
            return data
        }
        try Task.checkCancellation()
        throw Failure.network
    }

    /// Mutable response state is confined to URLSession's serial delegate queue.
    private final class Receiver: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        private let result: AsyncThrowingStream<Data, Error>.Continuation
        private var buffer = Data()
        private var accepted = false
        private var finished = false

        init(_ result: AsyncThrowingStream<Data, Error>.Continuation) { self.result = result }

        private func reject(_ error: Failure) {
            guard !finished else { return }
            finished = true
            result.finish(throwing: error)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask,
                        willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest,
                        completionHandler: @escaping (URLRequest?) -> Void) {
            reject(.redirect)
            completionHandler(nil)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
                        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
            #if canImport(Darwin)
            if challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust {
                completionHandler(.performDefaultHandling, nil)
                return
            }
            #endif
            reject(.response)
            completionHandler(.cancelAuthenticationChallenge, nil)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
            guard !finished, !accepted, let http = response as? HTTPURLResponse, http.statusCode == 200,
                  http.url?.absoluteString == DisplayTransport.endpoint.absoluteString else {
                reject(.response)
                completionHandler(.cancel)
                return
            }
            let type = http.value(forHTTPHeaderField: "Content-Type")?
                .components(separatedBy: ";").first?.trimmingCharacters(in: .whitespacesAndNewlines)
            guard type?.lowercased() == "application/json" else {
                reject(.type)
                completionHandler(.cancel)
                return
            }
            guard http.expectedContentLength <= Int64(DisplayTransport.maxBytes) else {
                reject(.size)
                completionHandler(.cancel)
                return
            }
            accepted = true
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard !finished else { return }
            guard accepted, data.count <= DisplayTransport.maxBytes - buffer.count else {
                reject(accepted ? .size : .response)
                dataTask.cancel()
                return
            }
            buffer.append(data)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            guard !finished else { return }
            guard error == nil, accepted else { reject(.network); return }
            guard !buffer.isEmpty else { reject(.empty); return }
            finished = true
            result.yield(buffer)
            result.finish()
        }
    }
}
