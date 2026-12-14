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
  `swift test` includes CLI process tests in `Tests/UnaruTests/Process/` and
  wizard template tests in `Tests/UnaruTests/WizardTemplate/`. Use
  `swift test --filter ReadTests` for read-command fixtures. Keep tests using
  the registered callback port in the serialized `LoginTests` suite.
- **Development checks** and pinned SDK troubleshooting are in
  [Development checks](README.md#development-checks).
