import XCTest
@testable import LemonDeepLink

final class DeepLinkModelsTests: XCTestCase {
    func testDecodesResolvedLinkWithArrayQueryParameters() throws {
        let json = """
        {
          "id": "link_123",
          "url": "https://example.com/products?tag=a&tag=b",
          "pathname": "/products",
          "params": { "tag": ["a", "b"], "source": "email" },
          "metadata": { "tier": "gold", "priority": 2, "active": true },
          "matchType": "best_effort",
          "linkId": "link_123",
          "clickId": "click_456"
        }
        """.data(using: .utf8)!
        let link = try JSONDecoder().decode(DeepLink.self, from: json)
        XCTAssertEqual(link.id, "link_123")
        XCTAssertEqual(link.url.host, "example.com")
        XCTAssertEqual(link.pathname, "/products")
        XCTAssertEqual(link.params["source"], .string("email"))
        XCTAssertEqual(link.params["tag"], .strings(["a", "b"]))
        XCTAssertEqual(link.metadata["priority"], .number(2))
    }

    func testConfiguredCustomSchemeIsResolvedLocally() async throws {
        let defaults = UserDefaults(suiteName: UUID().uuidString)!
        let options = DeepLinkOptions(
            apiBaseURL: URL(string: "https://api.example.com")!,
            publishableKey: "test_key",
            customSchemes: ["myapp"]
        )
        let client = try DeepLinkClient(options: options, userDefaults: defaults)
        let link = try await client.handleIncomingURL(URL(string: "myapp://product/42?id=1&id=2")!)

        XCTAssertEqual(link?.id, "scheme:myapp")
        XCTAssertEqual(link?.pathname, "/42")
        XCTAssertEqual(link?.params["id"], .strings(["1", "2"]))
        XCTAssertEqual(link?.matchType, "direct")
    }

    func testClipboardMatchingIsEnabledByDefaultAndCanBeDisabled() {
        let baseURL = URL(string: "https://api.example.com")!
        let defaultOptions = DeepLinkOptions(apiBaseURL: baseURL, publishableKey: "test_key")
        let disabledOptions = DeepLinkOptions(apiBaseURL: baseURL, publishableKey: "test_key", shouldUseClipboard: false)
        XCTAssertTrue(defaultOptions.shouldUseClipboard)
        XCTAssertFalse(disabledOptions.shouldUseClipboard)
    }

    func testDeferredOutcomesAreEquatable() {
        XCTAssertEqual(DeferredMatchOutcome.notFirstLaunch, .notFirstLaunch)
        XCTAssertEqual(DeferredMatchOutcome.processing(retryAfterMilliseconds: 500),
                       .processing(retryAfterMilliseconds: 500))
    }
}
