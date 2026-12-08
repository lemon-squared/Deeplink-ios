import Foundation
import XCTest
@testable import LemonDeepLink

final class DeepLinkClientTransportTests: XCTestCase {
    override func tearDown() {
        StubURLProtocol.handler = nil
        StubURLProtocol.lastRequestBody = nil
        super.tearDown()
    }

    func testDeferredMatchUsesInjectedClipboardURLAndMockTransport() async throws {
        let expectedURL = "https://shop.example/products/42?utm_source=share"
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        StubURLProtocol.handler = { request in
            StubURLProtocol.lastRequestBody = StubURLProtocol.body(from: request)
            return Data(#"{"data":{"status":"no_match","reason":"no_candidate"}}"#.utf8)
        }

        let client = try DeepLinkClient(
            options: DeepLinkOptions(
                apiBaseURL: URL(string: "https://api.example.com")!,
                publishableKey: "test_key"
            ),
            session: session,
            userDefaults: defaults,
            clipboardURLProvider: { expectedURL }
        )

        let outcome = try await client.matchDeferredLink()
        XCTAssertEqual(outcome, .noMatch(reason: "no_candidate"))

        let body = try XCTUnwrap(StubURLProtocol.lastRequestBody)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let context = try XCTUnwrap(object["context"] as? [String: Any])
        XCTAssertEqual(context["clipboardUrl"] as? String, expectedURL)
    }


    func testDirectLinkWinsOverDeferredMatchResult() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        StubURLProtocol.handler = { _ in
            Data(#"{"data":{"status":"matched","link":{"id":"deferred","url":"https://shop.example/deferred","pathname":"/deferred","matchType":"best_effort"}}}"#.utf8)
        }

        let directDelivery = expectation(description: "direct link delivered")
        let deferredDelivery = expectation(description: "deferred link must not override direct link")
        deferredDelivery.isInverted = true
        let client = try DeepLinkClient(
            options: DeepLinkOptions(
                apiBaseURL: URL(string: "https://api.example.com")!,
                publishableKey: "test_key",
                customSchemes: ["myapp"]
            ),
            session: session,
            userDefaults: defaults,
            clipboardURLProvider: { nil }
        )
        await client.setLinkHandler { link in
            if link.id == "scheme:myapp" { directDelivery.fulfill() }
            if link.id == "deferred" { deferredDelivery.fulfill() }
        }

        _ = try await client.handleIncomingURL(URL(string: "myapp://product/42")!)
        let outcome = try await client.retryDeferredMatch()
        if case .matched = outcome {} else { XCTFail("Expected the API's matched result") }

        await fulfillment(of: [directDelivery], timeout: 1)
        await fulfillment(of: [deferredDelivery], timeout: 0.25)
    }

    func testInvalidClipboardCandidateIsNotSent() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        let session = URLSession(configuration: configuration)
        StubURLProtocol.handler = { request in
            StubURLProtocol.lastRequestBody = request.httpBody
            return Data(#"{"data":{"status":"no_match","reason":"no_candidate"}}"#.utf8)
        }

        let client = try DeepLinkClient(
            options: DeepLinkOptions(
                apiBaseURL: URL(string: "https://api.example.com")!,
                publishableKey: "test_key"
            ),
            session: session,
            userDefaults: defaults,
            clipboardURLProvider: { "javascript:alert(1)" }
        )

        _ = try await client.matchDeferredLink()
        let body = try XCTUnwrap(StubURLProtocol.lastRequestBody)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: body) as? [String: Any])
        let context = try XCTUnwrap(object["context"] as? [String: Any])
        XCTAssertNil(context["clipboardUrl"])
    }
}

private final class StubURLProtocol: URLProtocol {
    static var handler: ((URLRequest) -> Data)?
    static var lastRequestBody: Data?

    static func body(from request: URLRequest) -> Data? {
        if let body = request.httpBody { return body }
        guard let stream = request.httpBodyStream else { return nil }
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 4_096)
        while stream.hasBytesAvailable {
            let count = stream.read(&buffer, maxLength: buffer.count)
            if count <= 0 { break }
            data.append(contentsOf: buffer.prefix(count))
        }
        return data
    }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        guard let handler = Self.handler,
              let url = request.url,
              let response = HTTPURLResponse(
                url: url,
                statusCode: 200,
                httpVersion: "HTTP/1.1",
                headerFields: ["Content-Type": "application/json"]
              ) else {
            client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
            return
        }
        let data = handler(request)
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: data)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}
