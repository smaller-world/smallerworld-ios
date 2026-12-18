# Notification routing tests

The test signs in a fixture recipient, schedules a local notification carrying
Rails’ post URL, and terminates the app. It taps the banner through SpringBoard
and checks that the recipient lands on the correct world. Rails includes the
post fragment as a best-effort scroll target. The post can be outside the
initial page of the feed. This exercises iOS notification delivery and
cold-start routing without APNs.

The warm-start test opens Sue's World, backgrounds the app, and taps a local
notification for the fixture world. It verifies that the original scheduling
control still reports “Scheduled” after resuming and that one Back tap returns
to the worlds list.

The unit tests cover final-hop query and post-anchor preservation. They drive
the cold-start timeout and page-load bridge event directly to verify each
releases routing once, even if the other arrives later.

## One-time setup

1. Connect the Mac and iPhone to the same private Tailscale network. Enable
   MagicDNS and HTTPS certificates for the tailnet. Restrict access to the Mac’s
   HTTPS port to trusted test users and devices. The Rails test sign-in route
   bypasses authentication, so keep Funnel off.
2. Run `mise run setup:tailscale` once in each checkout. Both commands configure
   the same `DEV_HOST`.
3. Set the test iPhone's system language to English so XCTest can recognize
   the iOS notification prompt. Disable Focus and keep the phone unlocked
   while the test runs.

The test requests alert permission on first use and taps **Allow** on the
smaller world notification prompt. It also requests full alert permission if
iOS previously granted provisional authorization. Provisional notifications
are delivered quietly and cannot drive the banner tap.

If iOS already denied permission, turn on **Allow Notifications** in
**Settings > Notifications > smaller world**. If permission is granted but
banners are disabled, select **Banners** under **Alerts** in the same screen.
If the test confirms scheduling but no banner appears, check Focus and
whether Scheduled Summary is delaying delivery for the app.

## Run on a physical iPhone

1. Stop Rails `mise run dev` if it’s running. Rails development and test use the
   same localhost port 3000 and private HTTPS port 443.
2. Start your Podman machine. In the Rails checkout, run `mise native-test-server`.
   It starts PostgreSQL, builds assets, recreates `smallerworld_test` from
   fixtures, and clears `tmp/storage`. Run the Rails test suite and native
   server one at a time because they share the database and uploads.
3. In the iOS checkout, run `mise run test:ui`. Alternatively, select the
   `smallerworldUITests` scheme and your connected iPhone in Xcode, then press
   Command-U. Both use the Debug-UI test configuration, which keeps test mode
   enabled across the cold launch. The runner verifies the HTTPS
   test server and requests a fresh fixture before signing in. Run one UI test
   invocation at a time.
4. Stop the test server with Ctrl-C before running Rails `mise run dev` again.
   Reinstall a normal Debug build to use your regular development session.
   The test build uses a separate persistent WebKit data store so it can stay
   signed in through the notification launch.

For unit tests, run `mise run test` or press Command-U with the `smallerworld`
scheme selected. These tests can run with the Rails test server stopped.

Both iOS test tasks select the only connected physical iPhone automatically.
If several are connected, the runner lists their names and UDIDs. Choose one
with its exact name or hardware UDID. Quote names that contain spaces.

```sh
IOS_DEVICE='My Test iPhone' mise run test:ui
```

To keep a local default, add this to the gitignored `mise.local.toml` in the
iOS checkout.

```toml
[env]
IOS_DEVICE = "<device-UDID>"
```

Use the UDID if the name matches multiple devices.

## Future notification test candidates

These scenarios are proposals for future coverage. The current suite does
not verify them.

### Routing and recovery

- **Initial request fails.** Launch from a notification and fail the first
  page request. Verify the error stays visible, a late page-load event does
  not replay the failed target, and a subsequent tap can open another world.
  Exercise this in a coordinator test with a controlled failure.
- **The target world is already open.** Background the app while viewing
  Alice’s world, then tap a notification for another post in Alice’s world.
  Verify the world remains open and one Back action returns to the worlds
  list. This catches duplicate screens on the navigation stack.
- **Access was revoked.** Schedule a notification, revoke the recipient’s
  key before the tap, then open it. Check that private feed content stays
  hidden and the recipient can return to the worlds list. Decide which
  message to show before asserting specific copy.
- **The recipient signed out.** Sign out after scheduling and tap the
  notification. Verify the app asks for authentication without exposing
  private content or looping. Decide whether signing back in should resume
  the pending destination.

### Scenarios that would expand the current scope

- **Exact post visibility.** Scrolling to the post is currently best effort.
  If it becomes guaranteed, place a uniquely named post beyond the first
  feed page and verify its body is visible after the tap without scrolling.
  A matching world heading alone cannot establish this.
- **Remote delivery through APNs.** A separate opt-in device check could
  trigger a real Rails push to a dedicated test recipient, verify delivery
  of that specific notification, and tap it to confirm the destination.
  This would exercise token registration, payload delivery, and routing
  together. It requires APNs credentials and an isolated test device token.

## Invitation permission and APNs registration

`mise run test:push` runs one ordered test on a physical iPhone. The first
invitation is accepted with its visible subscription cleared. The world must
open, iOS must stay at `notDetermined`, and the current Rails device must have
a blank token. The second invitation is fresh. The test leaves one subscription
selected, accepts, taps **Allow** in the iOS alert, and checks that the world
opens, iOS reports `authorized`, and Rails saved the exact APNs callback token
on the recipient's current device. The test compares a digest server-side and
does not send a push.

### Sign and run

1. On the Apple Developer team used for Debug-UI, register the explicit app
   ID `club.smallerworld.ios.pushtests` with **Push Notifications** enabled.
   Provision it for development with the test iPhone included and verify that
   its profile grants `aps-environment = development`. Register and provision
   `club.smallerworld.ios.pushtests.notificationservice` for the embedded
   extension. Install the profiles and development certificate in Xcode.
2. Configure `DEV_HOST` in both checkouts with `mise run setup:tailscale`.
   Coordinate with anyone using the Rails test database before starting
   `mise native-test-server` in the Rails checkout. That command recreates
   the test database and clears test uploads. Keep the server on private
   Tailscale HTTPS with Funnel off.
3. Connect and unlock the physical iPhone. Enable Developer Mode, use English
   for the system alert, and ensure the phone can reach both the private server
   and APNs. From the iOS checkout, run:

   ```sh
   mise run test:push
   ```

   If multiple physical iPhones are connected, set `IOS_DEVICE` to the exact
   device name or hardware UDID. The app is named **smaller world push test**.

If Xcode picks the wildcard profile, set `PUSH_TEST_PROFILE_UUID` to the UUID
of the installed development profile for the test app. This selects it for the
main app target while the extension and test runner use automatic signing.

```sh
PUSH_TEST_PROFILE_UUID='<profile UUID>' mise run test:push
```

### Repeat runs

The ordered test begins by checking that iOS reports `notDetermined` and that
the current device has a blank token in the Rails test database. Plan to start
a fresh native test server database for a repeat run, once coordinated. Turning
off notifications in Settings yields `denied`. If iOS retains the permission
decision for the installed identity, provision a fresh explicit ID under the
test prefix and provision the matching extension. For example:

```sh
PUSH_TEST_APP_ID=club.smallerworld.ios.pushtests.run2 mise run test:push
```

The runner does not reset iOS notification authorization.
