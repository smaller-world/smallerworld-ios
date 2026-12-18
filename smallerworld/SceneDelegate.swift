import UIKit

final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    private let coordinator = RouteCoordinator()

    // MARK: UIWindowSceneDelegate

    // Triggers from a cold start
    func scene(
        _ scene: UIScene,
        willConnectTo session: UISceneSession,
        options connectionOptions: UIScene.ConnectionOptions
    ) {
        guard let window else { return }
        window.rootViewController = coordinator.rootViewController
        coordinator.installLaunchOverlay()
        coordinator.prepareColdStart(connectionOptions)

        Task {
            #if DEBUG
                if SmallerWorld.isUITesting && !SmallerWorld.isPushInvitationTesting {
                    await NotificationTestSetup.resetForNewRun()
                }
            #endif
            await DeviceIdentifier.shared.setDefaultCookie()
            await MainActor.run {
                UNUserNotificationCenter.current().delegate = coordinator
                coordinator.start()
                #if DEBUG
                    if SmallerWorld.isPushInvitationTesting {
                        PushInvitationTestProbe.install(in: window)
                    } else if SmallerWorld.isUITesting {
                        NotificationTestSetup.install(in: window)
                    }
                #endif
            }
        }
    }

    // Triggers when app is running in the background
    func scene(_ scene: UIScene, continue userActivity: NSUserActivity) {
        coordinator.continueUserActivity(userActivity)
    }

    //  func sceneDidDisconnect(_ scene: UIScene) {}
    //  func sceneDidBecomeActive(_ scene: UIScene) {}
    //  func sceneWillResignActive(_ scene: UIScene) {}
    //  func sceneWillEnterForeground(_ scene: UIScene) {}
    //  func sceneDidEnterBackground(_ scene: UIScene) {}
}
