# Use operator-owned Kite applications and a fixed loopback redirect

Unaru v0.1 runs on the operator’s Mac using their own [Kite Connect Application](../../GLOSSARY.md#language). Unaru will keep the application credentials and the session’s access token in macOS Keychain and exchange the request token locally through SwiftKiteConnect, so operators can sign in without a hosted service. Operators will register `http://127.0.0.1:8765/kite/callback` and sign in through their default browser, which returns the request token to Unaru over loopback. [Kite Connect desktop app guidance](https://kite.trade/docs/connect/v3/apps/)

## Consequences

- The fixed URL makes setup repeatable. Changing its port or path would require operators to update their registrations in Zerodha’s developer console.
- Before tagging v0.1, verify that Kite accepts the exact URL and returns the per-attempt value sent in `redirect_params` during an end-to-end login with an operator-owned application. [Kite Connect login flow](https://kite.trade/docs/connect/v3/user/#login-flow)
