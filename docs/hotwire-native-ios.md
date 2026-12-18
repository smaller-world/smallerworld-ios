# Hotwire-Native iOS — Nuances & Gotchas

Notes on the parts of [`hotwire-native-ios`](https://github.com/hotwired/hotwire-native-ios) that aren't obvious from the public API but matter for this app. Source paths refer to that repo (cloned at `~/Projects/hotwire-native-ios`).

## Architecture: two sessions, two webviews

`Navigator` owns **two** `Session` instances, each with its own `WKWebView`:

- `session` — drives the main navigation stack (the root `UINavigationController`).
- `modalSession` — drives the modal navigation stack (a separate `UINavigationController` that gets `present()`ed when needed).

`Navigator.activeWebView` switches between them based on whether a modal is currently presented:

```swift
// Source/Turbo/Navigator/Navigator.swift
public var activeWebView: WKWebView {
    if activeNavigationController == rootViewController {
        return session.webView
    }
    return modalSession.webView
}

// Source/Turbo/Navigator/NavigationHierarchyController.swift
var activeNavigationController: UINavigationController {
    navigationController.presentedViewController != nil
        ? modalNavigationController
        : navigationController
}
```

Implications:

- **Any** presented modal flips `activeWebView` to `modalSession.webView` — even a custom non-`Visitable` view controller (e.g. our QR scanner). Hotwire only checks `presentedViewController != nil`; it doesn't care what the modal *is*.
- `modalSession` is created once in `Navigator.init` and **never reset on modal dismissal**. Its `webView` retains whatever URL it last loaded across modal open/close cycles. So if a modal showed `/foo` and got dismissed, then later a custom-controller modal (scanner, picker, etc.) is presented, `activeWebView.url` reads as `/foo` — stale leftover from the previous modal. (Search `Source/Turbo/Navigator/Navigator.swift` for `modalSession =` — the only reassignment is on webview-process termination recovery.)

**Lesson:** never trust `activeWebView.url` if any modal is currently presented, especially a non-Visitable one.

## `path-configuration.json` shapes routing

Path properties drive the routing decisions HotwireNative makes for each visit proposal. The relevant keys we use:

| Property | Effect |
|---|---|
| `presentation: "replace_root"` | The match clears the main nav stack and becomes the root. Used for `/home`, `/session/new`. |
| `context: "modal"` | Visit is routed to `modalSession` and presented via `modalNavigationController`. |
| `pull_to_refresh_enabled: false` | Disables PTR on the visitable view. |
| `interactive_content_pop_gesture_enabled: false` | Disables iOS swipe-back gesture on the visitable. **Nothing to do with routing decisions** — purely a VC gesture flag. Don't confuse with `unroutable`. |
| `unroutable: true` | App-specific marker (we set this, not HotwireNative). Read in `SceneController.routeSegments` to skip a depth during incremental routing. |
| `view_controller: "..."` | Identifier the `NavigatorDelegate.handle` switch matches against to return a custom VC via `acceptCustom`. |
| `query_string_presentation: "replace"` | Makes same-path visits that differ only by query string **replace in place** instead of pushing. Required on any page that uses query params as a filter (e.g. `/worlds/{key}?post_type_id=…`). See below. |

### `query_string_presentation` and filter query params

`NavigationHierarchyController.pushOrReplace` decides push-vs-replace, and its first check is `visitingSamePage`, which calls `URL.isSameLocation(as:pathProperties:)` on the current top VC's **`initialVisitableURL`**:

```swift
func isSameLocation(as url: URL, pathProperties: PathProperties) -> Bool {
    switch pathProperties.queryStringPresentation {
    case .replace: return path == url.path                       // query ignored
    case .default: return path == url.path && query == url.query // query compared
    }
}
```

Default is `.default`, so query strings are compared. Two traps stack up:

1. It compares `initialVisitableURL` — the URL the VC was **created** with — not the currently displayed URL. A filter query applied client-side after load (e.g. selecting a post type) never updates `initialVisitableURL`, so it won't match a later visit carrying that query.
2. When a **modal redirects to a default-context page** (form submit → 302 back to the world page), Hotwire sets a modal-context-replacement flag; if `visitingSamePage` is false it falls through to `pushViewController`.

Together: submitting a modal that redirects back to `/worlds/{key}?post_type_id=X` **pushes a duplicate** world page instead of reloading the one already on the stack, because the query didn't match `initialVisitableURL`.

Fix: set `query_string_presentation: "replace"` on filter-query pages. `isSameLocation` then compares path only → `visitingSamePage` is true → `replaceLastViewController` fires first (before the push branch), replacing in place. This is exactly the use case the `QueryStringPresentation.replace` enum documents ("query strings as a way to filter results … without adding onto the backstack"). Any other page that filters via query params needs the same property.

This applies to **both stacks**: `pushOrReplace` runs the same `visitingSamePage` check whether it's operating on `navigationController` (main) or `modalNavigationController` (modal). The modal case: on `/posts/new`, changing the post type applies `?post_type_id=…` client-side (so the new-post VC's `initialVisitableURL` stays query-less); saving a nested `edit_post_type` modal redirects back to `/posts/new?post_type_id=…`, and without `query_string_presentation: "replace"` it pushes a duplicate `/posts/new` onto the modal stack. Set the property on `/posts/new` (and `/posts/{id}/edit`, which shares the rule).

## Visit lifecycle: `requestDidFinish` vs `visitDidComplete`

A single Turbo JS-driven visit fires these stages in order:

```
visitStarted
visitRequestStarted
visitRequestFinished   ← Visit.finishRequest() → Session.sessionDidFinishRequest
                                              → NavigatorDelegate.requestDidFinish(at:)
visitRequestCompleted
visitRendered          ← Visit.complete() → SessionDelegate.visitDidComplete
visitCompleted         ← page is now actually displayed; webView.url updates here
```

`requestDidFinish(at:)` (the only "something landed" callback exposed on `NavigatorDelegate`) fires when the **HTTP response** arrives — *before* the page is rendered. The underlying `WKWebView.url` doesn't update until `visitRendered`/`visitCompleted`, one render cycle later.

**Lesson:** inside `requestDidFinish(at: url)`, the `url` parameter is the URL of the visit that just finished. **Use it instead of `activeWebView.url`** when deciding the next routing step. The webview is still painting the previous page.

### Also: `finishRequest` is called on cancellation

```swift
// Source/Turbo/Visit/JavaScriptVisit.swift
override func cancelVisit() {
    log("cancelVisit")
    bridge.cancelVisit(withIdentifier: identifier)
    finishRequest()   // ← still calls our delegate!
}
```

So every cancelled visit *also* fires `requestDidFinish`. If your delegate re-issues a route based on stale state, you can get a runaway cancel→re-route→cancel loop. Using the URL parameter (which is the URL of the cancelled visit, i.e. the logical "where we are") instead of `activeWebView.url` keeps the chain coherent.

### Why not hook a later callback?

`visitDidComplete` / `visitDidRender` are not exposed on `NavigatorDelegate` — only the internal `SessionDelegate`/`VisitDelegate`. Reaching them requires subclassing or a custom delegate shim. Not worth it: for routing decisions, the logical URL hop (`requestDidFinish`'s `url` param) is exactly the right signal; waiting for paint adds latency without changing the answer. Reach for render-time callbacks only if you need pixel-accurate timing (animations, screenshots, layout measurements).

## `dismiss(animated:)` and CATransaction

```swift
// DOES NOT WORK as expected:
CATransaction.begin()
CATransaction.setCompletionBlock { /* runs immediately, before dismiss completes */ }
controller.dismiss(animated: true)
CATransaction.commit()
```

`dismiss(animated:)` runs its animation in its **own internal** CATransaction. The outer transaction we begin/commit has no animations of its own, so its completion fires synchronously at commit time — before the modal is actually gone.

**Lesson:** use `dismiss(animated:completion:)` instead. The completion handler genuinely fires after dismissal finishes.

This matters especially with the modal-session quirk above: if you route immediately after a wrapped-but-not-really-awaited dismiss, the modal is still presented, `activeWebView` still resolves to `modalSession.webView`, and you read its stale URL.

## Same-origin redirects on visits

The main and modal sessions each have their own web view. Even after `/worlds` loads, the first modal can still be a `ColdBootVisit`.

For example, `/worlds/{key}/key_grants/new` opens a modal. If the server redirects to `/worlds/{key}`, Hotwire dismisses the modal and routes the world page on the main stack. This works on the first tap and on subsequent taps as of [171e087](https://github.com/smaller-world/hotwire-native-ios/commit/171e087).

### How Hotwire chooses a stack

| Source → destination | ColdBootVisit | JavaScriptVisit |
| --- | --- | --- |
| Main → main | Follow inline | Replace the current main screen |
| Modal → modal | Follow inline | Replace the current modal screen |
| Modal → main | Dismiss the modal, then route on main | Same |
| Main → modal | Pop the source and present the modal, unless the source is the root | Pop the source and present the modal |

A cold boot at the main root follows the redirect inline even if the destination is modal. Canceling the root load would leave a blank screen underneath the sheet.

For a cold boot, `Session` looks up the destination's path properties and asks `Navigator` whether to switch stacks. If so, it cancels the original load and sends a native `.replace` proposal to `session(_:didProposeVisit:)`. The destination session fetches the page. There's no JavaScript `visitProposed` message for this handoff.

Use `proposal.isRedirect` to recognize both paths. Turbo sets `options.response.redirected` on a JavaScript redirect. A cold boot redirect has no response attached to the proposal.

### Preserving Back after a modal redirects to main

The redirect's `.replace` action would replace the main stack's top screen. If that's `/worlds`, the user would lose the way back to the world list.

[RouteCoordinator.handle(proposal:from:)](../smallerworld/Routing/RouteCoordinator+NavigatorDelegate.swift) rejects the replacement and schedules a fresh `.advance` on the next main queue turn when all three conditions hold.

- The action is `.replace`.
- The destination context is `.default`.
- The main stack's top URL has `presentation: replace_root`, as checked by `RouteResolver.isRootPath`.

The context check matters because the guard inspects the main stack even when a modal is visible. Without it, a modal-to-modal redirect back to `/posts/new` could push a duplicate screen on the modal stack.

Note the pop-to-matching-VC logic in `routeTowardsTargetURL` does **not** help here: it only runs when `targetURL` is set (notifications / universal links / QR scans) and only inspects/pops the main `rootViewController` — it has no modal-stack awareness. An in-app form redirect is a plain Turbo proposal handled entirely by `handle(proposal:)`.

## `requestDidFinish`'s `url` source

```swift
// Source/Turbo/Navigator/Navigator.swift
public func sessionDidFinishRequest(_ session: Session) {
    guard let url = session.activeVisitable?.initialVisitableURL else { return }
    Task { @MainActor in
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies()
        HTTPCookieStorage.shared.setCookies(cookies, for: url, mainDocumentURL: url)
        delegate?.requestDidFinish(at: url)
    }
}
```

A few things to note:

- The `url` is the **initial** visitable URL (i.e. the URL the visit was *started* with), not necessarily the final rendered URL after redirects. For a `/world_key_grants/{token}` → `/worlds/…` redirect, `requestDidFinish` fires with `/world_key_grants/{token}` for the original visit, then again (after the redirect proposal re-routes) with the redirect destination.
- Both sessions (main and modal) call into the same delegate. The delegate doesn't know which session originated the call without checking. If that matters, you can inspect `navigator.session` vs `navigator.modalSession`.
- The dispatch is hopped through a `Task { @MainActor in … }` for cookie sync. That's an additional async hop between Hotwire's internal "request finished" and our delegate firing — usually negligible but means the delegate is not strictly synchronous with the visit lifecycle.

## Useful entry points in the source

When in doubt, these are the highest-signal files to read:

- `Source/Turbo/Navigator/Navigator.swift` — public API, session ownership, `SessionDelegate` glue.
- `Source/Turbo/Navigator/NavigationHierarchyController.swift` — modal vs main stack decisions, presentation context logic.
- `Source/Turbo/Navigator/NavigatorDelegate.swift` — the consumer-facing delegate protocol (limited surface).
- `Source/Turbo/Session/Session.swift` — visit ownership per session, `topmostVisitable` / `activeVisitable`.
- `Source/Turbo/Visit/Visit.swift` — `finishRequest()` vs `complete()` distinction.
- `Source/Turbo/Visit/JavaScriptVisit.swift` — the Turbo JS bridge events (`visitRequestFinished`, `visitRendered`, `visitCompleted`) mapping to `Visit` methods.
