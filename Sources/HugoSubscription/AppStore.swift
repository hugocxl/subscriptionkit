import Foundation
import StoreKit

/// App Store purchases tied to the account, for iOS apps that must use in-app purchase.
/// The account id travels with the purchase as `appAccountToken`, so the server can match it
/// to the account and the same subscription unlocks every app and the website.
extension HugoSubscription {
    struct TransactionBody: Encodable {
        let transaction_id: String
        let bundle_id: String
    }

    public enum PurchaseResult: Sendable {
        case subscribed
        case pending
        case cancelled
    }

    /// Buys a subscription product. Sign in first: purchases are always tied to an account.
    public func purchase(_ product: Product) async throws -> PurchaseResult {
        guard let user, let token = UUID(uuidString: user.id) else { throw SubscriptionError.signedOut }
        if entitlement.active {
            throw SubscriptionError.server(code: "already_subscribed", message: "You already have an active subscription.")
        }
        switch try await product.purchase(options: [.appAccountToken(token)]) {
        case .success(let verification):
            guard case .verified(let transaction) = verification else { throw SubscriptionError.invalidResponse }
            try await sync(transaction)
            await transaction.finish()
            return .subscribed
        case .pending:
            return .pending
        case .userCancelled:
            return .cancelled
        @unknown default:
            return .cancelled
        }
    }

    /// Keeps renewals, refunds and purchases made elsewhere (Ask to Buy, other devices) in sync.
    /// Start once at launch: `Task { await subscription.observeTransactions() }`.
    public func observeTransactions() async {
        for await verification in Transaction.updates {
            guard case .verified(let transaction) = verification else { continue }
            try? await sync(transaction)
            await transaction.finish()
        }
    }

    /// Restore purchases: re-syncs every current App Store subscription with the account.
    public func restorePurchases() async throws {
        try await AppStore.sync()
        for await verification in Transaction.currentEntitlements {
            guard case .verified(let transaction) = verification,
                  transaction.productType == .autoRenewable
            else { continue }
            try await sync(transaction)
        }
    }

    private func sync(_ transaction: Transaction) async throws {
        guard transaction.productType == .autoRenewable, isSignedIn else { return }
        let body = TransactionBody(
            transaction_id: String(transaction.originalID),
            bundle_id: Bundle.main.bundleIdentifier ?? "")
        let me: MeResponse = try await send("POST", "v1/appstore/transactions", body: body)
        apply(me)
    }
}
