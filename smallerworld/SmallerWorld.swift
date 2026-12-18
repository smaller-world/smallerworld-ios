import Foundation
import WebKit

enum SmallerWorld {
    #if DEBUG
    // iOS starts a fresh process without the test runner's launch environment.
    static let isUITesting = Bundle.main.object(forInfoDictionaryKey: "UITestMode") as? String == "YES"

    static let isPushInvitationTesting = isUITesting
        && Bundle.main.bundleIdentifier?.hasPrefix("club.smallerworld.ios.pushtests") == true
        && ProcessInfo.processInfo.environment["TEST_PUSH_INVITATIONS"] == "1"

    // Keep this stable so the notification launch reopens the signed-in test store.
    private static let uiTestDataStoreID = UUID(uuidString: "6D042AB2-5516-4C1E-A3DB-141661F6741C")!
    #endif

    @MainActor
    static let websiteDataStore: WKWebsiteDataStore = {
        #if DEBUG
            if isPushInvitationTesting {
                return .nonPersistent()
            }
            if isUITesting {
                return WKWebsiteDataStore(forIdentifier: uiTestDataStoreID)
            }
        #endif
        return .default()
    }()

    static var domain: String {
        #if DEBUG
            guard let host = Bundle.main.object(forInfoDictionaryKey: "DevelopmentHost") as? String,
                !host.isEmpty, host != "localhost"
            else {
                fatalError("Missing DEV_HOST. Run `mise setup:tailscale` or configure Local.xcconfig manually, then rebuild the app.")
            }
            return host
        #else
            return "smallerworld.club"
        #endif
    }

    static var altDomain: String {
        #if DEBUG
            domain
        #else
            "smlr.world"
        #endif
    }

    static var baseURL: URL {
        return URL(string: "https://\(domain)")!
    }

    static var startURL: URL {
        #if DEBUG
            if isUITesting,
                let recipient = ProcessInfo.processInfo.environment["TEST_RECIPIENT"]
            {
                return baseURL.appending(path: "test/sign_in/\(recipient)")
            }
        #endif
        return baseURL.appendingPathComponent("start")
    }

    static var homeURL: URL {
        baseURL.appendingPathComponent("worlds")
    }

    static var pathConfigurationURL: URL {
        URL(
            string: "/path_configurations/ios_v1.json",
            relativeTo: baseURL
        )!
    }

    static var userAgentPrefix: String {
        var prefix = "SmallerWorldIos"
        if let version = Bundle.main.object(
            forInfoDictionaryKey: "CFBundleShortVersionString"
        ) as? String {
            prefix += "/\(version)"
        }
        if ProcessInfo.processInfo.isiOSAppOnMac {
          prefix += "(iOSAppOnMac)"
        }
        return "\(prefix);"
    }

    // MARK: Helpers

    static func url(forPath path: String) -> URL {
        baseURL.appendingPathComponent(path)
    }

    static func isAppURL(_ url: URL) -> Bool {
        return (url.host == domain || url.host == altDomain) && url.path != "/"
    }

    /// Rewrites an in-app `url` so its scheme/host match `baseURL`, preserving
    /// path/query/fragment. External URLs pass through untouched.
    static func canonicalURL(for url: URL) -> URL {
        guard isAppURL(url) else { return url }
        guard
            var components = URLComponents(
                url: baseURL,
                resolvingAgainstBaseURL: true
            )
        else {
            return url
        }
        components.path = url.path
        components.query = url.query(percentEncoded: false)
        components.fragment = url.fragment
        return components.url ?? url
    }
}
