---
description: Implement a change and make it lint and build cleanly via the builder subagent
---
Dispatch the `builder` subagent (Agent tool, `subagent_type: "builder"`) to implement $ARGUMENTS.

- With no arguments, hand it the findings or plan just agreed in this conversation; if there is none, ask in one line what to build.
- The subagent does not see this conversation: put the task, the files and any findings (`file:line`) in its prompt.
- Relay what it changed and the real result of each check, including any skips or failures. Do not claim a clean lint or build the subagent did not observe.
