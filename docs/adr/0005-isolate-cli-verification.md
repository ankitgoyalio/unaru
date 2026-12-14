# Isolate CLI verification from live operator state

Process tests exercise the real CLI with a disposable Auth environment and intercepted Kite requests. This keeps fixture builds isolated from the operator’s credentials and prevents fixture-only wiring from shipping in the release executable. Hold the first fixture request open when testing overlapping Auth commands so the second process encounters the lock deterministically.

The Swift Testing process fixture sets `UNARU_BUILD_AUTH_PROCESS_FIXTURE=1` for SwiftPM and builds once per test run into a temporary scratch directory. The manifest selects the Auth environment from `Sources/Unaru/ProcessFixtures` for that build and keeps the CLI entry point and bundled setup wizard. Normal builds exclude the fixture directory and select the production Auth environment. The serialized login suite owns the callback port for both in-process and subprocess tests.

Tests intercept or suppress the setup wizard’s browser opener so verification leaves the operator’s browser alone. On macOS a closed pseudoterminal may report `EIO` in place of end-of-file, so the runner treats that specific read error as EOF.

The live smoke check captures both child output streams and prints only fixed diagnostics and exit codes. Failed commands can still emit private account data, so the script applies the same rule to successes and failures.
