## Agent skills

### Issue tracker

Issues and specs live in GitHub Issues for `ankitgoyalio/unaru`. For ticket operations, read `docs/agents/issue-tracker.md`.

### Domain docs

This repo uses a single-context layout. Before working on domain concepts or architecture, read `docs/agents/domain.md`.

### Wizard authoring

When generating a setup wizard for this repository, including with `/wizard`,
copy [scripts/wizard-template.sh](scripts/wizard-template.sh) as the starting template.

## CLI layout

- **Command registration** lives in `Sources/Unaru/Unaru.swift` and
  `Sources/Unaru/Auth/Auth.swift`.
- **Auth commands** live under `Sources/Unaru/Auth/` in `Setup/`, `Login/`,
  `Status/`, and `Logout/`. The setup wizard is in `Setup/` and the browser
  callback listener is in `Login/`. Put code used by multiple Auth commands
  in `Shared/`.
- **Read commands** live in their own folders under `Sources/Unaru/`. They share
  `Auth/Shared/SavedSessionRead.swift`, `Auth/Shared/KiteSessionClient.swift`,
  and `ReadCommandOutput.swift`.
- **Tests** mirror the Auth command folders under `Tests/UnaruTests/Auth/`.
  Auth and read-command fixtures run through `Tests/AuthProcess/run.py`. For a
  focused run, use `python3 Tests/AuthProcess/run.py -k holdings`. Run the process
  suite after `swift test` because both use the registered callback port.
- **Development checks** and pinned SDK troubleshooting are in
  [Development checks](README.md#development-checks).
