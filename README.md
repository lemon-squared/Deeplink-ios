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
        customSchemes: ["myapp"]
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

Call `handleIncomingURL(_:)` from your Universal Link / URL handling integration. The SDK resolves HTTP(S) links through the API and parses only explicitly configured custom schemes locally. It invokes `onLink`; it never navigates on behalf of the host app.

Available async operations:

- `registerInstallation()`
- `resolve(url:)`
- `matchDeferredLink()`
- `retryDeferredMatch(maxAttempts:)`
- `track(name:properties:)`

## Responsibilities

- Universal Link resolution and typed link delivery
- Installation registration with a stable, random installation UUID
- Privacy-respecting, best-effort deferred-link matching
- First-party SDK event ingestion
- Bounded network requests and retry handling for in-progress matching

## Platform behaviour and privacy

iOS does not provide a general-purpose deterministic install referrer. Deferred matching is therefore best-effort. The SDK sends only coarse locale, timezone, OS version and screen dimensions for matching. It does not use IP-based matching, device fingerprinting, private APIs, advertising IDs or forced clipboard access.

Startup registration and matching run asynchronously and do not block application launch. Network failures and no-match outcomes are non-fatal. The host app remains responsible for navigation and can explicitly retry deferred matching.

## Development

Run the test suite with `swift test`.

## Status

Native Swift client foundation implemented. The SDK API evolves with the versioned Lemon DeepLink API while preserving backward-compatible contracts.
