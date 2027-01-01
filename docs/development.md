# Development standards

## Swift and project structure

Target iOS 17 or later with Swift 6 and SwiftUI. Keep service clients and business logic in the `MothershipCore` package. Views display state and pass user actions to the model.

Keep API quirks inside the service client. Document the server version and the reason for any workaround. If you propose a dependency, explain what it adds beyond the platform frameworks and include its licence.

## Connections and privacy

- Store credentials in Keychain. Keep tokens out of URLs, logs, fixtures, and screenshots.
- Check the service's identity before sending credentials. Send them only to addresses the user approved. Repeat the check when the network changes.
- Keep certificate checks in place. Never send credentials over plain HTTP to a public address.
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
