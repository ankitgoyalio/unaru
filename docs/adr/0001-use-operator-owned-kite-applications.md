# Use operator-owned Kite applications and a fixed loopback redirect

Unaru v0.1 runs on the operator’s Mac using their own [Kite Connect Application](../../GLOSSARY.md#language). Unaru exchanges the request token locally through SwiftKiteConnect, so operators can sign in without a hosted service. Operators register `http://127.0.0.1:8765/kite/callback`. [Kite Connect desktop app guidance](https://kite.trade/docs/connect/v3/apps/) · [Sign-in link and callback handling](0002-print-the-kite-sign-in-link.md) · [Local credential and session storage](0003-store-auth-state-in-the-operators-home.md)

## Consequences

- The fixed URL makes setup repeatable. Changing its port or path would require operators to update their registrations in Zerodha’s developer console.
- Before tagging v0.1, verify that Kite accepts the exact URL and returns the per-attempt value sent in `redirect_params` during an end-to-end login with an operator-owned application. [Kite Connect login flow](https://kite.trade/docs/connect/v3/user/#login-flow)
