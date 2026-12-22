import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import XCTest
@testable import NAUS

/// Each test injects its own protocol. No shared handlers and no requests to a live site.
private class DisplayStub: URLProtocol, @unchecked Sendable {
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    var address: String { "https://naus.studio/app-config/v1/demo.json" }
    var status: Int { 200 }
    var headers: [String: String] { ["Content-Type": "application/json; charset=utf-8"] }
    var parts: [Data] { [Data("{".utf8), Data("}".utf8)] }
    override func startLoading() {
        XCTAssertEqual(request.url?.absoluteString, "https://naus.studio/app-config/v1/demo.json")
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertNil(request.httpBody)
        XCTAssertNil(request.value(forHTTPHeaderField: "Cookie"))
        XCTAssertNil(request.value(forHTTPHeaderField: "Authorization"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Cache-Control"), "no-store, no-cache")
        XCTAssertEqual(request.timeoutInterval, 8)
        let response = HTTPURLResponse(url: URL(string: address)!, statusCode: status,
                                       httpVersion: "HTTP/1.1", headerFields: headers)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        for piece in parts { client?.urlProtocol(self, didLoad: piece) }
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private final class ForeignStub: DisplayStub, @unchecked Sendable {
    override var address: String { "https://example.invalid/app-config/v1/demo.json" }
}

private final class WrongPathStub: DisplayStub, @unchecked Sendable {
    override var address: String { "https://naus.studio/other.json" }
}

private final class InsecureStub: DisplayStub, @unchecked Sendable {
    override var address: String { "http://naus.studio/app-config/v1/demo.json" }
}

private final class RedirectStub: DisplayStub, @unchecked Sendable {
    override var status: Int { 302 }
    override var headers: [String: String] { ["Content-Type": "application/json", "Location": "/other.json"] }
}

private final class MissingStub: DisplayStub, @unchecked Sendable {
    override var status: Int { 404 }
}

private final class PageStub: DisplayStub, @unchecked Sendable {
    override var headers: [String: String] { ["Content-Type": "text/html"] }
}

private final class EmptyStub: DisplayStub, @unchecked Sendable {
    override var parts: [Data] { [] }
}

private final class TooLargeStub: DisplayStub, @unchecked Sendable {
    override var parts: [Data] { [Data(repeating: 32, count: 32768), Data([32])] }
}

private final class BoundaryStub: DisplayStub, @unchecked Sendable {
    override var parts: [Data] { [Data("{}".utf8), Data(repeating: 32, count: 32766)] }
}

private final class AdvertisedTooLargeStub: DisplayStub, @unchecked Sendable {
    override var headers: [String: String] { ["Content-Type": "application/json", "Content-Length": "32769"] }
}

private final class OfflineStub: DisplayStub, @unchecked Sendable {
    override func startLoading() {
        client?.urlProtocol(self, didFailWithError: URLError(.notConnectedToInternet))
    }
}

final class DisplayTransportTests: XCTestCase {
    private func rejects(_ source: URLProtocol.Type, line: UInt = #line) async {
        do {
            _ = try await DisplayTransport.fetch(using: source)
            XCTFail("Expected rejection of \(source)", line: line)
        } catch {
            XCTAssertNotNil((error as? LocalizedError)?.errorDescription, line: line)
        }
    }

    func testManualFetchJoinsJSONChunksAndAcceptsBoundary() async throws {
        let bytes = try await DisplayTransport.fetch(using: DisplayStub.self)
        XCTAssertEqual(bytes, Data("{}".utf8))
        let maximum = try await DisplayTransport.fetch(using: BoundaryStub.self)
        XCTAssertEqual(maximum.count, 32768)
    }

    func testManualFetchRejectsOtherLocationsAndRedirectStatus() async {
        await rejects(InsecureStub.self)
        await rejects(ForeignStub.self)
        await rejects(WrongPathStub.self)
        await rejects(RedirectStub.self)
    }

    func testManualFetchRejectsInvalidResponsesAndOfflineErrors() async {
        await rejects(MissingStub.self)
        await rejects(PageStub.self)
        await rejects(EmptyStub.self)
        await rejects(OfflineStub.self)
    }

    func testManualFetchLimitsAnnouncedAndChunkedPayloads() async {
        await rejects(AdvertisedTooLargeStub.self)
        await rejects(TooLargeStub.self)
    }

    func testLocalConfigRestrictsSizeTypeAndLocation() throws {
        let manager = FileManager.default
        let folder = manager.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: folder) }
        let file = folder.appendingPathComponent("settings.json")
        let boundary = Data(repeating: 32, count: 32768)
        try boundary.write(to: file)
        XCTAssertEqual(try DisplayTransport.readFile(file), boundary)
        let link = folder.appendingPathComponent("link.json")
        try manager.createSymbolicLink(at: link, withDestinationURL: file)
        XCTAssertThrowsError(try DisplayTransport.readFile(link))
        let other = folder.appendingPathComponent("settings.txt")
        try Data("{}".utf8).write(to: other)
        XCTAssertThrowsError(try DisplayTransport.readFile(other))
        XCTAssertThrowsError(try DisplayTransport.readFile(DisplayTransport.endpoint))
        try Data().write(to: file)
        XCTAssertThrowsError(try DisplayTransport.readFile(file))
        try (boundary + Data([32])).write(to: file)
        XCTAssertThrowsError(try DisplayTransport.readFile(file))
    }
}
