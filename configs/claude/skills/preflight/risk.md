# Risk: exposure level, minimum measures, personal data

Contents: [Set the level](#set-the-level) · [Lower it first](#lower-it-first) ·
[Minimum per level](#minimum-per-level) · [Holes in the framework](#holes-in-the-framework) ·
[Personal data in Taiwan](#personal-data-in-taiwan)

## Set the level

Take the highest line that is true, for the first version and for what is planned:

| Level | True when |
| --- | --- |
| 0 | Runs only on his machine and takes nothing from outside |
| 1 | Public, but only sends out files or a program; keeps nothing from anyone |
| 2 | Takes something from strangers: a form, comments, uploads, an API, files or pages it opens |
| 3 | Has accounts, or keeps other people's personal data |
| 4 | Money, health, minors, or power over other people's systems |

A program that opens files or pages from others is level 2 even without a server.

## Lower it first

The cheapest protection is not having the thing:

- Static files instead of a server. A form service instead of an own endpoint.
- Sign in through a provider instead of keeping passwords; a payment page of the
  provider instead of card numbers.
- Do not ask for the e-mail address "just in case". Delete on a date set beforehand.
- Bind to `127.0.0.1` when only he uses it.

Say in the report what it would take to go down one level, and what would be lost.

## Minimum per level

Each level includes those above it.

| Level | What goes wrong | Have at least |
| --- | --- | --- |
| 0 | A bad dependency; secrets in the repository | Lockfile, dependency check, secrets outside the repository |
| 1 | Secrets in built files or history; script injected through content; a taken-over domain or build | CSP and the other headers; CI with the fewest permissions and actions pinned to a commit; two-step sign-in on the code host, the web host and the domain |
| 2 | Injection, stored scripts, spam, uploads that are not what they claim, the server tricked into fetching inside addresses, bills run up on purpose | Check input on the server by what is allowed; parameters for every query; encode on output; limits per visitor and on size; strangers' content shown only after review; uploads renamed and served from another domain |
| 3 | Reading someone else's data by changing a number in the address; stolen sessions; leaks through logs and backups | Check on **every** read and write that this person may touch this record, and test it with two accounts; maintained sign-in library or provider; encrypted backups; a way to export and delete an account; the section on personal data |
| 4 | Real harm to people, and duties set by law | Do not build the core by hand: use a licensed provider. A review by someone from outside, and legal advice from someone qualified, before launch. Say so plainly even if the project is small |

For level 2 and up write three to five sentences of the form "someone who … could …,
which would …", and tie each to a measure. That finds more than a longer checklist.

## Holes in the framework

`facts.py` counts them and says whether the version in use is affected; take that
version from the lockfile. Then read what they were:

- Are they filed under another name? React shows none, because its server holes are
  under `react-server-dom-webpack`; Astro's server ones are partly under
  `@astrojs/node`. Look up the parts that would run, not only the main package.
- Does this project run the part that was hit? Static output leaves out image
  handling, server functions, middleware and caching on the server.
- With a server: how fast can he patch, and how will he hear of it? If the honest
  answer is "some weeks", choose something with less running.
- Middleware is not the lock on the door. Next.js had it bypassed in 2025
  (CVE-2025-29927) and several times in 2026: check again where data is read.
- Caches have handed one person's page to another. Never cache what depends on who is
  asking unless that is part of the key.

## Personal data in Taiwan

For level 3 and up, and for any form that asks who someone is. This is a starting
point, not legal advice; say that in the report.

個人資料保護法, <https://law.moj.gov.tw/LawClass/LawAll.aspx?pcode=I0050021>, read on
2026-12-28. The amendment of 2025-11-11 (民國 114 年) touches articles 12, 20-1, 27, 48
and others, and **its starting date was still open**. The page shows the new text;
until it starts, the old text applies. Look at 沿革 on that page for the state today.

| Article | In short | Means for the design |
| --- | --- | --- |
| 6 | Medical, genetic, sex-life, health-check and criminal records may not be collected, with few exceptions | Do not ask. If the project is about this, it is level 4 |
| 8 | Tell people who collects, why, what, for how long and how it is used, their rights, and what happens if they decline | A notice at the form, not only a policy page |
| 19 | A specific purpose and a legal ground, such as consent or a contract | Write the purpose down before the first field |
| 3, 10, 11, 13 | People may see, copy, correct and delete their data; answers are due within 15 days (viewing, copies) or 30 (correction, deletion) | Export and delete have to work. Delete when the purpose has ended |
| 12 | Tell the people affected after a leak. The new text adds reporting to the authority and keeping a record | Know whose data was in there; keep the record already |
| 27, later 20-1 | Whoever keeps personal data has to protect it. The new text raises the fines | The measures for level 3, written down |

Data may sit abroad with the host: name the country in the notice. If people in the EU
are meant to use it, GDPR applies as well; look it up then.
