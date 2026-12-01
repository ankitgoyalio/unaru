## Agent skills

### Issue tracker

Issues and specs live in GitHub Issues for `ankitgoyalio/unaru`. For ticket operations, read `docs/agents/issue-tracker.md`.

### Domain docs

This repo uses a single-context layout. Before working on domain concepts or architecture, read `docs/agents/domain.md`.

## CLI layout

- **Command registration** lives in `Sources/Unaru/Unaru.swift` and
  `Sources/Unaru/Auth/Auth.swift`.
- **Auth commands** live under `Sources/Unaru/Auth/` in `Setup/`, `Login/`,
  `Status/`, and `Logout/`. The setup wizard is in `Setup/` and the browser
  callback listener is in `Login/`. Put code used by multiple Auth commands
  in `Shared/`.
- **Auth tests** mirror the command folders under `Tests/UnaruTests/Auth/`.
  Cross-command process tests live in `Tests/AuthProcess/`. Run
  `python3 Tests/AuthProcess/run.py` separately from `swift test` because both
  use the registered callback port.
