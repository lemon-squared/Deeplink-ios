import Foundation

public struct DeepLink: Codable, Sendable, Equatable {
    public let id: String
    public let url: URL
    public let pathname: String
    public let params: [String: ParameterValue]
    public let metadata: [String: JSONValue]
    public let campaign: Campaign?
    public let matchType: String
    public let linkId: String?
    public let clickId: String?

    enum CodingKeys: String, CodingKey {
        case id, url, pathname, params, metadata, campaign, matchType, linkId, clickId
    }

    public init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(String.self, forKey: .id)
        url = try values.decode(URL.self, forKey: .url)
        pathname = try values.decode(String.self, forKey: .pathname)
        params = try values.decodeIfPresent([String: ParameterValue].self, forKey: .params) ?? [:]
        metadata = try values.decodeIfPresent([String: JSONValue].self, forKey: .metadata) ?? [:]
        campaign = try values.decodeIfPresent(Campaign.self, forKey: .campaign)
        matchType = try values.decode(String.self, forKey: .matchType)
        linkId = try values.decodeIfPresent(String.self, forKey: .linkId)
        clickId = try values.decodeIfPresent(String.self, forKey: .clickId)
    }

    public init(id: String, url: URL, pathname: String, params: [String: ParameterValue] = [:],
                metadata: [String: JSONValue] = [:], campaign: Campaign? = nil,
                matchType: String, linkId: String? = nil, clickId: String? = nil) {
        self.id = id
        self.url = url
        self.pathname = pathname
        self.params = params
        self.metadata = metadata
        self.campaign = campaign
        self.matchType = matchType
        self.linkId = linkId
        self.clickId = clickId
    }
}

public enum ParameterValue: Codable, Sendable, Equatable {
    case string(String)
    case strings([String])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(String.self) {
            self = .string(value)
        } else {
            self = .strings(try container.decode([String].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .strings(let values): try container.encode(values)
        }
    }
}

public enum JSONValue: Codable, Sendable, Equatable {
    case string(String)
    case number(Double)
    case bool(Bool)
    case object([String: JSONValue])
    case array([JSONValue])
    case null

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() { self = .null }
        else if let value = try? container.decode(Bool.self) { self = .bool(value) }
        else if let value = try? container.decode(Double.self) { self = .number(value) }
        else if let value = try? container.decode(String.self) { self = .string(value) }
        else if let value = try? container.decode([String: JSONValue].self) { self = .object(value) }
        else { self = .array(try container.decode([JSONValue].self)) }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .string(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .bool(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .null: try container.encodeNil()
        }
    }
}

public struct Campaign: Codable, Sendable, Equatable {
    public let source: String?
    public let medium: String?
    public let name: String?
    public let term: String?
    public let content: String?
}

public enum DeferredMatchOutcome: Sendable, Equatable {
    case matched(DeepLink)
    case noMatch(reason: String)
    case notFirstLaunch
    case processing(retryAfterMilliseconds: Int)
}

public enum DeepLinkError: Error, LocalizedError, Sendable {
    case invalidConfiguration
    case invalidResponse
    case http(status: Int, message: String)

    public var errorDescription: String? {
        switch self {
        case .invalidConfiguration: return "The Lemon DeepLink configuration is invalid."
        case .invalidResponse: return "The Lemon DeepLink API returned an invalid response."
        case .http(let status, let message): return "Lemon DeepLink API error (\(status)): \(message)"
        }
    }
}
