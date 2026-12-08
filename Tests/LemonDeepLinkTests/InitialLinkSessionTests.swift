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
