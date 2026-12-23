---
description: Audit a whole project (not just the diff) for security, performance, bugs, UI/UX, test gaps, structure and release setup; report ranked findings, change nothing until Roger picks
argument-hint: "[project] [sec|perf|bug|ui|test|arch|release ...] [-A|--all] [-h|--help]"
---
Audit the project as it stands today and report what is worth fixing. Work in the main context, no subagents. Reply in Traditional Chinese (Taiwan usage).

The built-in reviews look at a diff; this looks at the whole project. Do not replace it with `code-review`, `security-review` or `simplify`, and never start `code-review ultra` (billed, Roger's to start).

## Reading the request

Arguments: `$ARGUMENTS`

**Help.** With no arguments, or with `-h`, `--help` or `help`, print the block below exactly as it is and stop: no tool calls, no audit. An audit is expensive, so a bare `/audit` never starts one.

```
/audit [專案] [面向...]

  sec      資安        test     測試
  perf     效能        arch     結構
  bug      錯誤        release  發布
  ui       介面

  -A, --all, all     七個面向全部跑
  -h, --help, help   顯示這份說明

例：/audit reelgene sec test    只看資安和測試
    /audit reelgene             全部跑
    /audit -A                   目前所在的專案，全部跑

只出報告，你選編號之後才會動手修。
```

Otherwise read the arguments in any order:

- **Project**: a path, or a name under `~/`. Default: the repository of the current directory. Not in a repository and no name given: ask which one, then stop.
- **Aspects**: the names in the block, in English or Chinese, and obvious variants (`security`, `uiux`, `tests`, `效能`). Several run together. None given, or `-A`, `-a`, `--all`, `all`, `全部`: all seven.
- **Anything else**: a sentence is extra guidance on what to look at; follow it. A lone word that looks like a mistyped project or aspect (`relgene`, `pref`): say which word, offer the closest match, and stop. Do not guess.

## Read-only until he picks

Do not edit, format, commit or add files in the project. Throwaway tests and scripts go in the scratchpad. If a check has to run inside the project, leave `git status` as you found it. Uncommitted changes may belong to another session: include them in the audit, say so, and leave them alone.

## Steps

1. **Learn its rules.** Read CLAUDE.md, README, ROADMAP and CHANGELOG where they exist. A rejected alternative, a non-goal or a standing constraint is a decision, not a finding. Planned work already in the ROADMAP is not a finding either, unless it is more urgent than the ROADMAP says.
2. **Run its own checks**: the ones CLAUDE.md lists, else the ones CI runs. Add the dependency audit if the project has one set up (`cargo deny`, `pnpm audit`). Skip release builds. Report real results, including skips and failures.
3. **Map it.** File sizes, entry points, where outside data comes in, what runs often, where state changes. Read the risky parts in full, then as much of the rest as you can, and keep a list of what you did not read.
4. **Look**, one aspect at a time:

   | Aspect | Look for |
   | --- | --- |
   | sec 資安 | Outside data used unchecked (files, network, clipboard, IPC); path traversal; commands or URLs built from input; checks that allow on error; secrets in the repository; `unsafe`; known advisories in dependencies; personal data in logs or in a public repository |
   | perf 效能 | Work on the UI thread; locks held across I/O; repeated work or allocation in hot loops; memory or disk that only grows. Measure before claiming; without a measurement, mark it 未量測 |
   | bug 錯誤 | State that can get out of step; swallowed errors; races; boundaries and empty input; saved data lost when a write is cut short, or unreadable after an upgrade; code for a platform that CI does not run |
   | ui 介面 | Render the real screens and look at them (the project's own screenshot tool first, then egui_kittest or Playwright): light and dark, narrow window, every language, empty / loading / error states, untranslated text, error messages that do not say what to do, keyboard use. If it cannot be rendered here, mark it 未實看 and report only what the code proves |
   | test 測試 | Behaviour that could break while the suite stays green; tests that cannot fail; ignored or flaky tests. Name the missing case, not a coverage figure |
   | arch 結構 | Dependencies against the direction the project declares; duplicated logic; docs that contradict the code; dead code; files too big to change safely. Only where it has a cost you can name |
   | release 發布 | A release that can go out without passing the tests; builds that ignore the lockfile; CI permissions and unpinned actions; dependencies far behind or unmaintained; licences of dependencies and assets; version, tag and changelog that disagree |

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
