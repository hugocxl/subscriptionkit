import SwiftUI

/// The screen every hugocxl.com app shows while it is locked: the app's icon and name, that it
/// is included in the subscription, the price, the actions, and the other apps the same
/// subscription includes.
///
/// ```swift
/// SubscriptionGate(subscription: subscription, app: .filmatte) {
///     SettingsLink { Text("Subscription Settings…") }
/// }
/// ```
///
/// The default actions are the Mac's: Subscribe on the website, Sign in with Apple in a browser
/// sheet, and a re-check. An iOS app passes its own `actions` (the App Store purchase, the
/// native sign-in button and Restore Purchases) and keeps its Terms and Privacy links in `footer`.
public struct SubscriptionGate<Actions: View, Footer: View>: View {
    private let app: HugoApp
    private let price: String?
    private let actions: Actions
    private let footer: Footer

    /// - Parameter price: Shown under the title; pass nil when `actions` shows App Store prices.
    public init(
        app: HugoApp, price: String? = HugoApp.price,
        @ViewBuilder actions: () -> Actions, @ViewBuilder footer: () -> Footer
    ) {
        self.app = app
        self.price = price
        self.actions = actions()
        self.footer = footer()
    }

    public var body: some View {
        #if os(iOS)
        ScrollView { content.frame(maxWidth: .infinity) }
            .scrollBounceBehavior(.basedOnSize)
        #else
        content.frame(maxWidth: .infinity, maxHeight: .infinity)
        #endif
    }

    private var content: some View {
        VStack(spacing: 24) {
            VStack(spacing: 8) {
                HugoAppIcon(app, size: 112)
                Text(app.name)
                    .font(.largeTitle.weight(.semibold))
                Text("Included in the hugocxl.com subscription")
                    .font(.title3)
                if let price {
                    Text("\(price), for every hugocxl.com app.")
                        .foregroundStyle(.secondary)
                }
            }
            actions
            VStack(spacing: 12) {
                Text("Also included")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textCase(.uppercase)
                HStack(alignment: .top, spacing: 20) {
                    ForEach(HugoApp.all.filter { $0 != app }) { other in
                        VStack(spacing: 4) {
                            HugoAppIcon(other, size: 48)
                            Text(other.name).font(.caption)
                        }
                        .frame(minWidth: 84)
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            // Links under the screen look the same whatever the app puts there.
            #if os(macOS)
            footer.font(.callout).buttonStyle(.link)
            #else
            footer.font(.callout)
            #endif
        }
        .multilineTextAlignment(.center)
        .padding(24)
    }
}

extension SubscriptionGate where Actions == SubscriptionGateActions {
    /// The gate with the Mac's actions: Subscribe on the website, Sign in with Apple, re-check.
    public init(subscription: HugoSubscription, app: HugoApp, @ViewBuilder footer: () -> Footer) {
        self.init(app: app, actions: { SubscriptionGateActions(subscription: subscription, app: app) }, footer: footer)
    }
}

extension SubscriptionGate where Actions == SubscriptionGateActions, Footer == EmptyView {
    public init(subscription: HugoSubscription, app: HugoApp) {
        self.init(subscription: subscription, app: app) { EmptyView() }
    }
}

/// Subscribe on the website, Sign in with Apple, and a re-check for after subscribing, with who
/// is signed in or what went wrong underneath.
public struct SubscriptionGateActions: View {
    private let subscription: HugoSubscription
    private let app: HugoApp
    @Environment(\.openURL) private var openURL
    @State private var isWorking = false
    @State private var message: String?

    public init(subscription: HugoSubscription, app: HugoApp) {
        self.subscription = subscription
        self.app = app
    }

    public var body: some View {
        VStack(spacing: 12) {
            GateButtons {
                Button {
                    openURL(subscription.configuration.subscriptionPage)
                } label: {
                    Text("Subscribe").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .keyboardShortcut(.defaultAction)
                if subscription.isSignedIn {
                    Button {
                        run {
                            try await subscription.refresh()
                            if !subscription.isSubscribed { message = "This account has no active subscription yet." }
                        }
                    } label: {
                        Text("Check Again").frame(maxWidth: .infinity)
                    }
                } else {
                    Button {
                        run { try await subscription.signInWithWeb() }
                    } label: {
                        Label("Sign in with Apple", systemImage: "apple.logo").frame(maxWidth: .infinity)
                    }
                }
            }
            .disabled(isWorking || subscription.isRefreshing)
            GateStatus(
                message: message,
                status: Self.status(email: subscription.user?.email, isSignedIn: subscription.isSignedIn, app: app))
        }
    }

    /// What the line under the buttons says when nothing went wrong.
    nonisolated static func status(email: String?, isSignedIn: Bool, app: HugoApp) -> String {
        guard isSignedIn else { return "Already subscribed? Sign in with the Apple Account you subscribed with." }
        let who = email.map { "Signed in as \($0). " } ?? ""
        return "\(who)Subscribe on hugocxl.com, then come back: \(app.name) checks again when you return."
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

/// The gate's buttons, the same in every app: large, one width, stacked.
struct GateButtons<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        // Bordered by name: iOS would otherwise draw every button but the prominent one as a link.
        VStack(spacing: 8) { content }
            .buttonStyle(.bordered)
            .controlSize(.large)
            .frame(maxWidth: 280)
    }
}

/// The line under the buttons: what went wrong, or what to do next.
struct GateStatus: View {
    var message: String?
    var status: String

    var body: some View {
        Group {
            if let message {
                Text(message).foregroundStyle(.red)
            } else {
                Text(status).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 380)
    }
}

/// What the gate says about an error; nil when the person cancelled.
func gateMessage(for error: any Error) -> String? {
    if error as? SubscriptionError == .cancelled { return nil }
    if error is URLError { return "hugocxl.com can't be reached right now. Try again later." }
    return error.localizedDescription
}

/// `SubscriptionGate` under a name no app model collides with: apps that have their own
/// `SubscriptionGate` type (a rule, a store) use this one.
public typealias HugoSubscriptionGate<Actions: View, Footer: View> = SubscriptionGate<Actions, Footer>
