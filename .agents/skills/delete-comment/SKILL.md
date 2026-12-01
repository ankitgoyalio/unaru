---
name: delete-comment
description: Audit source comments in Unaru when asked to classify, remove, or migrate them into ADRs and follow-up issues.
---

1. Run `scripts/check-comments.py --inventory` with the comment-lint Python from the [README](../../../README.md#lint-comments-and-format-swift-code). Use this inventory for the requested files or the whole repo. Preserve required Swift file headers and execution directives such as shebangs and the SwiftPM tools-version line.
2. Read each comment beside its code and give it one category.
   - **Tautology** restates the code. Delete it.
   - **Stale** describes obsolete behavior or context. Delete it.
   - **Excuse** justifies a concrete implementation shortcut that should be fixed. Delete it and record the follow-up in the [issue tracker](../../../docs/agents/issue-tracker.md). Reuse an existing issue for the same root cause.
   - **Decision Record** explains a current, non-obvious constraint or trade-off. Move the rationale into the relevant [ADR](../../../docs/adr/) or add one, then delete the comment.
3. Run the comment check against the intended merge base and run the checks for the edited languages. Verify every inventoried comment has a disposition. Preserve any marker that a tool or template workflow still requires and report what depends on it.
4. Report comment counts by category, linked ADRs and issues, and what remains. Count deleted comment-only lines separately from inline comments, which leave their code lines in place.
