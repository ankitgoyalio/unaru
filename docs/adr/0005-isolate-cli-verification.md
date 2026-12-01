# Isolate CLI verification from live operator state

Process tests exercise the real CLI with a disposable Auth environment and intercepted Kite requests. This keeps fixture builds isolated from the operator’s credentials and prevents fixture-only wiring from shipping in the release executable. Hold the first fixture request open when testing overlapping Auth commands so the second process encounters the lock deterministically.

Tests intercept or suppress the setup wizard’s browser opener so verification leaves the operator’s browser alone. On macOS a closed pseudoterminal may report `EIO` in place of end-of-file, so the runner treats that specific read error as EOF.

The live smoke check captures both child output streams and prints only fixed diagnostics and exit codes. Failed commands can still emit private account data, so the script applies the same rule to successes and failures.
