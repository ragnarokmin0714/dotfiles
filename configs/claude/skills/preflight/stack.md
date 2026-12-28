# Stack: starting points by kind of project

Read the section that fits. These are defaults to argue with, not answers: the needs
from step 2 decide. No versions here on purpose; get them from `facts.py`.

Contents: [Web pages](#web-pages) · [Back end](#back-end) · [Data](#data) ·
[Desktop](#desktop) · [Command line and scheduled jobs](#command-line-and-scheduled-jobs) ·
[Phone](#phone) · [Browser extension](#browser-extension) · [Game](#game) ·
[AI features](#ai-features) · [Moving an existing project](#moving-an-existing-project)

Roger's standing choices (his memory notes and the project's own rules win where they
differ): servers in Rust, Go or Python; TypeScript for the web; shadcn and Tailwind
for interfaces; zh-TW first with English and Japanese beside it.

## Web pages

The question that decides: **turn JavaScript off in your head. Is it still useful?**

| What it is | Start from | Because | Not when |
| --- | --- | --- | --- |
| A page or two | Plain HTML and CSS | Nothing to update, nothing to break | Several languages or shared layout |
| Mostly for reading: blog, portfolio, docs, company site | Astro, with React components where something moves | Sends no JavaScript by default; each interactive part loads by itself | Most of the page is one connected interface |
| A tool behind a sign-in, server in another language | React + Vite | Next.js would add a second server nobody needs | Search engines must read it |
| Search engines **and** accounts **and** TypeScript on both sides | Next.js | One React tree from server to browser, state kept between pages | Nobody will patch a server promptly |
| Forms and lists over a database, little else | Server-rendered HTML from the back end, with htmx if needed | One codebase, one deploy | Rich interaction, offline use |

What people expect to decide it, but does not: static pages, server rendering, client
rendering, streaming and SEO. Astro and Next.js do all of these; the difference is the
default and how much JavaScript comes along.

Where they do differ:

- **Shared state.** Astro's interactive parts are separate islands and a page cannot
  pass them functions; in Next.js the page is one React tree.
- **Moving between pages.** Next.js keeps shared layouts alive. Astro reloads the page
  unless its client router is turned on, and then each part to keep is marked by hand.
- **Attack surface.** Both are equal as static files. With a server running, Next.js
  has had more and worse holes: see `risk.md`.

Evidence worth checking again rather than quoting:

- One small content site built five times per framework by a coding agent, October
  2026: <https://nolanlawson.com/2026/10/28/the-ai-cost-of-javascript-frameworks/>.
  A content site favours Astro.
- Usage and satisfaction: <https://2026.stateofjs.com/en-US/libraries/meta-frameworks/>.

## Back end

First ask whether there has to be one. Static files, a form service, or a scheduled
job that writes a JSON file often do.

| Language | Good for | Think twice when |
| --- | --- | --- |
| Go | Small network services, one binary, easy to read a year later | Heavy data work, code shared with a Rust app or WebAssembly |
| Rust | Correctness that matters, long-lived services, code shared with a desktop app or the browser | A throwaway, or many changes a day while the idea is still moving |
| Python | Data, statistics, scripts, anything that leans on its libraries | Many connections at once, shipping to people without Python |
| TypeScript | The same people write the page and the server and share types | The only reason is that the page uses it |

- **One deployable** until something concrete forces a split.
- **Sign-in is not a weekend feature.** Use a provider or the framework's maintained
  library. Check access where data is read, not only at the door.
- **A queue** can be a database table until it hurts.
- Do not mix in a fourth language for one endpoint.

## Data

| Situation | Start from |
| --- | --- |
| Changes only when the author changes it | Files in the repository |
| One machine, one program writing | SQLite, or plain files if nothing is queried across them. Measure before adding a database |
| Several writers, or a host without a lasting disk | PostgreSQL |
| Big files | Object storage, with only the address in the database |

Decide early, because both are painful later: how the schema changes (migrations from
the first table on), and how a backup is restored.

## Desktop

| Situation | Start from | Watch out for |
| --- | --- | --- |
| Tools, editors, anything drawing its own surface | Rust with egui | Text input for Chinese and Japanese, screen readers |
| Mostly forms and text, web skills at hand | Tauri | A different browser engine on each system |
| Must look native on one system | That system's own toolkit | A second system means a second app |

Look up before promising a release: code signing (Windows warns about unsigned
programs, macOS blocks them), what antivirus makes of it, and how it updates itself.
Whoever holds the update key can run code on every user's machine: where that key
lives is a decision to make first, not last.

## Command line and scheduled jobs

- Only for himself: Python or shell. For others: Rust or Go, one file to download.
- Scheduled work on his own machine: a systemd timer with `Persistent=true`. The
  machine sleeps, and cron loses the runs it missed.
- Anything that downloads history: cache it, pace it, stop at the first refusal.

## Phone

Try a web page that can be installed first. A store app costs yearly fees, reviews and
forced updates; it earns that with notifications, sensors, offline use or a store
listing. Both systems from one codebase: Flutter or React Native. One system, or deep
integration: its own toolkit.

## Browser extension

Manifest V3 for Chrome; check what Firefox does differently before promising both. Ask
for the fewest permissions: each one is shown to the user and slows store review. Store
rules on what may be collected or blocked can end a project, so read them first.

## Game

Godot for most 2D and small 3D; Bevy when writing Rust is part of the point; the
browser (canvas or WebGL) when it must open from a link. Settle before the engine:
where the art and sound come from, and under which licence.

## AI features

- The key stays on a server. A key in a page or an app is public.
- Set a spending cap with the provider and a limit per visitor before it goes online.
- Decide what happens when the model is slow, refuses, or is wrong.
- His projects never call Gemini at runtime. For Claude, read the `claude-api` skill.

## Moving an existing project

Staying wins unless moving fixes something that hurts today. Count what would really
have to change (files that import the framework, routing, translations, tests, deploy)
instead of guessing, and name what would come along untouched.

Before a rewrite for speed, measure what is slow and try the cheap fixes in place. A
good middle way: leave the present project, and use the better-fitting stack for the
next one.
