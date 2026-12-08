import Foundation
#if canImport(UIKit)
import UIKit
#endif

public struct DeepLinkOptions: Sendable {
    public let apiBaseURL: URL
    public let publishableKey: String
    public let sdkVersion: String
    public let appVersion: String?
    public let customSchemes: Set<String>
    public let shouldUseClipboard: Bool

    public init(apiBaseURL: URL, publishableKey: String, sdkVersion: String = "0.1.0",
                appVersion: String? = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String,
                customSchemes: Set<String> = [], shouldUseClipboard: Bool = true) {
        self.apiBaseURL = apiBaseURL
        self.publishableKey = publishableKey
        self.sdkVersion = sdkVersion
        self.appVersion = appVersion
        self.customSchemes = Set(customSchemes.map { $0.lowercased() })
        self.shouldUseClipboard = shouldUseClipboard
    }
}

public actor DeepLinkClient {
    public static let sharedInstallationKey = "co.lemonsquared.deeplink.installation-id"

    private let options: DeepLinkOptions
    private let session: URLSession
    private let installationId: String
    private var startupTask: Task<Void, Never>?
    private var didReadClipboard = false
    private var cachedClipboardURL: String?
    private var didReceiveDirectLink = false
    private var lastIncomingURL: String?
    private var lastIncomingAt: Date?

    /// Called when an initial or deferred link has been resolved. Navigation remains the host app's responsibility.
    public var onLink: (@MainActor @Sendable (DeepLink) -> Void)?

    private let clipboardURLProvider: @Sendable () async -> String?

    public init(options: DeepLinkOptions, session: URLSession = .shared,
                userDefaults: UserDefaults = .standard,
                clipboardURLProvider: (@Sendable () async -> String?)? = nil) throws {
        guard options.apiBaseURL.scheme == "https" || options.apiBaseURL.scheme == "http",
              !options.publishableKey.isEmpty else {
            throw DeepLinkError.invalidConfiguration
        }
        self.options = options
        self.session = session
        self.clipboardURLProvider = clipboardURLProvider ?? { await Self.readClipboardURLFromPasteboard() }
        if let existing = userDefaults.string(forKey: Self.sharedInstallationKey),
           UUID(uuidString: existing) != nil {
            installationId = existing
        } else {
            let generated = UUID().uuidString.lowercased()
            userDefaults.set(generated, forKey: Self.sharedInstallationKey)
            installationId = generated
        }
    }

    /// Starts registration and deferred matching in the background; it never blocks app launch.
    public func setLinkHandler(_ handler: (@MainActor @Sendable (DeepLink) -> Void)?) {
        onLink = handler
    }

    /// Mark a launch URL as pending before deferred matching starts.
    /// Used by InitialLinkSession when a scene captures its connection options.
    public func markDirectLinkPending() {
        didReceiveDirectLink = true
    }

    public func start() {
        guard startupTask == nil else { return }
        startupTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.registerInstallation()
                _ = try await self.retryDeferredMatch()
            } catch {
                // Startup work is deliberately non-fatal. The host can call start() again
                // after its own retry policy or use the explicit methods below.
            }
            await self.clearStartupTask()
        }
    }

    public func handleIncomingURL(_ url: URL) async throws -> DeepLink? {
        let scheme = url.scheme?.lowercased() ?? ""
        guard scheme == "http" || scheme == "https" || options.customSchemes.contains(scheme) else {
            throw DeepLinkError.invalidConfiguration
        }
        let now = Date()
        if lastIncomingURL == url.absoluteString,
           let lastIncomingAt,
           now.timeIntervalSince(lastIncomingAt) < 1.5 {
            return nil
        }
        lastIncomingURL = url.absoluteString
        lastIncomingAt = now
        // A direct app/universal link always wins over an in-flight deferred match.
        didReceiveDirectLink = true

        let link: DeepLink?
        if scheme == "http" || scheme == "https" {
            link = try await resolve(url: url)
        } else if options.customSchemes.contains(scheme) {
            link = makeCustomSchemeLink(url)
        } else {
            throw DeepLinkError.invalidConfiguration
        }
        if let link { deliver(link) }
        return link
    }

    private func makeCustomSchemeLink(_ url: URL) -> DeepLink {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let grouped = Dictionary(grouping: items, by: \.name)
        let params = grouped.mapValues { values -> ParameterValue in
            let strings = values.compactMap(\.value)
            return strings.count == 1 ? .string(strings[0]) : .strings(strings)
        }
        return DeepLink(
            id: "scheme:\(url.scheme?.lowercased() ?? "custom")",
            url: url,
            pathname: url.path,
            params: params,
            matchType: "direct"
        )
    }

    public func resolve(url: URL) async throws -> DeepLink? {
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else {
            throw DeepLinkError.invalidConfiguration
        }
        let response: DataEnvelope<DeepLink> = try await request(
            path: "/resolve",
            body: ResolveRequest(url: url.absoluteString)
        )
        return response.data
    }

    public func registerInstallation() async throws {
        let body = InstallationRequest(
            installationId: installationId,
            platform: "ios",
            appVersion: options.appVersion,
            sdkVersion: options.sdkVersion,
            firstLaunch: true,
            locale: Locale.current.identifier,
            timezone: TimeZone.current.identifier
        )
        let _: DataEnvelope<RegistrationResult> = try await request(path: "/installations", body: body)
    }

    public func matchDeferredLink() async throws -> DeferredMatchOutcome {
        #if canImport(UIKit)
        let bounds = UIScreen.main.bounds
        let screen: ScreenSize? = ScreenSize(
            width: Int(bounds.width), height: Int(bounds.height), scale: bounds.scale
        )
        let osVersion = UIDevice.current.systemVersion
        let deviceModel = UIDevice.current.model
        #else
        let screen: ScreenSize? = nil
        let osVersion = ProcessInfo.processInfo.operatingSystemVersionString
        let deviceModel = "unknown"
        #endif
        let context = MatchContext(
            locale: Locale.current.identifier,
            timezone: TimeZone.current.identifier,
            osVersion: osVersion,
            userAgent: "ios",
            deviceModel: deviceModel,
            languages: Locale.preferredLanguages,
            screen: screen,
            clipboardUrl: options.shouldUseClipboard ? await readClipboardURL() : nil
        )
        let body = DeferredMatchRequest(
            installationId: installationId,
            platform: "ios",
            context: context
        )
        let response: DataEnvelope<DeferredMatchPayload> = try await request(path: "/deferred-match", body: body)
        switch response.data.status {
        case "matched":
            guard let link = response.data.link else { throw DeepLinkError.invalidResponse }
            return .matched(link)
        case "not_first_launch":
            return .notFirstLaunch
        case "processing":
            return .processing(retryAfterMilliseconds: response.data.retryAfterMs ?? 1_000)
        default:
            return .noMatch(reason: response.data.reason ?? "no_candidate")
        }
    }

    /// Uses an injectable provider so clipboard matching can be tested without a device.
    /// The provider must return only a validated HTTP(S) URL, never arbitrary clipboard text.
    private func readClipboardURL() async -> String? {
        if didReadClipboard { return cachedClipboardURL }
        didReadClipboard = true
        guard let candidate = await clipboardURLProvider(),
              let value = URL(string: candidate),
              ["http", "https"].contains(value.scheme?.lowercased() ?? ""),
              value.host != nil else { return nil }
        cachedClipboardURL = value.absoluteString
        return cachedClipboardURL
    }

    #if canImport(UIKit)
    @MainActor
    private static func readClipboardURLFromPasteboard() async -> String? {
        let pasteboard = UIPasteboard.general
        let pattern: Set<PartialKeyPath<UIPasteboard.DetectedValues>> = [\.probableWebURL]
        do {
            let detected = try await pasteboard.detectedPatterns(for: pattern)
            guard detected.contains(\.probableWebURL) else { return nil }
            let values = try await pasteboard.detectedValues(for: pattern)
            guard let value = URL(string: values.probableWebURL),
                  ["http", "https"].contains(value.scheme?.lowercased() ?? ""),
                  value.host != nil else { return nil }
            return value.absoluteString
        } catch { return nil }
    }
    #else
    private static func readClipboardURLFromPasteboard() async -> String? { nil }
    #endif

    public func track(name: String, properties: [String: JSONValue] = [:]) async throws {
        let body = EventRequest(
            eventId: UUID().uuidString.lowercased(),
            name: name,
            occurredAt: ISO8601DateFormatter().string(from: Date()),
            platform: "ios",
            sdkVersion: options.sdkVersion,
            installationId: installationId,
            properties: properties
        )
        let _: DataEnvelope<AcceptedResult> = try await request(path: "/events", body: body)
    }

    public func retryDeferredMatch(maxAttempts: Int = 3) async throws -> DeferredMatchOutcome {
        for attempt in 0..<max(1, maxAttempts) {
            let outcome = try await matchDeferredLink()
            if case .processing(let delay) = outcome, attempt < maxAttempts - 1 {
                try await Task.sleep(nanoseconds: UInt64(max(250, delay)) * 1_000_000)
                continue
            }
            if case .matched(let link) = outcome, !didReceiveDirectLink { deliver(link) }
            return outcome
        }
        return .noMatch(reason: "no_candidate")
    }

    private func deliver(_ link: DeepLink) {
        let handler = onLink
        Task { @MainActor in handler?(link) }
    }

    private func clearStartupTask() {
        startupTask = nil
    }

    private func request<Body: Encodable, Response: Decodable>(
        path: String, body: Body
    ) async throws -> Response {
        var url = options.apiBaseURL
        url.append(path: "v1")
        url.append(path: "sdk")
        url.append(path: path.trimmingCharacters(in: CharacterSet(charactersIn: "/")))
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(options.publishableKey, forHTTPHeaderField: "x-deeplink-key")
        request.timeoutInterval = 8
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw DeepLinkError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            let message = (try? JSONDecoder().decode(APIErrorEnvelope.self, from: data).error.message)
                ?? "Request failed"
            throw DeepLinkError.http(status: http.statusCode, message: message)
        }
        guard let decoded = try? JSONDecoder().decode(Response.self, from: data) else {
            throw DeepLinkError.invalidResponse
        }
        return decoded
    }
}

private struct DataEnvelope<T: Decodable>: Decodable { let data: T }
private struct APIErrorEnvelope: Decodable { let error: APIErrorBody }
private struct APIErrorBody: Decodable { let message: String }
private struct ResolveRequest: Encodable { let url: String }
private struct RegistrationResult: Decodable { let registered: Bool; let installationId: String }
private struct AcceptedResult: Decodable { let accepted: Bool }
private struct InstallationRequest: Encodable {
    let installationId: String; let platform: String; let appVersion: String?
    let sdkVersion: String; let firstLaunch: Bool; let locale: String; let timezone: String
}
private struct ScreenSize: Encodable { let width: Int; let height: Int; let scale: Double }
private struct MatchContext: Encodable {
    let locale: String
    let timezone: String
    let osVersion: String
    let userAgent: String
    let deviceModel: String
    let languages: [String]
    let screen: ScreenSize?
    let clipboardUrl: String?
}
private struct DeferredMatchRequest: Encodable {
    let installationId: String; let platform: String; let context: MatchContext?
}
private struct DeferredMatchPayload: Decodable {
    let status: String; let link: DeepLink?; let reason: String?; let retryAfterMs: Int?
}
private struct EventRequest: Encodable {
    let eventId: String; let name: String; let occurredAt: String; let platform: String
    let sdkVersion: String; let installationId: String; let properties: [String: JSONValue]
}
