---
name: preflight
description: First assessment before a project is started or put online — what it really needs, which stack fits (two or three options compared, not only the one that was named), security and personal-data exposure, hosting and running cost, performance, upkeep — ending in one recommendation and the decisions that are Roger's. Use when Roger wants to start, plan or rebuild a project, site, app, tool or service; asks which framework, language, database or host to use, how two of them compare, or whether to switch ("用什麼技術好", "A 和 B 哪個好", "要不要換", "要放哪裡", "初步評估"); or is about to deploy something for the first time. Use it even when he already named a stack. Not for reviewing finished code (/audit), pre-commit review, or choosing a Claude model (/modelfit).
argument-hint: "[new|deploy|switch] [專案或一句話說明]"
---

# preflight

Decide on day one, when changing your mind costs nothing.

This skill exists because of one miss. Roger named Next.js for a museum site and
asked for opinions. The site was static and mostly for reading, so Astro fitted at
least as well, but Claude did not bring it up until 96 effects and three languages
later, when moving no longer paid. A named stack is a wish to weigh, not an answer
already given.

Reply in Traditional Chinese (Taiwan usage). Work in the main context, no subagents.

## Ground rules

- **Assess, report, stop.** No scaffolding, installs, accounts, commits or deploys
  before he picks. Reading the project and looking things up is fine.
- **Do not hold up a decision already made.** If he has chosen and wants it built,
  give the short form (step 3) in the same reply and go on with the work.
- **Look up what changes.** Versions, prices, plan limits, terms, advisories and
  laws are never quoted from memory, nor from the dated tables in this skill
  without checking the ones that decide. Give each such figure its date and link.
- **Say what you do not know.** An assumption is marked 假設; a figure that could
  not be read is unknown, not zero.
- Searches and lookups carry package and product names only: never his name, the
  project's name or what it is for.

## 1. Which question is it

| Mode | He says | The work |
| --- | --- | --- |
| `new` 開新專案 | "I want to make…", "what should I use" | Steps 2–7 |
| `deploy` 準備上線 | "put it online", "where do I host it" | Read the project first. The stack is given: skip step 4 unless it blocks the deploy, and spend the time on `risk.md` and `hosting.md`, including its list for the first deploy |
| `switch` 要不要換 | "should I move to X", "X or Y" about something that exists | Step 4 with the present stack as one option and the cost of moving as a row. Staying is the default: moving has to pay for itself |

The arguments are free text: `$ARGUMENTS`. With none, take the project from the
conversation; if there is nothing there either, ask what he wants to make and stop.

A plain question ("how does A compare with B?") gets a plain answer built from
step 4, not the whole report.

## 2. What does it need

**Look before asking.** Read the folder if there is one (README, CLAUDE.md, ROADMAP,
manifests, CI). Look through `~/` and the memory notes for an earlier version of the
same thing and for projects of the same kind: what he already maintains, and the
conventions he has settled on, are worth more than a slightly better tool.

**Then ask only what would change the recommendation**, in one AskUserQuestion call,
four questions at most, each with a default. Usually these:

1. Is it mainly for **reading** or for **operating**? (For a web project: with
   JavaScript off, is it still useful?)
2. Who uses it: only him, people he knows, or anyone?
3. What does it keep: nothing, his own data, other people's data, money?
4. Who looks after it afterwards, and what do they know already?

Ask about budget, platforms, offline use or lifetime only where the answer is open
and matters. If he is not there to answer, assume, mark it 假設, and go on.

Write the result as three to five lines, with what it is **not** meant to do. A wrong
line here is cheaper to correct than a wrong stack.

## 3. How deep to go

Set the exposure level (0–4) from `risk.md`, then pick the size:

| Size | When | Output |
| --- | --- | --- |
| Short | Level 0–1 and easy to undo, or he has already decided | At most 15 lines: recommendation, the one real alternative, the one thing to watch |
| Normal | The usual case | The report in step 6, two screens at most |
| Full | Level 3–4, money, or a choice that is hard to undo | The report, plus what could go wrong and who would be hurt, and the personal-data part of `risk.md` |

Spend the effort where undoing is expensive: domain and public URLs, database and
data model, sign-in provider, public API, file formats people will have on disk,
licence, published package names. For the rest pick a sound default and say so in a
line; a long comparison of things that can be swapped in an afternoon helps nobody.

## 4. Compare options

Read `stack.md` for the kind of project. Then put two or three **real** options side
by side:

- **What he named**, or what he usually uses.
- **What fits the needs best**, judged as if nobody had named anything.
- **The simplest thing that would do**: a static page, one script, an existing
  product, or not building it.

Two of them are often the same; then there are two options, not a strawman to fill a
column.

**Check your own habit.** Models reach for React and Next.js because the training data
is full of them. If your pick is your habit, name the need that calls for it. If you
cannot, it is not the pick.

**Get the figures** instead of remembering them:

```bash
python3 ~/.claude/skills/preflight/facts.py npm:next npm:astro cargo:axum pypi:fastapi go:github.com/gin-gonic/gin
python3 ~/.claude/skills/preflight/facts.py npm:next@16.5.3    # does this version have known holes?
```

One table: latest version and date, licence, downloads, advisories, and whether the
version in use is affected. A clean line covers that one package only: `risk.md` says
which others to look up. For what a tool can do, read its own documentation. Search
for the rest only if it could change the outcome.

**Read figures for what they are.**

- An advisory count follows popularity and scrutiny as much as quality. Look at which
  part was hit and whether this project would run that part at all: a static export
  has no server to attack.
- Downloads say how easily he will find answers, not how good it is.
- A benchmark is one app, built once, by someone. Say which app, and in whose favour
  the setup leans.
- Satisfaction surveys are answered by people who chose the tool.

**In the table keep only rows that decide**, seven at most. What every option can do
goes in one line underneath ("SSR、CSR、SEO 三個都做得到"), so that it is answered and out
of the way.

Say what would change the answer: "if it needs sign-in later, then …".

## 5. Risk, place, speed, upkeep

- **Risk**: `risk.md`. Start with whether the level can be lowered. Not storing
  something beats protecting it.
- **Place**: `hosting.md`. Compare two hosts at the traffic he expects and at ten times
  that, and check that the terms allow this use.
- **Speed**: two or three numbers that fit the project and how each is measured. A
  site: compressed JavaScript on first load, time to main content on a mid-range
  phone. An API: the slowest 5 % of requests. A tool: start-up time, memory.
- **Upkeep**: who updates it and how he hears of a hole in it; where the backup is and
  whether a restore was ever tried; how he would notice that it is down.

If two options come out level on stability, speed and compatibility, the better-looking
one wins (his rule).

## 6. The report

Result first, plain words, every abbreviation explained the first time. Leave out a
section that has nothing to decide rather than filling it.

```markdown
**結論：<用什麼、放哪裡>。** <決定性的理由，一句>。代價是 <一句>。

## 我理解的需求
<三到五行，含「不做什麼」；沒問到的標「假設」>

## 選項比較
| | <你指定的／慣用的> | <最合適的> | <最簡單的> |
<最多七列，只放會影響決定的；都做得到的，表格下面用一行帶過>
<什麼情況下答案會變>

## 資安與個資（暴露等級 <0–4>）
<這個等級至少要做的事；能不能降一級>

## 部署與費用
<主機、每月大約多少、用量十倍時多少、條款有沒有限制、怎麼退回上一版>

## 效能目標
## 維護
## 之後很難改的決定
## 沒確認的事

## 需要你決定
1. <問題>：我建議 <…>，因為 <…>
```

Give the size of a piece of work as 小 / 中 / 大, not in days.

Before sending, check:

- Is the option he named judged fairly, including when it loses?
- Would the pick survive "why not the simplest one?"
- Does every figure that can change carry a date and a link?
- Is anything stated as fact that was only assumed?

## 7. After he answers

1. Record it where the project keeps decisions (`docs/DECISIONS.md` if it has no
   place yet): date, choice, what was turned down and why, and what would reopen it.
   Next year's question is "why did we not use X?", and only this answers it.
2. For anything with a host, let the first piece of work be the smallest version that
   goes all the way there: one page, deployed, with its headers, checks and a way
   back. Problems with a host are cheap to find while there is nothing on it.
3. Stop at whatever he did not approve.
