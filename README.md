# subscriptionkit

Sign-in, subscription and downloads for hugocxl.com apps.

`HugoSubscription` connects a Mac or iOS app to the hugocxl.com subscription: Sign in with Apple, check the subscription (offline for 14 days), buy it through the App Store on iOS, and download the newest release. The service behind it lives at `api.hugocxl.com`.

## Install

Swift Package Manager: `https://github.com/hugocxl/subscriptionkit.git`, product `HugoSubscription`. Requires macOS 14 or iOS 17.

## Use

```swift
import HugoSubscription

let subscription = HugoSubscription(configuration: .init(callbackScheme: "com.hugocxl.filmatte"))

try await subscription.signInWithWeb()   // Mac: Sign in with Apple in a browser sheet
try await subscription.refresh()         // on launch and when the app becomes active
if subscription.isSubscribed { /* unlock */ }
subscription.manageURL                   // hugocxl.com/subscription, or the App Store for App Store purchases

let release = try await subscription.latestRelease(app: "filmatte")
if release.isNewer(than: currentVersion) {
    let dmg = try await subscription.downloadLatest(app: "filmatte")
}
```

- **Mac apps.** Register the URL scheme `com.hugocxl.<app>` in Info.plist. The service must also list `com.hugocxl.<app>://subscription` as a redirect URI.
- **iOS apps.**
  - Sign in: use `SignInWithAppleButton` with `HugoSubscription.makeNonce()`, then call `signIn(identityToken:nonce:)`.
  - Subscriptions: `purchase(_:)` and `restorePurchases()`. Start `observeTransactions()` once at launch.
  - If `entitlement.source == .polar`, the subscription came from the website, so don't offer an in-app purchase.
- **The gate.** Every app shows the same screen while it is locked: `SubscriptionGate(subscription: subscription, app: .filmatte) { footer }`. It draws the app's icon and name, the price, Subscribe, Sign in with Apple and a re-check, and the other apps the subscription includes. An iOS app passes `SubscriptionGateStoreActions(subscription:app:productIDs:)` as its `actions`: the App Store plans, Subscribe, Sign in with Apple and Restore Purchases, drawn with the same buttons. `HugoApp.all` lists the apps; add an app's icon as `Sources/HugoSubscription/Resources/<id>.png` (256 px), otherwise a tile with its symbol is drawn.
- **Accounts.** `deleteAccount()` is refused while a subscription still renews, with a message saying where to cancel.

## License

MIT

## Releases

Every push to `main` is released. Commit messages read `<Added|Changed|Removed|Improved|Fixed>: <One user-facing sentence.>`;
after `git config core.hooksPath .githooks`, the commit-msg hook adds each commit's version to `CHANGELOG.md`.
