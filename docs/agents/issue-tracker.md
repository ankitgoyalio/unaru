# GitHub Issues

Use `gh` with `--repo ankitgoyalio/unaru` for this repository’s issues and specs.

- Publish a spec or ticket with `gh issue create --title "<title>" --body-file <file>`.
- Fetch a ticket with `gh issue view <number> --json number,title,body,state,labels,comments`.
- Read a spec's child tickets and a ticket's blockers with `gh issue view <number> --json number,title,body,state,subIssues,blockedBy`. Issue numbers and states are in `subIssues.nodes` and `blockedBy.nodes`.
- List tickets with `gh issue list --state open --json number,title,body,labels,comments`. Adjust `--state` and `--label` to match the task.
- Link a child ticket with `gh issue create --parent <parent>` or `gh issue edit <parent> --add-sub-issue <child>`. If GitHub sub-issues are unavailable, add `Part of #<parent>` to the child’s body.
- Record blockers with `gh issue create --blocked-by <blocker1>,<blocker2>` or `gh issue edit <child> --add-blocked-by <blocker>`. If native dependencies are unavailable, add `Blocked by: #<number>` to the child’s body. A ticket is ready to start when all its blockers are closed.
- Update labels with `gh issue edit <number> --add-label "<label>"` or `--remove-label "<label>"`.
- When closing an issue, record the resolution with `gh issue comment <number> --body-file <file>`, then run `gh issue close <number>`.

**PRs as a request surface: no.**
