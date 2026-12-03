import Foundation

public struct SubscriptionUser: Codable, Equatable, Sendable {
    public let id: String
    public let email: String?
}

public struct Entitlement: Codable, Equatable, Sendable {
    public enum Source: String, Codable, Sendable { case polar, appstore }
    public enum Plan: String, Codable, Sendable { case monthly, yearly }

    public let active: Bool
    public let source: Source?
    public let plan: Plan?
    public let status: String?
    public let periodEnd: Date?
    public let willRenew: Bool

    public static let none = Entitlement(
        active: false, source: nil, plan: nil, status: nil, periodEnd: nil, willRenew: false)

    enum CodingKeys: String, CodingKey {
        case active, source, plan, status
        case periodEnd = "period_end"
        case willRenew = "will_renew"
    }
}

struct MeResponse: Codable, Sendable {
    let user: SubscriptionUser
    let entitlement: Entitlement
}

struct TokenResponse: Codable, Sendable {
    let token: String
}

struct ErrorResponse: Codable, Sendable {
    let error: String
    let message: String?
}

public enum SubscriptionError: LocalizedError, Equatable {
    case signedOut
    case cancelled
    case server(code: String, message: String?)
    case invalidResponse

    public var errorDescription: String? {
        switch self {
        case .signedOut: "You're signed out."
        case .cancelled: "Sign-in was cancelled."
        case .server(_, let message): message ?? "Something went wrong. Try again."
        case .invalidResponse: "The subscription service sent an unexpected response."
        }
    }
}

/// The last account state the server confirmed, kept so apps keep working offline.
struct CachedState: Codable, Equatable {
    var user: SubscriptionUser
    var entitlement: Entitlement
    var verifiedAt: Date

    /// Access lasts while the subscription does, and for `offlineGrace` after the last check,
    /// whichever comes first — so a lapsed subscription can't be kept alive by going offline.
    func isSubscribed(now: Date, offlineGrace: TimeInterval) -> Bool {
        guard entitlement.active else { return false }
        if now.timeIntervalSince(verifiedAt) > offlineGrace { return false }
        if let end = entitlement.periodEnd, now > end.addingTimeInterval(3 * 86_400) { return false }
        return true
    }
}

extension JSONEncoder {
    /// Writes dates the way the server sends them, so `JSONDecoder.subscription` reads the cache back.
    static let subscription: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom { date, encoder in
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            var container = encoder.singleValueContainer()
            try container.encode(formatter.string(from: date))
        }
        return encoder
    }()
}

extension JSONDecoder {
    static let subscription: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            // Caches written before ISO dates stored seconds since 2001.
            if let seconds = try? container.decode(Double.self) { return Date(timeIntervalSinceReferenceDate: seconds) }
            let string = try container.decode(String.self)
            let formatter = ISO8601DateFormatter()
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = formatter.date(from: string) { return date }
            formatter.formatOptions = [.withInternetDateTime]
            if let date = formatter.date(from: string) { return date }
            throw DecodingError.dataCorrupted(
                .init(codingPath: decoder.codingPath, debugDescription: "Bad date \(string)"))
        }
        return decoder
    }()
}
