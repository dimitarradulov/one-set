# Git workflow

## Commits and pull requests

Before committing, run `git diff --check` to catch whitespace errors.

In pull requests:

- Summarize the affected requirements or design decisions.
- List validation performed.
- Include screenshots for visual design changes.
- Call out any migration or production-data impact explicitly.

## Delivery and status

Establish the delivery target from the user's request or the invoked workflow. Editing alone does not require committing, pushing, or merging. For a request to push the current task, commit that task's changes first when needed, then push those commits. Stage explicit paths or hunks so unrelated work stays separate. Preserve the scope of earlier authorization across follow-up messages.

Before delivery, inspect the working tree and compare the branch with its upstream. Confirm that the task's changes are included in the commits being delivered. After pushing or merging, verify the resulting local and remote references rather than inferring success from a command being started.

In the final response, state the task's commit or that changes are uncommitted, the branch, validation result, merge target and whether it was reached, and whether commits were pushed. Distinguish an integration branch from local `main` and remote `main`. Identify task changes left outside the delivery, if any.
