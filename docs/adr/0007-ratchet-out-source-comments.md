# Ratchet out source comments

Implementation decisions live in ADRs so their trade-offs can be found and updated together. Use `LICENSE` for the project’s copyright and license terms and Git history for individual file changes. Swift files can now be created without banners.

The checker compares exact comment text and multiplicity at each path against the Git base. Existing comments can be removed incrementally, and a merge lowers the allowance. Shebangs and the SwiftPM tools-version line affect execution and are kept. The wizard authoring template is the initial remaining source of legacy comments.

The pre-commit hook checks staged content so unstaged edits do not affect a commit. It adds the standard Homebrew paths because Git clients launched outside a shell may omit them. GitHub checkout is pinned to a full commit SHA for reproducible workflow setup.
