import AuthenticationServices
import Foundation
import Observation
#if os(macOS)
import AppKit
#else
import UIKit
#endif

/// One account and one subscription across every hugocxl.com app.
///
/// ```swift
/// let subscription = HugoSubscription(configuration: .init(callbackScheme: "com.hugocxl.filmatte"))
/// try await subscription.signInWithWeb()   // Mac apps
/// subscription.isSubscribed                // gate paid features
/// ```
@MainActor
@Observable
public final class HugoSubscription {
    public struct Configuration: Sendable {
        public var apiBase: URL
        /// Opened for subscribing and billing outside the App Store.
        public var subscriptionPage: URL
        /// URL scheme registered by the app; the server must list `<scheme>://subscription`.
        public var callbackScheme: String
        /// How long the last confirmed subscription keeps working without reaching the server.
        public var offlineGrace: TimeInterval
        /// Separates the stored session of each app (and of dev builds).
        public var storageKey: String

        public init(
            apiBase: URL = URL(string: "https://api.hugocxl.com")!,
            subscriptionPage: URL = URL(string: "https://hugocxl.com/subscription")!,
            callbackScheme: String,
            offlineGrace: TimeInterval = 14 * 86_400,
            storageKey: String? = nil
        ) {
            self.apiBase = apiBase
            self.subscriptionPage = subscriptionPage
            self.callbackScheme = callbackScheme
            self.offlineGrace = offlineGrace
            self.storageKey = storageKey ?? "\(Bundle.main.bundleIdentifier ?? "app").hugo-subscription"
        }
    }

    public let configuration: Configuration
    public private(set) var user: SubscriptionUser?
    public private(set) var entitlement: Entitlement = .none
    public private(set) var isRefreshing = false
    public private(set) var lastError: SubscriptionError?

    private var verifiedAt: Date?
    /// Bumped whenever a session is stored, so a check that started earlier never clears a newer sign-in.
    private var sessionGeneration = 0
    let keychain: Keychain
    private let session: URLSession
    private let defaults: UserDefaults

    public init(configuration: Configuration, session: URLSession = .shared, defaults: UserDefaults = .standard) {
        self.configuration = configuration
        self.keychain = Keychain(service: configuration.storageKey)
        self.session = session
        self.defaults = defaults
        // The cache and the keychain token are written and cleared together, so the cache alone
        // says who is signed in. Reading the keychain here would block the main thread at launch.
        if let data = defaults.data(forKey: cacheKey),
           let cached = try? JSONDecoder.subscription.decode(CachedState.self, from: data)
        {
            user = cached.user
            entitlement = cached.entitlement
            verifiedAt = cached.verifiedAt
        }
    }

    public var isSignedIn: Bool { user != nil }

    /// Whether paid features should be unlocked right now, including offline.
    public var isSubscribed: Bool {
        guard let user, let verifiedAt else { return false }
        return CachedState(user: user, entitlement: entitlement, verifiedAt: verifiedAt)
            .isSubscribed(now: .now, offlineGrace: configuration.offlineGrace)
    }

    /// Where to manage the subscription: the App Store for App Store purchases, the website otherwise.
    public var manageURL: URL {
        entitlement.source == .appstore
            ? URL(string: "https://apps.apple.com/account/subscriptions")!
            : configuration.subscriptionPage
    }

    // MARK: Sign in

    /// Sign in with Apple through the browser sheet. Works in any app, no entitlement needed.
    public func signInWithWeb() async throws {
        let verifier = PKCE.verifier()
        var components = URLComponents(
            url: configuration.apiBase.appending(path: "v1/auth/apple/start"), resolvingAgainstBaseURL: false)!
        components.queryItems = [
            .init(name: "client", value: "app"),
            .init(name: "redirect_uri", value: "\(configuration.callbackScheme)://subscription"),
            .init(name: "code_challenge", value: PKCE.challenge(for: verifier)),
            .init(name: "code_challenge_method", value: "S256"),
        ]
        let callback = try await WebAuthentication.start(url: components.url!, scheme: configuration.callbackScheme)
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let error = items.first(where: { $0.name == "error" })?.value {
            throw error == "user_cancelled_authorize" ? SubscriptionError.cancelled : SubscriptionError.server(code: error, message: nil)
        }
        guard let code = items.first(where: { $0.name == "code" })?.value else { throw SubscriptionError.invalidResponse }
        let token: TokenResponse = try await send(
            "POST", "v1/auth/token", body: ["code": code, "code_verifier": verifier], authorized: false)
        store(token.token)
        try await refresh()
    }

    /// A fresh nonce for a native Sign in with Apple request. Put `hashed` in
    /// `ASAuthorizationAppleIDRequest.nonce` and pass `raw` to `signIn(identityToken:nonce:)`.
    public nonisolated static func makeNonce() -> (raw: String, hashed: String) {
        let raw = PKCE.verifier()
        return (raw, PKCE.sha256Hex(raw))
    }

    /// Finishes a native Sign in with Apple (SignInWithAppleButton) on iOS.
    public func signIn(identityToken: Data, nonce: String) async throws {
        guard let token = String(data: identityToken, encoding: .utf8) else { throw SubscriptionError.invalidResponse }
        let response: TokenResponse = try await send(
            "POST", "v1/auth/apple/native", body: ["identity_token": token, "nonce": nonce], authorized: false)
        store(response.token)
        try await refresh()
    }

    public func signOut() async {
        _ = try? await send("POST", "v1/auth/signout", body: [String: String](), as: EmptyResponse.self)
        clear()
    }

    /// Deletes the account. Fails while a subscription still renews, with a message saying where to cancel.
    public func deleteAccount() async throws {
        _ = try await send("DELETE", "v1/me", body: nil as [String: String]?, as: EmptyResponse.self)
        clear()
    }

    // MARK: Status

    /// Asks the server for the current subscription. Call on launch and when the app becomes active.
    public func refresh() async throws {
        let generation = sessionGeneration
        guard await keychain.load() != nil else {
            if generation == sessionGeneration { clear() }
            return
        }
        isRefreshing = true
        defer { isRefreshing = false }
        do {
            let me: MeResponse = try await send("GET", "v1/me", body: nil as [String: String]?)
            apply(me)
            lastError = nil
        } catch SubscriptionError.signedOut {
            if generation == sessionGeneration { clear() }
            throw SubscriptionError.signedOut
        } catch let error as SubscriptionError {
            lastError = error
            throw error
        }
    }

    func apply(_ me: MeResponse) {
        user = me.user
        entitlement = me.entitlement
        verifiedAt = .now
        let cached = CachedState(user: me.user, entitlement: me.entitlement, verifiedAt: .now)
        if let data = try? JSONEncoder.subscription.encode(cached) { defaults.set(data, forKey: cacheKey) }
    }

    private func store(_ token: String) {
        keychain.write(token)
        sessionGeneration += 1
    }

    private func clear() {
        keychain.delete()
        defaults.removeObject(forKey: cacheKey)
        user = nil
        entitlement = .none
        verifiedAt = nil
    }

    private var cacheKey: String { "\(configuration.storageKey).state" }

    // MARK: Networking

    struct EmptyResponse: Decodable {}

    func send<Body: Encodable, Response: Decodable>(
        _ method: String, _ path: String, body: Body?, authorized: Bool = true, as: Response.Type = Response.self
    ) async throws -> Response {
        var request = URLRequest(url: configuration.apiBase.appending(path: path))
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "accept")
        if authorized {
            guard let token = await keychain.load() else { throw SubscriptionError.signedOut }
            request.setValue("Bearer \(token)", forHTTPHeaderField: "authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "content-type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SubscriptionError.invalidResponse }
        guard (200..<300).contains(http.statusCode) else {
            if http.statusCode == 401 { throw SubscriptionError.signedOut }
            let error = try? JSONDecoder().decode(ErrorResponse.self, from: data)
            throw SubscriptionError.server(code: error?.error ?? "http_\(http.statusCode)", message: error?.message)
        }
        if Response.self == EmptyResponse.self { return EmptyResponse() as! Response }
        do {
            return try JSONDecoder.subscription.decode(Response.self, from: data)
        } catch {
            throw SubscriptionError.invalidResponse
        }
    }
}

@MainActor
private enum WebAuthentication {
    static func start(url: URL, scheme: String) async throws -> URL {
        let provider = AnchorProvider()
        return try await withCheckedThrowingContinuation { continuation in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: scheme) { url, error in
                if let url {
                    continuation.resume(returning: url)
                } else if let error = error as? ASWebAuthenticationSessionError, error.code == .canceledLogin {
                    continuation.resume(throwing: SubscriptionError.cancelled)
                } else {
                    continuation.resume(throwing: error ?? SubscriptionError.invalidResponse)
                }
            }
            session.presentationContextProvider = provider
            session.prefersEphemeralWebBrowserSession = false
            if !session.start() { continuation.resume(throwing: SubscriptionError.invalidResponse) }
            Self.retained = (session, provider)
        }
    }

    private static var retained: (ASWebAuthenticationSession, AnchorProvider)?
}

private final class AnchorProvider: NSObject, ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        MainActor.assumeIsolated {
            #if os(macOS)
            NSApplication.shared.keyWindow ?? NSApplication.shared.windows.first ?? ASPresentationAnchor()
            #else
            UIApplication.shared.connectedScenes
                .compactMap { ($0 as? UIWindowScene)?.keyWindow }
                .first ?? ASPresentationAnchor()
            #endif
        }
    }
}

