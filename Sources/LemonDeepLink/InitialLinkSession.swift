import Foundation

/// Coordinates cold-start and runtime URL delivery without taking ownership of app navigation.
///
/// Capture launch URLs from AppDelegate/SceneDelegate before resolving the initial link.
/// Runtime URL callbacks should use `handle(_:)`. If a direct URL arrives while deferred
/// matching is in flight, the direct URL takes precedence.
public actor InitialLinkSession {
    private let client: DeepLinkClient
    private var pendingURL: URL?
    private var resolvedDirectLink: DeepLink?
    private var didReceiveDirectURL = false

    public init(client: DeepLinkClient) {
        self.client = client
    }

    /// Store a URL received in launch options or UIScene.ConnectionOptions.
    /// Call this before `resolveInitialLink()`.
    public func capture(_ url: URL) async {
        pendingURL = url
        didReceiveDirectURL = true
        await client.markDirectLinkPending()
    }

    /// Handle a URL delivered after launch (AppDelegate, SceneDelegate or SwiftUI onOpenURL).
    @discardableResult
    public func handle(_ url: URL) async throws -> DeepLink? {
        pendingURL = url
        didReceiveDirectURL = true
        let link = try await client.handleIncomingURL(url)
        if let link { resolvedDirectLink = link }
        return link
    }

    /// Resolves a cold-start URL first, otherwise attempts deferred matching.
    /// A direct URL received during the deferred request wins over its result.
    @discardableResult
    public func resolveInitialLink() async throws -> DeepLink? {
        if let pendingURL {
            let link = try await client.handleIncomingURL(pendingURL)
            if let link { resolvedDirectLink = link }
            return resolvedDirectLink ?? link
        }

        didReceiveDirectURL = false
        let outcome = try await client.retryDeferredMatch()
        if didReceiveDirectURL {
            if let resolvedDirectLink { return resolvedDirectLink }
            if let pendingURL {
                let link = try await client.handleIncomingURL(pendingURL)
                if let link { resolvedDirectLink = link }
                return resolvedDirectLink ?? link
            }
            return nil
        }

        if case .matched(let link) = outcome {
            return link
        }
        return nil
    }
}

#if canImport(UIKit)
import UIKit

public extension InitialLinkSession {
    /// Capture a custom-scheme or Universal Link URL supplied during scene launch.
    func capture(_ context: UIOpenURLContext) async {
        await capture(context.url)
    }

    /// Handle a custom-scheme or Universal Link URL delivered to an active scene.
    @discardableResult
    func handle(_ context: UIOpenURLContext) async throws -> DeepLink? {
        try await handle(context.url)
    }

    /// Capture Universal Link activity supplied during scene or application launch.
    func capture(_ userActivity: NSUserActivity) async {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb,
              let url = userActivity.webpageURL else { return }
        await capture(url)
    }

    /// Handle a Universal Link activity delivered after launch.
    @discardableResult
    func handle(_ userActivity: NSUserActivity) async throws -> DeepLink? {
        guard userActivity.activityType == NSUserActivityTypeBrowsingWeb,
              let url = userActivity.webpageURL else { return nil }
        return try await handle(url)
    }
}
#endif
