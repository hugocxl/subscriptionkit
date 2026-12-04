# SubscriptionKit

Swift package `HugoSubscription` (macOS 14+, iOS 17+): Sign in with Apple, the hugocxl.com
subscription check, App Store purchases on iOS, release downloads and the shared subscription gate
screen for every hugocxl.com app. The service behind it is `api.hugocxl.com` (`Configuration.apiBase`).

## Layout

| Path | What |
| --- | --- |
| `Sources/HugoSubscription/HugoSubscription.swift` | The observable client: configuration, sign-in (web and native), refresh, entitlement |
| `Sources/HugoSubscription/Apps.swift` | `HugoApp` (ids, names, symbols), `HugoApp.all`, `HugoApp.price`, `HugoAppIcon` |
| `Sources/HugoSubscription/SubscriptionGate*.swift` | The lock screen every app shows, and the iOS App Store actions for it |
| `Sources/HugoSubscription/AppStore.swift`, `Releases.swift` | StoreKit purchases and restores; latest release and DMG download |
| `Sources/HugoSubscription/Keychain.swift`, `PKCE.swift`, `Models.swift` | Token storage, OAuth PKCE, wire models and errors |
| `Sources/HugoSubscription/Resources/<id>.png` | App icons for the gate, 256 px |
| `Tests/HugoSubscriptionTests/` | Offline unit tests |

## Commands

```sh
swift build
swift test        # what CI runs (macos-latest); the package imports SwiftUI and StoreKit, so no Linux
```

A change is finished only when `swift test` passes.

## Rules

- **Apps consume `main`.** Filmatte, Screencap, SuperRoutine and MacBox depend on this package by
  branch `main` (pinned in each app's `Package.resolved`), so every push reaches them on their next
  resolve. Keep the public API source-compatible: add, never rename or remove.
- **The app list lives here.** Adding an app to the subscription means adding a `HugoApp` static,
  appending it to `HugoApp.all` (the order the gate lists them), adding its tint if new, and its icon
  as `Resources/<id>.png`. The `id` is the app's id on hugocxl.com (`latestRelease(app:)`).
- **One price.** `HugoApp.price` is the website price the gate shows; change it only together with
  the subscription service. App Store prices come from StoreKit, never from this string.
- **Integration contract:** each app registers the URL scheme `com.hugocxl.<app>` and the service
  lists `com.hugocxl.<app>://subscription` as a redirect URI. Apps own their lock decision (their
  `HugoSubscriptionRequired` Info.plist switch) and show `SubscriptionGate` while locked; an
  entitlement with `source == .polar` came from the website and must not get purchase buttons.
- **Offline first:** a confirmed subscription stays valid offline for `offlineGrace` (14 days).
  Tokens live in the Keychain under `Configuration.storageKey`; tests never touch the real Keychain
  or network.
- Native only: Apple frameworks, no third-party dependencies. Never use bare `git stash`.

## Commits & Releases

- Commit and push only when asked. Enable hooks once per clone: `git config core.hooksPath .githooks`.
- Commit messages must use `<Added|Changed|Removed|Improved|Fixed>: <One user-facing sentence.>`
  (`scripts/commit-lint.py`); the commit-msg hook prepends `CHANGELOG.md` and post-commit tags `vX.Y.Z`.
- Every push to `main` is released by hugocxl/workflows' `reusable-release-tag.yml` (tag and GitHub
  release from the top `CHANGELOG.md` version). Do not tag or edit versions by hand.
