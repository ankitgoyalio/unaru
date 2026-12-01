# Print the Kite sign-in link and accept either callback path

When browser sign-in is needed, `unaru auth login` prints the sign-in link. The operator chooses where to open the browser, so one command works on the Mac, over SSH, and through Remote Desktop. An active Kite Session can still be reused immediately. This replaces the browser launcher and `--no-browser` flag.

The running command accepts the Kite Callback URL over the existing loopback listener or through a hidden paste prompt. A paste must use the full registered URL, `http://127.0.0.1:8765/kite/callback`, with exactly one matching `state` and one non-empty Request Token. Additional query parameters are allowed. Both paths validate the same per-attempt state. The first valid callback supplies the Request Token for a single exchange. Unaru keeps the pasted URL out of terminal output and diagnostics.

The paste prompt requires an interactive terminal. If Unaru cannot listen on the registered port, an interactive attempt can continue by paste. The operator should use a browser on another device to avoid sending the callback to a different process on the Mac. With redirected stdin, an available listener can complete the attempt on its own. If terminal input closes while the listener is running, Unaru keeps waiting for the browser callback. If neither path is available, Unaru ends the attempt and tells the operator to retry from an interactive terminal or free port `8765`.

An invalid or stale paste leaves the attempt open within its original five-minute window. Control-C cancels the attempt. If Kite rejects the token exchange after a valid callback, the operator starts a fresh login.

The hidden prompt reads in noncanonical mode because macOS canonical input can discard callback URLs longer than 1,023 bytes. The process suite exercises a longer valid URL by adding a query parameter. The printed sign-in link necessarily contains the application’s public API key. Privacy checks permit the key on that line and still check the rest of the output and the Request Token.

The operator-owned Kite Connect Application and registered loopback redirect follow the existing decision. Token storage is local to the Mac running Unaru. [Operator-owned applications and loopback redirect](0001-use-operator-owned-kite-applications.md) · [Local credential and session storage](0003-store-auth-state-in-the-operators-home.md)
