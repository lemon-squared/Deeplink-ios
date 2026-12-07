# Lemon DeepLink iOS SDK

Native Swift SDK for Lemon DeepLink.

## Responsibilities

- Universal Link handling and link delivery to the host application
- Installation registration and lifecycle events
- Initial-link retrieval and live link listeners
- Privacy-respecting, best-effort deferred-link matching

## Platform behaviour

iOS does not provide a general-purpose deterministic install referrer. Deferred matching is therefore best-effort. The SDK must not rely on device fingerprinting, private APIs or forced clipboard access.

The SDK returns typed resolved-link data to the host application. It does not impose a navigation framework or decide how the host app routes users.

Configuration and link resolution must not block normal application startup. Network failures, timeouts and no-match outcomes are non-fatal.

## Compatibility

The SDK communicates with the versioned Lemon DeepLink API. Server-side matching behaviour can evolve without requiring an SDK release, provided the public contract remains compatible.

## Status

Initial repository setup; implementation pending.
