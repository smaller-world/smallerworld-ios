# Agent Instructions

## Building

**Never build for the simulator. Always build for the connected physical device.**

```sh
xcodebuild -scheme smallerworld -destination "platform=iOS,id=<device-UDID>" build
```

List connected devices with `xcrun devicectl list devices` and target one whose
state is `connected`, using its hardware UDID.

## Swift conventions

- Follow the [Swift API Design Guidelines](https://www.swift.org/documentation/api-design-guidelines/).
- Use UpperCamelCase for types and lowerCamelCase for members. Preserve
  initialisms as in `baseURL`, `deviceID`, and `url`.
- Name files after their primary type.
- Prefer structs and enums. Use classes for identity, shared mutable state,
  or inheritance. Mark classes `final` unless designed for subclassing.
- Prefer `let` over `var` and keep implementation details `private` by default.

## Testing

- Use Swift Testing structs for unit tests and `final` subclasses of
  `XCTestCase` for UI tests.
- Keep one primary suite per file and name it after its subject,
  e.g. `RouteResolverTests`.
- Name tests for observable behavior. Omit the `test` prefix in Swift Testing
  and keep it for XCTest discovery.
- Parameterize tests that check the same behavior across several inputs.
