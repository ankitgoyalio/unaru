# Ratchet out source comments

**Retired.** SwiftFormat now manages filename-only headers. Pull requests enforce formatting. Unaru no longer ships a pre-commit hook or restricts new or edited comments.

Implementation decisions live in ADRs so their trade-offs can be found and updated together. Swift files under `Sources` and `Tests` retain their standard headers for per-file authorship and creation dates. The comment checker exempts the leading header when it matches the required format and the notice in `LICENSE`.

The checker compares exact comment text and multiplicity at each path against the Git base. Existing comments can be removed incrementally, and a merge lowers the allowance. Shebangs and the SwiftPM tools-version line affect execution and are kept. The wizard authoring template is the initial remaining source of legacy comments.

Git ignore files may use comments to group and explain ignore patterns.

The pre-commit hook checks staged content so unstaged edits do not affect a commit. It adds the standard Homebrew paths because Git clients launched outside a shell may omit them. GitHub checkout is pinned to a full commit SHA for reproducible workflow setup.
