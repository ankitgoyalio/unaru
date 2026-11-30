# unaru

Unaru connects to Kite from an interactive terminal on macOS 13 or later. To
build and run from a source checkout, use Swift 6.0 or later.

```sh
swift build -c release
swift run -c release unaru auth setup
```

The setup wizard guides you through creating or selecting a Kite Connect
Application in your browser. Unaru prompts for the API key and API secret with
both inputs hidden, then saves them in macOS Keychain.

```sh
swift run -c release unaru auth login
```

If you run the built `unaru` executable directly, keep the SwiftPM resource
bundle alongside it so setup can find the wizard.
