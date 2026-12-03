import AuthenticationServices
import StoreKit
import SwiftUI

/// The gate's actions where the subscription is bought in the App Store: the plans, Subscribe,
/// Sign in with Apple and Restore Purchases, drawn as the Mac's actions are.
///
/// ```swift
/// SubscriptionGate(app: .superroutine, price: nil) {
///     SubscriptionGateStoreActions(subscription: subscription, app: .superroutine, productIDs: [monthly, yearly])
/// } footer: { … Terms and Privacy … }
/// ```
public struct SubscriptionGateStoreActions: View {
    private let subscription: HugoSubscription
    private let app: HugoApp
    private let productIDs: [String]
    @Environment(\.openURL) private var openURL
    @State private var products: [Product] = []
    @State private var isLoading = true
    @State private var selectedID: String?
    @State private var isWorking = false
    @State private var message: String?
    @State private var appleSignIn = AppleSignIn()

    /// - Parameter productIDs: The app's products in the hugocxl.com subscription group; the
    ///   last one is selected first.
    public init(subscription: HugoSubscription, app: HugoApp, productIDs: [String]) {
        self.subscription = subscription
        self.app = app
        self.productIDs = productIDs
    }

    public var body: some View {
        VStack(spacing: 12) {
            if subscription.entitlement.source == .polar, subscription.entitlement.active {
                // Bought on the website: nothing to buy here.
                GateButtons {
                    Button {
                        openURL(subscription.manageURL)
                    } label: {
                        Text("Manage on hugocxl.com").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                }
            } else {
                plans
                GateButtons {
                    Button {
                        subscribe()
                    } label: {
                        Text("Subscribe").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(.borderedProminent)
                    .disabled(selected == nil)
                    if !subscription.isSignedIn {
                        Button {
                            signIn(thenSubscribe: false)
                        } label: {
                            Label("Sign in with Apple", systemImage: "apple.logo").frame(maxWidth: .infinity)
                        }
                    }
                    Button {
                        restore()
                    } label: {
                        Text("Restore Purchases").frame(maxWidth: .infinity)
                    }
                }
                .disabled(isWorking || subscription.isRefreshing)
            }
            GateStatus(message: message, status: status)
        }
        .task { await loadProducts() }
    }

    @ViewBuilder private var plans: some View {
        if products.isEmpty {
            GateButtons {
                if isLoading {
                    ProgressView()
                } else {
                    Text("Prices couldn't be loaded from the App Store.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Button {
                        Task { await loadProducts() }
                    } label: {
                        Text("Try Again").frame(maxWidth: .infinity)
                    }
                }
            }
        } else {
            GateButtons {
                ForEach(products) { product in
                    let isSelected = product.id == selected?.id
                    Button {
                        selectedID = product.id
                    } label: {
                        HStack {
                            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            Text(Self.planName(product))
                            Spacer()
                            Text(Self.priceLabel(product)).monospacedDigit()
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .tint(isSelected ? Color.accentColor : nil)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
                }
            }
            .disabled(isWorking)
        }
    }

    // MARK: State

    private var selected: Product? {
        products.first { $0.id == selectedID } ?? products.last
    }

    private var status: String {
        if subscription.entitlement.source == .polar, subscription.entitlement.active {
            return "You subscribed on hugocxl.com, so there is nothing to buy here."
        }
        if let selected, let period = selected.subscription?.subscriptionPeriod {
            return
                "\(Self.priceLabel(selected)). Renews automatically every \(Self.label(period)) until you cancel, at least a day before it renews, in your App Store account."
        }
        return SubscriptionGateActions.status(email: subscription.user?.email, isSignedIn: subscription.isSignedIn, app: app)
    }

    static func planName(_ product: Product) -> String {
        switch product.subscription?.subscriptionPeriod.unit {
        case .year: "Yearly"
        case .month: "Monthly"
        default: product.displayName
        }
    }

    /// "€2.99 per month".
    static func priceLabel(_ product: Product) -> String {
        guard let period = product.subscription?.subscriptionPeriod else { return product.displayPrice }
        return "\(product.displayPrice) per \(label(period))"
    }

    /// "month", "year", "3 months".
    static func label(_ period: Product.SubscriptionPeriod) -> String {
        let name =
            switch period.unit {
            case .day: "day"
            case .week: "week"
            case .month: "month"
            case .year: "year"
            @unknown default: "period"
            }
        return period.value == 1 ? name : "\(period.value) \(name)s"
    }

    // MARK: Actions

    private func loadProducts() async {
        isLoading = true
        let loaded = (try? await Product.products(for: productIDs)) ?? []
        products = loaded.sorted { $0.price < $1.price }
        isLoading = false
    }

    private func subscribe() {
        guard let product = selected else { return }
        guard subscription.isSignedIn else {
            // Purchases belong to the account, so it comes first.
            signIn(thenSubscribe: true)
            return
        }
        run {
            do {
                if try await subscription.purchase(product) == .pending {
                    message = "Your purchase is waiting for approval. It unlocks as soon as it's approved."
                }
            } catch is URLError {
                // The App Store charged, but the subscription service didn't answer. The transaction
                // stays unfinished, so it is linked again on the next launch or restore.
                message =
                    "Your purchase went through, but hugocxl.com couldn't be reached to activate it. It activates on its own once it can, or use Restore Purchases."
            }
        }
    }

    private func signIn(thenSubscribe: Bool) {
        run {
            let credential = try await appleSignIn.start()
            try await subscription.signIn(identityToken: credential.token, nonce: credential.nonce)
            if thenSubscribe, !subscription.isSubscribed { subscribe() }
        }
    }

    private func restore() {
        guard subscription.isSignedIn else {
            message = "Sign in with Apple first, so your purchase can be linked to your account."
            return
        }
        run {
            try await subscription.restorePurchases()
            try await subscription.refresh()
            if !subscription.isSubscribed { message = "No active subscription was found for this Apple Account." }
        }
    }

    private func run(_ work: @escaping @MainActor () async throws -> Void) {
        isWorking = true
        message = nil
        Task {
            defer { isWorking = false }
            do {
                try await work()
            } catch {
                message = gateMessage(for: error)
            }
        }
    }
}

/// The native Sign in with Apple sheet, started from the gate's own button.
@MainActor
final class AppleSignIn: NSObject, ASAuthorizationControllerDelegate {
    private var continuation: CheckedContinuation<(token: Data, nonce: String), any Error>?
    private var controller: ASAuthorizationController?

    func start() async throws -> (token: Data, nonce: String) {
        let nonce = HugoSubscription.makeNonce()
        let request = ASAuthorizationAppleIDProvider().createRequest()
        request.requestedScopes = [.email]
        request.nonce = nonce.hashed
        let controller = ASAuthorizationController(authorizationRequests: [request])
        controller.delegate = self
        self.controller = controller
        self.nonce = nonce.raw
        return try await withCheckedThrowingContinuation { continuation in
            self.continuation = continuation
            controller.performRequests()
        }
    }

    private var nonce = ""

    nonisolated func authorizationController(
        controller: ASAuthorizationController, didCompleteWithAuthorization authorization: ASAuthorization
    ) {
        let token = (authorization.credential as? ASAuthorizationAppleIDCredential)?.identityToken
        Task { @MainActor in
            if let token {
                finish(.success((token, nonce)))
            } else {
                finish(.failure(SubscriptionError.invalidResponse))
            }
        }
    }

    nonisolated func authorizationController(
        controller: ASAuthorizationController, didCompleteWithError error: any Error
    ) {
        let cancelled = (error as? ASAuthorizationError)?.code == .canceled
        Task { @MainActor in
            finish(.failure(cancelled ? SubscriptionError.cancelled : SubscriptionError.server(
                code: "apple_sign_in", message: "Sign in with Apple didn't work. Try again.")))
        }
    }

    private func finish(_ result: Result<(token: Data, nonce: String), any Error>) {
        continuation?.resume(with: result)
        continuation = nil
        controller = nil
    }
}
