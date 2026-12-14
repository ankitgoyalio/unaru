# macOS release acceptance

Before tagging a release, run this checklist on the candidate with an
operator-owned Kite Connect Application. Acceptance applies to the candidate
recorded in the result. [Issue #7](https://github.com/ankitgoyalio/unaru/issues/7#issuecomment-7298981230)
records the earlier Keychain flow.

## Verify Auth

Use an interactive macOS login with a browser on the same Mac. A dedicated macOS
user and a dedicated operator-owned Kite Connect Application isolate the run
from your regular setup. If you reuse either, make sure any saved Unaru
credentials can be replaced and the application's Kite Session can be revoked.
Stop screen recording, terminal recording, and browser network capture before
setup and sign-in.

1. Check out the release candidate. Record `git rev-parse HEAD`,
   `sw_vers -productVersion`, and `swift --version`. Build from source with
   `swift build -c release` and run `.build/release/unaru auth --help` from
   the checkout, as in the [README](../README.md).
2. Begin signed out. Run `.build/release/unaru auth status` and confirm that it
   says `Signed out`. If rerunning with a saved session for the acceptance
   application, use `.build/release/unaru auth logout` to clear it before setup.
   Resolve any unconfirmed logout before proceeding.
3. Run `.build/release/unaru auth setup`. In **My Apps**, save the exact Redirect
   URL `http://127.0.0.1:8765/kite/callback` on the acceptance application, or
   verify that Kite already saved that exact value. On a rerun, confirm
   replacement for the acceptance credentials. Verify both entries are hidden
   and setup confirms the save to `~/.unaru/.env`. Verify the directory mode is
   `700` and the file mode is `600` using file metadata.
4. Run `.build/release/unaru auth login` and open the printed link in the browser.
   Confirm the browser displays `Kite sign-in callback received. Return to your
   terminal.` at the registered loopback address and that the CLI prints
   `Signed in as <user ID>.`. The listener serves that callback message only
   after it receives a request token and an exact match for the fresh `state`
   sent in `redirect_params`. Use that message as evidence that Kite returned
   the matching value. [Kite Connect login flow](https://kite.trade/docs/connect/v3/user/#login-flow)
5. In a separate command invocation, run `.build/release/unaru auth status`.
   Confirm exit code 0 and compare the user ID shown by login and status with the
   expected Zerodha user ID privately.
6. Immediately run `.build/release/unaru auth logout`. Confirm exit code 0
   and `Signed out of Kite.`. Run status again and confirm it reports
   `Signed out` with a nonzero exit code. Run logout again and confirm it exits
   0 and says `No Kite Session is saved.`. Credentials stay in `~/.unaru/.env`,
   so the next run can use the same acceptance application. If a run fails
   after login, clean up with logout. Retry logout if Kite cannot confirm it.
7. Repeat login with a browser on another device and no tunnel. Copy the full
   callback URL from the browser address bar and paste it into the same Unaru
   terminal. Confirm the paste is hidden and the CLI reports sign-in success.
   Run status again and keep the session active for the read checks below.

In Fish, run `echo $status` immediately after each command whose exit code you
want to record. In Bash or Zsh, use `echo $?`.

## Verify read commands

With the candidate's Kite Session active, run the smoke check from the checkout.
It verifies terminal output and JSON schemas for holdings (summary and details),
positions, funds, and orders, and checks that the session file stays unchanged.
It prints only pass/fail results and exits nonzero on a failure.

```sh
swiftc -swift-version 6 Tests/UnaruTests/Support/*.swift scripts/check-live-reads.swift -o .build/check-live-reads
.build/check-live-reads .build/release/unaru
```

In your private terminal, compare representative results with Kite using the
[read commands in the README](../README.md#view-available-funds-and-used-margin).
For Holdings, compare symbol, exchange, quantity, and T1 quantity. For
Positions, compare the net view. For Funds, compare available funds and used
margin by segment. For Orders, compare today's order IDs, statuses, and filled
quantities. If a view is empty, confirm it is also empty in Kite and record that
the check used an empty view. Run `auth status` again to confirm the session is
still active, then run `auth logout` to clean up.

## Record the outcome

Record the date, candidate commit SHA, release executable SHA-256
(`shasum -a 256 .build/release/unaru`), macOS and Swift versions, and a pass,
fail, or pending result for each row. Include observed exit codes where
applicable and a short sanitized description for any failed or pending step.

| Check | Evidence to record |
| --- | --- |
| Source build | Release build exit code and Auth help listing all four commands |
| Setup | Exact registered Redirect URL, hidden entry for both credentials, and `.env` save and owner-only permissions confirmed |
| Browser login | Callback accepted at the registered loopback address, matching per-attempt state confirmed by the callback page, and CLI sign-in exit code |
| Pasted callback | Hidden input from a browser on another device and CLI sign-in exit code |
| Live status | Exit code and whether both login and status matched the expected Zerodha user ID |
| Logout | First logout exit code and confirmation, subsequent signed-out status and its nonzero exit code, and repeated logout exit code |
| Read commands | Smoke check summary and exit code, private comparisons with Kite, and active status after the checks |

Use the bare registered Redirect URL in the record. Keep API credentials,
Zerodha sign-in details, user IDs, tokens, and the per-attempt value out of the
record. Omit account rows, full browser URLs, screenshots, and raw browser or
terminal logs. Post the sanitized result in the GitHub issue tracking live
acceptance for this candidate. If the release has no acceptance issue, create
one and include the candidate commit SHA. Keep the release gate open while any
check is pending or failing.
