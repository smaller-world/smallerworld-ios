import XCTest

final class PushInvitationTests: XCTestCase {
    private struct Fixture: Decodable {
        let recipient, world, body, scope: String
    }

    private struct DeviceStatus: Decodable {
        let blank, matches: Bool
    }

    private struct NativeStatus {
        let permission, device, digest: String
    }

    @MainActor
    func testInvitationPushPermissionFollowsSubscriptionSelection() async throws {
        continueAfterFailure = false
        let testBundle = Bundle(for: Self.self)
        let testAppID = testBundle.object(forInfoDictionaryKey: "PushTestAppID") as? String
        try XCTSkipUnless(testAppID?.hasPrefix("club.smallerworld.ios.pushtests") == true,
                          "Run mise run test:push with a signed push-test identity.")
        let host = try XCTUnwrap(
            testBundle.object(forInfoDictionaryKey: "DevelopmentHost") as? String,
            "Run mise run setup:tailscale in the iOS checkout."
        )
        let endpoint = try XCTUnwrap(URL(string: "https://\(host)/test/notification_fixture"))
        let app = XCUIApplication()
        let springboard = XCUIApplication(bundleIdentifier: "com.apple.springboard")
        let alert = springboard.alerts.matching(NSPredicate(
            format: "label CONTAINS[c] %@ AND label CONTAINS[c] %@",
            "smaller world push test", "Would Like to Send You Notifications"
        )).firstMatch

        // Both acceptance paths must run in order under the same installed app identity.
        for subscribes in [false, true] {
            let fixture: Fixture = try await fetch(endpoint.appending(queryItems: [
                URLQueryItem(name: "scenario", value: "invitation"),
            ]), method: "POST")
            app.launchEnvironment["TEST_RECIPIENT"] = fixture.recipient
            app.launchEnvironment["TEST_PUSH_INVITATIONS"] = "1"
            app.launch()
            let probe = app.buttons["push-test-status"]
            XCTAssertTrue(probe.waitForExistence(timeout: 15), "Launch with mise run test:push.")
            XCTAssertFalse(app.buttons["notification-test-schedule"].exists)
            let before = try readStatus(probe)
            XCTAssertEqual(before.permission, "notDetermined",
                           "This test requires notification status notDetermined. Use a fresh signed push-test app identity.")

            let invitation = app.webViews.links.matching(
                NSPredicate(format: "label CONTAINS[c] %@", fixture.world)
            ).firstMatch
            XCTAssertTrue(invitation.waitForExistence(timeout: 25), "The fresh pending invitation did not appear.")
            let initial = try await deviceStatus(endpoint, fixture: fixture, native: before)
            XCTAssertTrue(initial.blank, "The recipient's current Rails device already has a push token. Use a fresh native test database.")
            invitation.tap()

            let enter = app.webViews.buttons["enter \(fixture.world)"]
            XCTAssertTrue(enter.waitForExistence(timeout: 20), "The invitation acceptance form did not open.")
            let subscription = app.webViews.staticTexts["journal entry"]
            XCTAssertTrue(subscription.waitForExistence(timeout: 5), "The fixture subscription did not appear.")
            if !subscribes {
                subscription.tap()
            }
            enter.tap()

            if subscribes {
                XCTAssertTrue(alert.waitForExistence(timeout: 20), "Selecting a subscription should trigger the iOS notification alert.")
                let allow = alert.buttons["Allow"]
                XCTAssertTrue(allow.exists, "The test expects the English iOS notification alert.")
                allow.tap()
            } else {
                XCTAssertFalse(alert.waitForExistence(timeout: 5), "Accepting with zero subscriptions triggered the iOS notification alert.")
            }

            XCTAssertTrue(app.webViews.staticTexts[fixture.body].waitForExistence(timeout: 25),
                          "The invitation's world did not open with its granted post.")
            if subscribes {
                let deadline = ContinuousClock.now + .seconds(45)
                var matched = false
                repeat {
                    let current = try readStatus(probe)
                    XCTAssertEqual(current.permission, "authorized")
                    XCTAssertEqual(current.device, before.device)
                    if !current.digest.isEmpty {
                        matched = try await deviceStatus(endpoint, fixture: fixture, native: current).matches
                        if matched { break }
                    }
                    try await Task.sleep(for: .milliseconds(500))
                } while ContinuousClock.now < deadline
                XCTAssertTrue(matched, "Rails did not persist the APNs callback's token on the recipient's current device.")
            } else {
                XCTAssertFalse(alert.exists, "The iOS notification alert appeared after the world opened.")
                let current = try readStatus(probe)
                XCTAssertEqual(current.permission, "notDetermined")
                XCTAssertEqual(current.device, before.device)
                let after = try await deviceStatus(endpoint, fixture: fixture, native: current)
                XCTAssertTrue(after.blank, "Accepting with zero subscriptions saved a push token.")
                app.terminate()
            }
        }
    }

    @MainActor
    private func readStatus(_ probe: XCUIElement) throws -> NativeStatus {
        probe.tap()
        let predicate = NSPredicate(format: "value CONTAINS %@", "|")
        XCTAssertEqual(XCTWaiter.wait(for: [
            XCTNSPredicateExpectation(predicate: predicate, object: probe),
        ], timeout: 5), .completed, "The app did not report its current notification settings.")
        let value = try XCTUnwrap(probe.value as? String)
        let fields = value.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        XCTAssertEqual(fields.count, 3)
        return NativeStatus(permission: fields[0], device: fields[1], digest: fields[2])
    }

    private func deviceStatus(_ endpoint: URL, fixture: Fixture, native: NativeStatus) async throws -> DeviceStatus {
        try await fetch(endpoint, method: "GET", headers: [
            "X-Native-Push-Fixture": fixture.scope,
            "X-Native-Device": native.device,
            "X-Native-Push-Digest": native.digest,
        ])
    }

    private func fetch<Response: Decodable>(
        _ endpoint: URL, method: String, headers: [String: String] = [:]
    ) async throws -> Response {
        var request = URLRequest(url: endpoint, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.httpMethod = method
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let http = try XCTUnwrap(response as? HTTPURLResponse)
        XCTAssertEqual(http.url, endpoint)
        XCTAssertEqual(http.value(forHTTPHeaderField: "X-Smaller-World-Test-Server"), "1",
                       "Start mise native-test-server in Rails before running the tests.")
        XCTAssertEqual(http.statusCode, 200, "The private Rails server could not create the fixture or find its current device.")
        return try JSONDecoder().decode(Response.self, from: data)
    }
}
