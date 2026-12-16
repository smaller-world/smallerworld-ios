# smallerworld-ios

smaller worlds, on your iOS device!

## configure the debug host

Connect the Mac and iPhone to the same tailnet. On the Mac running the
development server, run `mise setup:tailscale` from this checkout. This reads
the Mac’s Tailscale hostname and sets `DEV_HOST` in the ignored
`Local.xcconfig`. Rerun it if the hostname changes.

For a different HTTPS server, set the hostname manually in `Local.xcconfig`
at the project root, without a scheme or path.

```xcconfig
DEV_HOST = dev.example.com
```

Make sure the server is reachable over HTTPS from the iPhone, then rebuild
the Debug app. For universal links, enable Developer Mode and Associated
Domains Development on the device.
