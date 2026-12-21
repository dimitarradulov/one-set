# Task completion

For an action request, finish the requested edits and required validation before handing the task back. An inspection result or an active validation run is a progress update. Continue through the remaining authorized steps, including after a status question or interruption. Ask only when a missing decision or permission prevents the next action.

Before finishing:

1. Account for every requested outcome in the final diff or an explicit blocker. Preserve unrelated edits.
2. Finish the checks selected by [validation](validation.md). Follow its failure-repair sequence before repeating a full suite.
3. Complete any authorized delivery steps in [Git workflow](git-workflow.md#delivery-and-status).
4. Report the implemented outcome, checks, and any remaining blocker. For code delivery, include the Git status from that workflow. If an external dependency prevents completion, state what remains unfinished and the exact next action.
