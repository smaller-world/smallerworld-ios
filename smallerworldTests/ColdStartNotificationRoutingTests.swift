import Foundation
import Testing

@testable import smallerworld

@Suite(.serialized)
@MainActor
struct ColdStartNotificationRoutingTests {
    @Test(arguments: [false, true])
    func routesOnceWhenTheBridgeCompletesOrTheWaitTimesOut(bridgeCompletes: Bool) {
        let coordinator = RouteCoordinator()
        var routeCount = 0
        let timeout = coordinator.waitForInitialPage { routeCount += 1 }

        #expect(routeCount == 0)
        if bridgeCompletes {
            NotificationCenter.default.post(name: .pageLoadComplete, object: nil)
        } else {
            timeout.perform()
        }
        #expect(routeCount == 1)
        #expect(timeout.isCancelled)

        timeout.perform()
        NotificationCenter.default.post(name: .pageLoadComplete, object: nil)
        #expect(routeCount == 1)
    }
}
