# unaru

Unaru connects to Zerodha's Kite Connect API. It requires macOS 13 or later and
Swift 6.0 or later to build. Sign in with a browser on the Mac or paste the
callback URL from a browser on another device.

## Build from source

Once the v0.1 release is tagged, check out the tag and build with Swift Package
Manager. For a pre-release acceptance run, use the release candidate commit
instead of the tag.

```sh
git clone https://github.com/ankitgoyalio/unaru.git
cd unaru
git checkout --detach v0.1
swift --version
swift build -c release
.build/release/unaru auth --help
```

Run the commands below from the checkout. If you copy the executable elsewhere,
keep the SwiftPM resource bundle `Unaru_Unaru.bundle` alongside it so setup can
find the wizard.

## Set up and sign in

```sh
.build/release/unaru auth setup
```

The wizard opens the [Kite Connect developer console](https://developers.kite.trade/)
and guides you through creating or selecting your own Kite Connect Application
under **My Apps**. The free Personal API plan is sufficient for Unaru auth.
Set or verify the exact Redirect URL `http://127.0.0.1:8765/kite/callback`.
[Zerodha's application setup guide](https://support.zerodha.com/category/trading-and-markets/general-kite/kite-api/articles/how-do-i-sign-up-for-kite-connect)

Enter the API key and API secret at Unaru's hidden prompts. Unaru saves them in
`~/.unaru/.env`, shared across worktrees for your macOS user. Setup asks before
replacing saved credentials. If a Kite Session is still saved, run logout before
replacing the credentials.

```sh
.build/release/unaru auth login
```

Open the printed link and complete Zerodha sign-in within five minutes. On the
Mac running Unaru, the browser normally delivers the callback automatically.
Return to the terminal to see your Zerodha user ID. Press Control-C to cancel.
If you already registered the exact Redirect URL, you can start with login and
enter credentials when prompted. Login checks a saved session with Kite first
and reuses it if active.

If you previously used a Keychain-based build, enter your existing Kite Connect
Application credentials again when prompted. Unaru stores the new session in
`~/.unaru/access-token`.

### Set up `.env` manually

If you already have a Kite Connect Application registered with the callback
above, create `~/.unaru` with permissions `700` and `~/.unaru/.env` with
permissions `600`. Edit the file locally and enter one assignment per line.

```dotenv
KITE_API_KEY=your_api_key
KITE_API_SECRET=your_api_secret
```

Use literal values without quotes. Unaru accepts blank lines and lines starting
with `#`. The credentials and session files contain plaintext secrets, so keep
them in your private home directory.

### Sign in from another device

Run `unaru auth login` in an interactive terminal on the Mac, including over
SSH. Open the printed link on the other device and complete sign-in. If the
callback page fails to load, copy the full URL from the browser address bar and
paste it into the same running Unaru terminal. Press Return to submit it. The
terminal hides what you paste. Keep both URLs private.

If Unaru can’t listen on port 8765, use the same paste flow with a browser on
another device. In a terminal with redirected stdin, sign-in requires a
loopback callback. An SSH tunnel can forward port 8765 from the browser device
to the Mac running Unaru for automatic delivery. Run this on the browser device
and run `unaru auth login` in the resulting SSH session.

```sh
ssh -o ExitOnForwardFailure=yes -L 127.0.0.1:8765:127.0.0.1:8765 user@mac-host
```

## Check status and sign out

```sh
.build/release/unaru auth status
.build/release/unaru auth logout
```

Status checks with Kite on each invocation with a saved session. An active session
prints the Zerodha user ID and exits successfully. A signed-out or rejected
session exits with an error and directs you to sign in. If verification fails
because Kite is unavailable, the saved session is kept so you can retry.

Logout revokes the Kite Session and clears the access token. It also clears an
already invalid session, and it succeeds if you are already signed out. If Kite
cannot confirm logout, Unaru keeps the token so you can retry. The application
credentials stay in `~/.unaru/.env` for the next login.

## View Available Funds and Used Margin

```sh
.build/release/unaru funds
.build/release/unaru funds --json
```

Both modes use your saved Kite Session. The table lists Segment, Enabled,
Available Funds, and Used Margin, with at least two decimal places for amounts.
Equity appears first. Commodity follows when Kite returns it. Disabled segments
show their reported balances.

With `--json`, stdout contains an array in the same order with the following
fields per segment. Amounts retain Kite's numeric values independently of table
formatting.

| Field | JSON type | Meaning |
| --- | --- | --- |
| `segment` | String | `equity` or `commodity` |
| `enabled` | Boolean | Whether Kite reports the segment as enabled |
| `availableFunds` | Number | Net trading balance reported by Kite |
| `usedMargin` | Number | Total margin used, reported as `utilised.debits` by Kite |

On failure, the command exits nonzero, leaves stdout empty, and writes a
sanitized diagnostic to stderr. If the session is missing or rejected, run
`unaru auth login`.

## View Net Positions

```sh
.build/release/unaru positions
.build/release/unaru positions --json
```

The command uses your saved Kite Session to read Net Positions in Kite's
returned order, including zero-quantity rows with reported P&L. The table and
JSON array contain the same rows and fields.

| Table column | JSON field | JSON type | Meaning |
| --- | --- | --- | --- |
| Symbol | `tradingSymbol` | String | Trading symbol reported by Kite |
| Exchange | `exchange` | String | Exchange reported by Kite |
| Product | `product` | String | Trading product reported by Kite |
| Qty | `quantity` | Integer number | Signed net quantity |
| Avg Price | `averagePrice` | Number | Average price reported by Kite |
| Last Price | `lastPrice` | Number | Last traded price |
| P&L | `pnl` | Number | Profit or loss reported by Kite |

The table shows prices and P&L with at least two decimal places. JSON keeps
those values numeric and preserves their precision independently of the table.
An empty net view exits successfully and prints `No net positions found.` or
`[]` with `--json`.

Failures exit nonzero with empty stdout and a diagnostic on stderr. If the
session is missing or Kite rejects it, run `unaru auth login` and try again.
The command leaves your saved session intact.

## View Equity Holdings

```sh
.build/release/unaru holdings
.build/release/unaru holdings --json
.build/release/unaru holdings --details
.build/release/unaru holdings --details --json
```

Each command uses your saved Kite Session to fetch your Equity Holdings. The
default output is a table. With `--json`, stdout contains a JSON array with
exactly these seven fields per Equity Holding.

| Field | JSON type | Meaning |
| --- | --- | --- |
| `tradingSymbol` | String | Trading symbol reported by Kite |
| `exchange` | String | Exchange reported by Kite |
| `quantity` | Integer number | Quantity reported by Kite |
| `t1Quantity` | Integer number | Quantity awaiting settlement |
| `averagePrice` | Number | Average buy price |
| `lastPrice` | Number | Last traded price |
| `pnl` | Number | Profit or loss reported by Kite |

All seven fields are present and non-null. Use `--details` to see the summary
and additional Kite fields for each holding in the terminal. Combine
`--details` with `--json` to add these fields to each JSON array element.

| Field | JSON type | Meaning |
| --- | --- | --- |
| `isin` | String | International Securities Identification Number |
| `dayChange` | Number or null | Daily price change in currency units |
| `dayChangePercentage` | Number or null | Daily price change in percentage points |
| `collateralQuantity` | Integer number | Quantity used as collateral |
| `collateralType` | String or null | Type of collateral |
| `authorisedQuantity` | Integer number | Quantity authorised for sale |
| `authorisedDate` | String or null | Sale authorisation timestamp as supplied by Kite |
| `authorisation` | Object or null | Transfer types mapping to objects keyed by Kite timestamp, with integer authorised quantities as values |
| `mtf` | Object or null | Margin Trading Facility details |

When present, `mtf` has five numeric fields. The `quantity` and `usedQuantity`
fields are integers. The `averagePrice`, `value`, and `initialMargin` fields are
numbers. All detailed fields are present in detailed JSON. An unavailable
optional field is `null`, including a blank collateral type from Kite. A
reported zero stays numeric.

An empty account exits successfully and prints `[]` in either JSON mode or
`No equity holdings found.` in either terminal mode. On failure, the command
exits nonzero, leaves stdout empty, and writes a sanitized diagnostic to stderr.

## View today's Orders

```sh
.build/release/unaru orders
.build/release/unaru orders --json
```

`orders` uses your saved Kite Session to fetch today's order book. The terminal
table and JSON array contain the same Orders in the sequence Kite returns them.
Placement times and statuses appear as supplied by Kite. Table quantities omit
unnecessary trailing zeros.

| Table column | JSON field | JSON type | Meaning |
| --- | --- | --- | --- |
| Order ID | `orderID` | String | Order identifier |
| Placement Time | `orderTimestamp` | String | Placement timestamp |
| Symbol | `tradingSymbol` | String | Trading symbol |
| Exchange | `exchange` | String | Exchange |
| Side | `transactionType` | String | Buy or sell side reported by Kite |
| Status | `status` | String | Current status reported by Kite |
| Qty | `quantity` | Number | Requested quantity |
| Filled Qty | `filledQuantity` | Number | Filled quantity |

An empty order book exits successfully and prints `No orders found for today.`
in the terminal or `[]` with `--json`. On failure, the command exits nonzero
with empty stdout and a diagnostic on stderr. If your session is missing or
Kite rejects it, run `unaru auth login`.

## Development checks

Run these checks from the package root on macOS. The Swift and CLI process
suites use the same Auth callback port, so run them in sequence. The process
suite builds a disposable CLI with Kite fixtures and temporary Auth state.

```sh
swift test
python3 Tests/AuthProcess/run.py
python3 Tests/WizardTemplate/test_write_env.py
```

The macOS CI job runs these checks in that order. For one command's process
fixtures, use `python3 Tests/AuthProcess/run.py -k holdings` or substitute the
command name.

### Author a setup wizard

Copy the [repository wizard template](scripts/wizard-template.sh) and replace the
example stages in `run_wizard`. The template is adapted from the installed
`wizard` skill.

Use an existing, trusted directory for `ENV_FILE` and run one writer per file
at a time. The template rejects symlink destinations, including dangling
links, and atomically replaces regular dotenv files with mode `0600`. A failed
update removes the temporary file and preserves the previous file.

### Inspect the pinned Kite SDK

Read the `swiftkiteconnect` pin in [`Package.resolved`](Package.resolved) for
the exact SDK revision. Run `swift package resolve` to populate
`.build/checkouts/swiftkiteconnect`, then inspect its `Sources/KiteConnect/`
directory. If SwiftPM reports that the SDK revision differs from its previously
recorded fingerprint, retry with a worktree-local security directory and the
resolved dependency versions:

```sh
swift build --security-path .build/security --only-use-versions-from-resolved-file
```

Use the same flags with `swift test` or a release build when the fingerprint
error affects those commands. The process runner already uses `.build/security`.

### Lint comments and format Swift code

Keep implementation decisions in [ADRs](docs/adr/). The comment check allows
existing comments at their current paths and rejects new or edited comments.
Deleting a comment removes its allowance when the change merges. The rule
exempts valid Swift file headers, shell shebangs, the SwiftPM tools-version
directive, and `.gitignore` comments.

Set up the comment checker from the package root and run the local checks:

```sh
python3 -m venv .build/comment-lint
.build/comment-lint/bin/python -m pip install -r scripts/comment-lint-requirements.txt
python3 scripts/check-swift-headers.py
.build/comment-lint/bin/python scripts/check-comments.py --base origin/main
swiftformat --lint Package.swift Sources Tests
```

To audit existing comments, run `.build/comment-lint/bin/python scripts/check-comments.py --inventory`.
Read each comment alongside the code. Remove redundant or outdated comments,
move decision rationale to [ADRs](docs/adr/), and track unresolved work in
[GitHub Issues](docs/agents/issue-tracker.md).

For a strict check, run the checker without `--base` or `--inventory`.
CI uses the PR base commit or the pre-push commit on `main`. The checker covers
Swift, Python, shell scripts and hooks, YAML comments, literal shell blocks in
GitHub workflows, and comments in lint configuration files.

Swift files in `Sources` and `Tests` start with the following header and a blank
line. Use the actual filename, author, and creation date (`YYYY/MM/DD`) and
the copyright notice from [LICENSE](LICENSE).

```swift
//
//  Example.swift
//  Unaru
//
//  Created by Your Name on 2026/11/30.
//
//  Copyright (c) 2026 Ankit Goyal
//

```

To install the pre-commit hook, run the following in Fish after setting up the
comment checker:

```fish
brew install swiftformat git-format-staged
set hook_path (git rev-parse --git-path hooks/pre-commit)
if not test -e "$hook_path"
    install -m 755 .githooks/pre-commit "$hook_path"
end
```

If you already installed this project's hook, refresh it with
`install -m 755 .githooks/pre-commit "$hook_path"`. If you use a custom hook,
integrate the checks from `.githooks/pre-commit`. The hook checks Swift headers
and comments in staged files and formats staged Swift code while preserving
unstaged edits.

## Release acceptance

Follow the [macOS release acceptance checklist](docs/auth-release-acceptance.md)
to verify Auth and the read commands against Kite and record the result for the
candidate before tagging.
