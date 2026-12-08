import Foundation
import XCTest
@testable import LemonDeepLink

final class InitialLinkSessionTests: XCTestCase {
    func testCapturedColdStartCustomSchemeResolvesAsInitialLink() async throws {
        let client = try makeClient()
        let lifecycle = InitialLinkSession(client: client)
        await lifecycle.capture(URL(string: "myapp://product/42?ref=email")!)

        let link = try await lifecycle.resolveInitialLink()

        XCTAssertEqual(link?.id, "scheme:myapp")
        XCTAssertEqual(link?.pathname, "/42")
        XCTAssertEqual(link?.params["ref"], .string("email"))
    }

    func testCapturedDirectURLWinsWhileDeferredMatchIsInFlight() async throws {
        let requestStarted = expectation(description: "deferred request started")
        let directDelivery = expectation(description: "direct URL delivered")
        let deferredDelivery = expectation(description: "deferred result suppressed")
        deferredDelivery.isInverted = true

        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DelayedMatchURLProtocol.self]
        let session = URLSession(configuration: configuration)
        DelayedMatchURLProtocol.onStart = { requestStarted.fulfill() }

        let client = try DeepLinkClient(
            options: DeepLinkOptions(
                apiBaseURL: URL(string: "https://api.example.com")!,
                publishableKey: "test_key",
                customSchemes: ["myapp"]
            ),
            session: session,
            userDefaults: UserDefaults(suiteName: UUID().uuidString)!
        )
        await client.setLinkHandler { link in
            if link.id == "scheme:myapp" { directDelivery.fulfill() }
            if link.id == "deferred" { deferredDelivery.fulfill() }
        }
        let lifecycle = InitialLinkSession(client: client)

        let resolving = Task { try await lifecycle.resolveInitialLink() }
        await fulfillment(of: [requestStarted], timeout: 1)
        await lifecycle.capture(URL(string: "myapp://product/42")!)

        let initialLink = try await resolving.value
        XCTAssertEqual(initialLink?.id, "scheme:myapp")
        await fulfillment(of: [directDelivery], timeout: 1)
        await fulfillment(of: [deferredDelivery], timeout: 0.3)
    }

    func testRuntimeURLIsHandledAndReturned() async throws {
        let client = try makeClient()
        let lifecycle = InitialLinkSession(client: client)

        let link = try await lifecycle.handle(URL(string: "myapp://offers/summer")!)

        XCTAssertEqual(link?.id, "scheme:myapp")
        XCTAssertEqual(link?.pathname, "/summer")
    }

    private func makeClient() throws -> DeepLinkClient {
        try DeepLinkClient(
            options: DeepLinkOptions(
                apiBaseURL: URL(string: "https://api.example.com")!,
                publishableKey: "test_key",
                customSchemes: ["myapp"]
            ),
            userDefaults: UserDefaults(suiteName: UUID().uuidString)!
        )
    }
}


private final class DelayedMatchURLProtocol: URLProtocol {
    static var onStart: (() -> Void)?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.onStart?()
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.25) {
            guard let url = self.request.url,
                  let response = HTTPURLResponse(
                    url: url,
                    statusCode: 200,
                    httpVersion: "HTTP/1.1",
                    headerFields: ["Content-Type": "application/json"]
                  ) else {
                self.client?.urlProtocol(self, didFailWithError: URLError(.badServerResponse))
                return
            }
            let data = Data(#"{"data":{"status":"matched","link":{"id":"deferred","url":"https://shop.example/deferred","pathname":"/deferred","params":{},"metadata":{},"matchType":"best_effort"}}}"#.utf8)
            self.client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            self.client?.urlProtocol(self, didLoad: data)
            self.client?.urlProtocolDidFinishLoading(self)
        }
    }

    override func stopLoading() {}
}
