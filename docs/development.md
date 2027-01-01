# Development standards

## Build and run

Use a Mac with Xcode 16 or later and an iOS 17 or newer simulator runtime. The repository includes the generated Xcode project and the local Swift package. You can run the app in Simulator without a signing team, server or credentials.

1. Open `Mothership.xcodeproj` and choose the **Mothership** scheme.
2. Select an iPhone simulator and press **⌘R** to run the app.
3. Check that the welcome screen shows a version and build number. Include both when reporting a problem.
4. Press **⌘U** to run the core tests on the selected simulator.

From the repository root, run the same checks as GitHub Actions with these commands.

```sh
swift test --package-path Packages/MothershipCore
xcodebuild -project Mothership.xcodeproj -scheme Mothership \
  -destination 'generic/platform=iOS Simulator' build
```

The first command runs the package tests on macOS. The second compiles the iPhone app without booting a simulator.

## Update the Xcode project

Edit [project.yml](../project.yml) for changes to targets, dependencies or build settings. After editing the spec or adding, moving or removing app files, regenerate the project from the repository root with [XcodeGen](https://github.com/yonaskolb/XcodeGen) 2.49.0.

```sh
xcodegen generate
git diff -- Mothership.xcodeproj
```

Commit the generated project changes with the files or settings that prompted them. Keep personal signing settings out of the project.

## Swift and project structure

Target iOS 17 or later with Swift 6 and SwiftUI. Keep service clients and business logic in the `MothershipCore` package. Views display state and pass user actions to the model.

Keep API quirks inside the service client. Document the server version and the reason for any workaround. If you propose a dependency, explain what it adds beyond the platform frameworks and include its licence.

## Connections and privacy

- Store credentials in Keychain. Keep tokens out of URLs, logs, fixtures, and screenshots.
- Check the service's identity before sending credentials. Send them only to addresses the user approved. Repeat the check when the network changes.
- Keep certificate checks in place. Never send credentials over plain HTTP to a public address.
- `SecretPolicy` provides an address and tunnel check for future transports. It does not send requests or verify service identity. Transports must call it before sending, including for credential-free probes.
- Document each new external destination and what data leaves the device. Keep analytics and tracking off by default.
- Ask for confirmation before destructive actions. If the connection drops after a command leaves the phone, check the result before offering a retry. Never replay an uncertain write automatically.

## Weak connections

Show the last successful reading with its timestamp when it's safe to cache. Treat a missing response as unknown. An unreachable server and an empty queue mean different things.

Give the open screen priority over background refreshes and artwork. Share identical reads, cancel work nobody needs, and slow polling after repeated failures.

Apply independent results as they arrive. If a queue refresh succeeds while the library request times out, show the new queue and mark the library data as stale.

## Test a change

Use deterministic fixtures and a controlled clock for time-sensitive behaviour. Include a regression test for a bug fix when practical.

For a service integration, cover identification, authentication, successful responses, and failures. For writes, simulate a lost response and assert that the client sends the command once.

Keep the default test suite offline. Run live tests only against a disposable instance with test credentials. Report the service version and which actions you exercised.

For documentation changes, check relative links and preview the affected pages. Keep instructions aligned with what readers can build from the branch.
