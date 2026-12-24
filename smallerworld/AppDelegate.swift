import BridgeComponents
import HotwireNative
import UIKit
import UserNotifications
import WebKit
import os

@main
class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
    ) -> Bool {
        styleApplication()
        configureHotwire()

        #if DEBUG
            if SmallerWorld.isUITesting {
                application.isIdleTimerDisabled = true
            }
        #endif

        return true
    }

    // MARK: Push Notifications

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        let tokenString = deviceToken.map { String(format: "%02.2hhx", $0) }.joined()
        #if DEBUG
            if SmallerWorld.isPushInvitationTesting {
                PushInvitationTestProbe.record(token: tokenString)
            }
        #endif
        Log.app.info("Received token for remote notifications")
        NotificationCenter.default.post(name: .didReceiveDeviceToken, object: tokenString)
    }

    func application(
        _ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        Log.app.error(
            "Failed to register for remote notifications: \(error, privacy: .public)"
        )
        NotificationCenter.default.post(
            name: .didFailToRegisterForRemoteNotifications,
            object: error.localizedDescription
        )
    }

    // MARK: UISceneSession Lifecycle

    //    func application(
    //        _ application: UIApplication,
    //        configurationForConnecting connectingSceneSession: UISceneSession,
    //        options: UIScene.ConnectionOptions
    //    ) -> UISceneConfiguration {
    //        // Called when a new scene session is being created.
    //        // Use this method to select a configuration to create the new scene with.
    //        return UISceneConfiguration(
    //            name: "Default Configuration",
    //            sessionRole: connectingSceneSession.role
    //        )
    //    }

    // MARK: Helpers

    private func styleApplication() {
        styleNavigationBar()
        //        UITabBar.appearance().standardAppearance = AppUI.tabBarAppearance()
    }

    private func styleNavigationBar() {
        let currentAppearance = UINavigationBar.appearance()
        let styledAppearance = AppUI.navigationBarAppearance()
        currentAppearance.standardAppearance = styledAppearance
        currentAppearance.scrollEdgeAppearance = styledAppearance
    }

    private func configureHotwire() {
        Hotwire.config.applicationUserAgentPrefix = SmallerWorld.userAgentPrefix
        Hotwire.config.defaultViewController = { url in
            WebViewController(url: url)
        }
        Hotwire.config.makeCustomWebView = { configuration in
            configuration.websiteDataStore = SmallerWorld.websiteDataStore

            // Don't explicitly request mobile site on Catalyst
            #if targetEnvironment(macCatalyst)
                configuration.defaultWebpagePreferences?.preferredContentMode = .recommended
            #endif

            // For background videos
            configuration.allowsInlineMediaPlayback = true
            configuration.mediaTypesRequiringUserActionForPlayback = []

            let webView = WKWebView(frame: .zero, configuration: configuration)
            #if DEBUG
                webView.isInspectable = true
            #endif
            return webView
        }
        Hotwire.config.animateReplaceActions = true

        // == Bridge components
        var components = Bridgework.coreComponents
        components.append(NotificationPermissionComponent.self)
        components.append(NotificationTokenComponent.self)
        components.append(PassesComponent.self)
        components.append(PassComponent.self)
        components.append(PageLoadComponent.self)
        components.append(NotificationBadgeCountComponent.self)
        components.append(AppSettingsComponent.self)
        Hotwire.registerBridgeComponents(components)

        // == Path configuration
        Hotwire.config.pathConfiguration.matchQueryStrings = false
        Hotwire.loadPathConfiguration(from: [
            .file(Bundle.main.url(forResource: "path-configuration", withExtension: "json")!),
            .server(SmallerWorld.pathConfigurationURL),
        ])

        // == Debugging
        #if DEBUG
            Hotwire.config.debugLoggingEnabled = !SmallerWorld.isPushInvitationTesting
        #endif
    }
}
