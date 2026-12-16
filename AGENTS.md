# Agent Instructions

## Building

**Never build for the simulator. Always build for the connected physical device.**

```sh
xcodebuild -scheme smallerworld -destination "platform=iOS,id=<device-UDID>" build
```

List connected devices with `xcrun devicectl list devices` and target one whose
state is `connected`, using its hardware UDID.
