import Foundation
import Testing
@testable import HugoSubscription

@Suite struct HugoSubscriptionTests {
    let day: TimeInterval = 86_400

    func state(active: Bool = true, periodEnd: Date?, verifiedAt: Date) -> CachedState {
        CachedState(
            user: SubscriptionUser(id: "u", email: nil),
            entitlement: Entitlement(
                active: active, source: .polar, plan: .monthly, status: "active", periodEnd: periodEnd, willRenew: true),
            verifiedAt: verifiedAt)
    }

    @Test func subscribedWhileRecentlyVerified() {
        let now = Date()
        #expect(state(periodEnd: now + 10 * day, verifiedAt: now - day).isSubscribed(now: now, offlineGrace: 14 * day))
    }

    @Test func offlineGraceRunsOut() {
        let now = Date()
        #expect(!state(periodEnd: now + 30 * day, verifiedAt: now - 15 * day).isSubscribed(now: now, offlineGrace: 14 * day))
    }

    @Test func endedPeriodEndsAccessEvenOffline() {
        let now = Date()
        #expect(!state(periodEnd: now - 4 * day, verifiedAt: now - 5 * day).isSubscribed(now: now, offlineGrace: 14 * day))
        #expect(state(periodEnd: now - 2 * day, verifiedAt: now - 5 * day).isSubscribed(now: now, offlineGrace: 14 * day))
    }

    @Test func inactiveIsNeverSubscribed() {
        let now = Date()
        #expect(!state(active: false, periodEnd: now + day, verifiedAt: now).isSubscribed(now: now, offlineGrace: 14 * day))
    }

    @Test func pkceMatchesRFC7636() {
        #expect(PKCE.challenge(for: "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk") == "E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM")
    }

    @Test func decodesServerResponse() throws {
        let json = """
        {"user":{"id":"11111111-2222-4333-8444-555555555555","email":null},
         "entitlement":{"active":true,"source":"appstore","plan":"yearly","status":"active",
                        "period_end":"2027-12-03T10:00:00.000Z","will_renew":true},
         "subscriptions":[]}
        """
        let me = try JSONDecoder.subscription.decode(MeResponse.self, from: Data(json.utf8))
        #expect(me.entitlement.source == .appstore)
        #expect(me.entitlement.plan == .yearly)
        #expect(me.entitlement.periodEnd != nil)
    }

    @Test func nonceHashIsHex() {
        let nonce = HugoSubscription.makeNonce()
        #expect(nonce.hashed.count == 64)
        #expect(nonce.hashed == PKCE.sha256Hex(nonce.raw))
    }

    @Test func comparesVersions() throws {
        let json = """
        {"app":"filmatte","version":"0.94.1","published_at":"2026-12-03T07:24:13Z","notes":"",
         "file_name":"Filmatte.dmg","size":1,"sha256":null,"minimum_system_version":"27.0",
         "download_url":"https://api.hugocxl.com/v1/downloads/filmatte"}
        """
        let release = try JSONDecoder.subscription.decode(AppRelease.self, from: Data(json.utf8))
        #expect(release.isNewer(than: "0.94.0"))
        #expect(release.isNewer(than: "0.9"))
        #expect(!release.isNewer(than: "0.94.1"))
        #expect(!release.isNewer(than: "1.0"))
    }

    @Test func cacheSurvivesARelaunch() throws {
        let saved = state(periodEnd: Date(timeIntervalSince1970: 1_800_000_000.5), verifiedAt: Date(timeIntervalSince1970: 1_790_000_000.25))
        let data = try JSONEncoder.subscription.encode(saved)
        #expect(try JSONDecoder.subscription.decode(CachedState.self, from: data) == saved)
    }

    @Test func readsCachesWrittenWithNumericDates() throws {
        let saved = state(periodEnd: Date(timeIntervalSinceReferenceDate: 900_000_000), verifiedAt: Date(timeIntervalSinceReferenceDate: 800_000_000))
        let data = try JSONEncoder().encode(saved)
        #expect(try JSONDecoder.subscription.decode(CachedState.self, from: data) == saved)
    }

    @MainActor @Test func restoresCachedStateOnLaunch() throws {
        let defaults = UserDefaults(suiteName: "subscriptionkit-tests-\(UUID())")!
        let config = HugoSubscription.Configuration(callbackScheme: "test", storageKey: "subscriptionkit-tests")
        let saved = state(periodEnd: .now + 10 * day, verifiedAt: .now - day)
        defaults.set(try JSONEncoder.subscription.encode(saved), forKey: "subscriptionkit-tests.state")
        let subscription = HugoSubscription(configuration: config, defaults: defaults)
        #expect(subscription.isSignedIn)
        #expect(subscription.isSubscribed)
    }
}

@Suite struct SubscriptionGateTests {
    @Test func everyAppIsListedOnceWithItsOwnID() {
        #expect(Set(HugoApp.all.map(\.id)).count == HugoApp.all.count)
        #expect(HugoApp.all.contains(.filmatte) && HugoApp.all.contains(.macbox))
        #expect(HugoApp.all.contains(.screencap) && HugoApp.all.contains(.superroutine))
    }

    @Test func bundledIconsAreFoundByAppID() {
        #expect(HugoApp.screencap.iconURL != nil)
        #expect(HugoApp.macbox.iconURL != nil)
    }

    @Test func statusSaysWhoIsSignedInAndWhatToDoNext() {
        #expect(SubscriptionGateActions.status(email: nil, isSignedIn: false, app: .filmatte).hasPrefix("Already subscribed?"))
        let signedIn = SubscriptionGateActions.status(email: "a@b.c", isSignedIn: true, app: .filmatte)
        #expect(signedIn.contains("a@b.c") && signedIn.contains("Filmatte checks again"))
    }
}
