---
description: Audit a whole project (not just the diff) for security, performance, bugs, UI/UX, test gaps and structure; report ranked findings, change nothing until Roger picks
argument-hint: "[project path or name] [資安|效能|bug|uiux|測試|結構 ...]"
---
Audit the project as it stands today and report what is worth fixing. Work in the main context, no subagents. Reply in Traditional Chinese (Taiwan usage).

The built-in reviews look at a diff; this looks at the whole project. Do not replace it with `code-review`, `security-review` or `simplify`, and never start `code-review ultra` (billed, Roger's to start).

## Reading the request

$ARGUMENTS is loose. Map it to:

- **Project**: a path, or a name under `~/`. Default: the repository of the current directory. Not in a repository and no name given: ask which one, then stop.
- **Aspects**: any of the six below, in Chinese or English. Default: all six.

## Read-only until he picks

Do not edit, format, commit or add files in the project. Throwaway tests and scripts go in the scratchpad. If a check has to run inside the project, leave `git status` as you found it. Uncommitted changes may belong to another session: include them in the audit, say so, and leave them alone.

## Steps

1. **Learn its rules.** Read CLAUDE.md, README, ROADMAP and CHANGELOG where they exist. A rejected alternative, a non-goal or a standing constraint is a decision, not a finding. Planned work already in the ROADMAP is not a finding either, unless it is more urgent than the ROADMAP says.
2. **Run its own checks**: the ones CLAUDE.md lists, else the ones CI runs. Add the dependency audit if the project has one set up (`cargo deny`, `pnpm audit`). Skip release builds. Report real results, including skips and failures.
3. **Map it.** File sizes, entry points, where outside data comes in, what runs often, where state changes. Read the risky parts in full, then as much of the rest as you can, and keep a list of what you did not read.
4. **Look**, one aspect at a time:

   | Aspect | Look for |
   | --- | --- |
   | 資安 | Outside data used unchecked (files, network, clipboard, IPC); path traversal; commands or URLs built from input; checks that allow on error; secrets in the repository; `unsafe`; dependency advisories; CI permissions |
   | 效能 | Work on the UI thread; locks held across I/O; repeated work or allocation in hot loops; memory or disk that only grows. Measure before claiming; without a measurement, mark it 未量測 |
   | bug | State that can get out of step; swallowed errors; races; boundaries and empty input; saved data from an older version; code for a platform that CI does not run |
   | UI/UX | Render the real screens and look at them (the project's own screenshot tool first, then egui_kittest or Playwright): light and dark, narrow window, every language, empty / loading / error states, keyboard use. If it cannot be rendered here, mark it 未實看 and report only what the code proves |
   | 測試 | Behaviour that could break while the suite stays green; tests that cannot fail; ignored or flaky tests. Name the missing case, not a coverage figure |
   | 結構 | Dependencies against the direction the project declares; duplicated logic; docs that contradict the code; dead code; files too big to change safely. Only where it has a cost you can name |

5. **Verify each finding.** Go back to the code and its callers, and try to prove the finding wrong. Reproduce bugs where you can. Then mark it: **已重現**, **已讀碼確認**, or **不確定** (say what would settle it). Drop anything you cannot tie to a line and a concrete consequence.

## Report

1. One sentence: the project's state, and the one thing to fix first.
2. The checks from step 2 and their results.
3. Findings, most severe first, at most 15; give the rest as a count per aspect. Number them so he can pick by number:

   | # | 嚴重度 | 面向 | 問題與後果 | 位置 | 建議 | 工作量 | 確認方式 |
   | --- | --- | --- | --- | --- | --- | --- | --- |

   - 高: loses data, opens a hole, crashes, or gives a wrong result in normal use. 中: the same in unusual use, or a clear daily annoyance. 低: the rest.
   - 工作量: 小 (one place), 中 (several files), 大 (needs a design decision first).
   - An aspect with nothing worth fixing gets one line on what was checked. Do not pad.
4. **沒看到的**: files or areas not read, screens not rendered, platforms not tested.
5. Which numbers you would fix now, which can wait, and why. Then ask which to fix.

After he picks: work on a branch by the project's own rules, one commit per finding or tightly related group, with a test that fails without the fix where one is possible, and rerun the checks of step 2. Offer to record what he puts off in the ROADMAP, if the project has one.
