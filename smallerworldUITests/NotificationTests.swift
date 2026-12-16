import XCTest

final class NotificationTests: XCTestCase {
    private struct Fixture: Decodable {
        let recipient, world, target: String
    }

    @MainActor
    func testNotificationOpensWorldFromColdStart() async throws {
        try await runNotificationTest(fromColdStart: true)
    }

    @MainActor
    func testNotificationOpensWorldFromBackgroundAndBackReturnsToWorlds() async throws {
        try await runNotificationTest(fromColdStart: false)
    }

    @MainActor
    private func runNotificationTest(fromColdStart: Bool) async throws {
        continueAfterFailure = false
        let host = try XCTUnwrap(
            Bundle(for: Self.self).object(forInfoDictionaryKey: "DevelopmentHost") as? String,
            "Run mise run setup:tailscale in the iOS checkout."
        )
        let endpoint = try XCTUnwrap(URL(string: "https://\(host)/test/notification_fixture"))
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = "POST"
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = try XCTUnwrap(response as? HTTPURLResponse)
        XCTAssertEqual(http.url, endpoint)
        XCTAssertEqual(http.statusCode, 200, "Start mise native-test-server in Rails before launching the app.")
        XCTAssertEqual(http.value(forHTTPHeaderField: "X-Smaller-World-Test-Server"), "1")
        let fixture = try JSONDecoder().decode(Fixture.self, from: data)
        let target = try XCTUnwrap(URL(string: fixture.target, relativeTo: endpoint)?.absoluteURL)
        XCTAssertEqual(target.scheme, "https")
        XCTAssertEqual(target.host, host)
        let app = XCUIApplication()
        let title = "Orbit test \(UUID().uuidString.prefix(6))"
        app.launchEnvironment["TEST_RECIPIENT"] = fixture.recipient
        app.launchEnvironment["TEST_NOTIFICATION_TARGET"] = fixture.target
        app.launchEnvironment["TEST_NOTIFICATION_TITLE"] = title
        app.launch()
        let scheduleButton = app.buttons["notification-test-schedule"]
        XCTAssertTrue(scheduleButton.waitForExistence(timeout: 8),
                      "Run mise run test:ui to enable Debug UI test mode.")
        let destinationLink = worldLink(fixture.world, in: app)
        XCTAssertTrue(destinationLink.waitForExistence(timeout: 20), app.debugDescription)
        let otherWorld = "Sue's World" // The fixture recipient's owned world in Rails.
        if !fromColdStart {
            let otherWorldLink = worldLink(otherWorld, in: app)
            XCTAssertTrue(otherWorldLink.waitForExistence(timeout: 10), app.debugDescription)
            otherWorldLink.tap()
            XCTAssertTrue(worldHeading(otherWorld, in: app).waitForExistence(timeout: 20), app.debugDescription)
        }

        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        scheduleButton.tap()
        try await waitForScheduling(scheduleButton, in: springboard)
        if fromColdStart {
            app.terminate()
            XCTAssertTrue(app.wait(for: .notRunning, timeout: 3))
        }

        XCUIDevice.shared.press(.home)
        if !fromColdStart {
            XCTAssertTrue(app.wait(for: .runningBackground, timeout: 5), "Expected the app to remain running after Home.")
        }
        let banner = springboard.descendants(matching: .any).matching(
            NSPredicate(format: "label CONTAINS %@", title)
        ).firstMatch
        XCTAssertTrue(
            banner.waitForExistence(timeout: 20),
            "The local notification was scheduled, but SpringBoard did not show its banner. "
                + "Keep the iPhone unlocked on the Home Screen, turn off Focus, and check "
                + "Banners and immediate delivery in Settings > Notifications > smaller world.\n"
                + springboard.debugDescription
        )
        banner.tap()

        XCTAssertTrue(app.wait(for: .runningForeground, timeout: 10))
        XCTAssertTrue(worldHeading(fixture.world, in: app).waitForExistence(timeout: 30), app.debugDescription)
        if !fromColdStart {
            XCTAssertTrue(scheduleButton.exists, "Expected the original scheduling control after resuming.")
            XCTAssertEqual(scheduleButton.value as? String, "Scheduled", "Expected the same app process after tapping the banner.")

            let back = app.navigationBars.buttons.firstMatch
            XCTAssertTrue(back.waitForExistence(timeout: 5), app.debugDescription)
            back.tap()
            XCTAssertTrue(destinationLink.waitForExistence(timeout: 20), app.debugDescription)
            XCTAssertTrue(worldLink(otherWorld, in: app).exists, app.debugDescription)
        }
    }

    @MainActor
    private func worldLink(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.webViews.links.matching(
            NSPredicate(format: "label CONTAINS[c] %@", name)
        ).firstMatch
    }

    @MainActor
    private func worldHeading(_ name: String, in app: XCUIApplication) -> XCUIElement {
        app.webViews.descendants(matching: .any).matching(
            NSPredicate(format: "label ==[c] %@ AND value == %@", name, "1")
        ).firstMatch
    }

    @MainActor
    private func waitForScheduling(_ button: XCUIElement, in springboard: XCUIApplication) async throws {
        let permissionAlert = springboard.alerts.matching(NSPredicate(
            format: "label CONTAINS[c] %@ AND label CONTAINS[c] %@",
            "smaller world", "Would Like to Send You Notifications"
        )).firstMatch
        let allow = permissionAlert.buttons["Allow"]
        let deadline = ContinuousClock.now + .seconds(10)
        var acceptedPermission = false
        var status: String?
        while ContinuousClock.now < deadline {
            if !acceptedPermission, allow.exists, allow.isHittable {
                allow.tap()
                acceptedPermission = true
            }
            status = button.value as? String
            switch status {
            case "Scheduled":
                return
            case nil, "Checking notification settings", "Requesting notification authorization",
                "Scheduling notification":
                break
            case let failure?:
                XCTFail(failure)
                return
            }
            try await Task.sleep(for: .milliseconds(200))
        }
        if status == "Requesting notification authorization" {
            XCTFail("iOS did not complete the notification permission request. "
                + "The test expects the English smaller world notification prompt with an Allow button.")
        } else {
            XCTFail("Timed out confirming that iOS scheduled the local notification. "
                + "Last app status was \(status ?? "unavailable").")
        }
    }
}
