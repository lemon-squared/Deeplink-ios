# Lemon DeepLink iOS SDK

Native Swift SDK for Lemon DeepLink, distributed as a Swift Package.

## Requirements

- iOS 15+
- Swift 5.9+
- Xcode 15+

## Installation

Add this repository in Xcode under **File → Add Package Dependencies**, then select the `LemonDeepLink` library product.

## Setup

```swift
import LemonDeepLink

let deepLinkClient = try DeepLinkClient(
    options: DeepLinkOptions(
        apiBaseURL: URL(string: "https://api.example.com")!,
        publishableKey: "YOUR_PUBLISHABLE_KEY",
        customSchemes: ["myapp"],
        shouldUseClipboard: true
    )
)

Task {
    await deepLinkClient.setLinkHandler { link in
        // The host app owns navigation.
        print("Open: \(link.url)")
    }
    await deepLinkClient.start()
}
```

Use `InitialLinkSession` to coordinate cold-start and runtime URL delivery without racing deferred matching:

```swift
let linkSession = InitialLinkSession(client: deepLinkClient)

// AppDelegate / SceneDelegate launch:
if let url = launchURL {
    await linkSession.capture(url)
}
let initialLink = try await linkSession.resolveInitialLink()
// Route initialLink in your app if you prefer return-value routing.

// Runtime URL callback:
let link = try await linkSession.handle(url)
```

For a SceneDelegate, capture `connectionOptions.urlContexts.first` and/or the
`NSUserActivity` browsing-web activity before calling `resolveInitialLink()`.
For SwiftUI, forward `.onOpenURL` URLs to `linkSession.handle(_:) `. For
AppDelegate Universal Links, forward `NSUserActivity` to the session. Direct
URLs take precedence if one arrives while deferred matching is in flight.

The SDK resolves HTTP(S) links through the API and parses only explicitly configured custom schemes locally. It invokes `onLink`; it never navigates on behalf of the host app.

Available async operations:

- `registerInstallation()`
- `resolve(url:)`
- `matchDeferredLink()`
- `retryDeferredMatch(maxAttempts:)`
- `track(name:properties:)`

## Responsibilities

- Universal Link resolution and typed link delivery
- Installation registration with a stable, random installation UUID
- Weighted, best-effort deferred-link matching using IP equality, device/OS signals, screen size/scale, locale/language/timezone and an optional clipboard URL signal
- First-party SDK event ingestion
- Bounded network requests and retry handling for in-progress matching

## Platform behaviour and privacy

iOS does not provide a general-purpose deterministic install referrer, so matching combines short-lived server-derived IP equality with device-family, OS version, screen size/scale, locale/language and timezone signals. The SDK also supports clipboard-assisted matching, enabled by default (`shouldUseClipboard: true`). It first asks iOS to detect whether the pasteboard contains a probable web URL; only then does it read the URL, validate that it is HTTP(S), and send that URL for matching. Arbitrary copied text is never transmitted.\n\nThe iOS redirect page offers a **Copy link & continue** action. Users can continue without copying. If a URL was copied, reading it on first app launch may display the system paste-permission prompt; users can decline, in which case probabilistic matching continues without the clipboard signal. Set `shouldUseClipboard: false` to disable clipboard access.\n\nIP addresses are obtained by the API/redirect servers, converted to keyed HMAC digests, and stored in a separate matching-signal collection that expires with the 30-minute matching window. Raw IP addresses are not persisted by the matching pipeline. Configure the same `DEEPLINK_MATCHING_HMAC_SECRET` (at least 32 characters) in both API and redirect services. Do not expose either service directly behind a proxy that rewrites client addresses unless the deployment is configured to preserve a consistent, trusted client IP.

Startup registration and matching run asynchronously and do not block application launch. Network failures and no-match outcomes are non-fatal. The host app remains responsible for navigation and can explicitly retry deferred matching.

## Development

Run the test suite with `swift test`.

## Status

Native Swift client foundation implemented. The SDK API evolves with the versioned Lemon DeepLink API while preserving backward-compatible contracts.
