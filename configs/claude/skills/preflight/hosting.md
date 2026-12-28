# Hosting: where it runs, what it costs, how it goes live

Contents: [Pick the kind first](#pick-the-kind-first) · [What to compare](#what-to-compare) ·
[Notes per host](#notes-per-host) · [Before the first deploy](#before-the-first-deploy)

## Pick the kind first

| What it needs | Kind | Notes |
| --- | --- | --- |
| Files only | Static host | Cheapest, fastest, nothing to patch. Try hard to stay here |
| Files and a small API | Static host with functions | Short time limits, no lasting disk; look at both before choosing a language |
| A program that keeps running, open connections, any language | Container host | Check whether it sleeps when idle and whether the disk survives a restart |
| Full control, several services, a fixed price | A server of one's own (VPS) | He patches the system, the firewall, the backups. Count that as work every month |
| Only for him | His own machine: systemd service or timer | Not reachable from outside unless he opens it on purpose |
| Desktop or command-line program | Release files | Signing, checksums, an update path; there is no server to run |

## What to compare

1. **Do the terms allow it?** Free plans often rule out business use. Read the terms,
   not the pricing page.
2. **Cost now and at ten times the traffic**, in money a month, with the database,
   bandwidth and the domain included.
3. **What happens at the limit**: slows down, stops, or keeps billing? For metered
   hosts set a spending cap before the address is public.
4. **Response headers** he can set. Without them there is no HSTS or
   `frame-ancestors`; a policy inside the page covers only part of it.
5. **The way back**: is the previous version one click or one command away?
6. **The way out**: what is written for this host alone, and would it run elsewhere?
7. **Where the data sits**, if there is personal data.
8. **Distance** to the people using it. Most of his are in Taiwan: look for a location
   in Taiwan, Tokyo or Singapore, and measure from here.

## Notes per host

**Read on 2026-12-28.** Prices, limits and terms change: open the link before any of
this goes into a recommendation, and correct the row here when it is out of date.

| Host | Worth knowing | Source |
| --- | --- | --- |
| Cloudflare Workers, static files | Requests for files are free and unlimited; 20,000 files per version on the free plan, 25 MiB each; reads a `_headers` file. Cloudflare now sends **new** static sites here instead of to Pages | [billing](https://developers.cloudflare.com/workers/static-assets/billing-and-limitations/), [limits](https://developers.cloudflare.com/workers/platform/limits/), [Pages](https://developers.cloudflare.com/pages/) |
| Cloudflare Workers, code | Free: 100,000 requests a day, 10 ms of CPU each. Paid from 5 USD a month | [pricing](https://developers.cloudflare.com/workers/platform/pricing/) |
| GitHub Pages | Site up to 1 GB, 100 GB a month. No online business, shop or paid service, no passwords or card numbers. No response headers of one's own | [limits](https://docs.github.com/en/pages/getting-started-with-github-pages/github-pages-limits) |
| Vercel | The free Hobby plan is for personal or non-commercial use only; over the limit, a feature can stay off for 30 days | [terms](https://vercel.com/legal/terms), [Hobby](https://vercel.com/docs/plans/hobby) |
| Netlify | Free: 300 credits a month, hard limit. One production deploy costs 15, 1 GB of traffic 20: frequent deploys use it up | [credits](https://docs.netlify.com/manage/billing/billing-for-credit-based-plans/credit-based-pricing-plans/), [pricing](https://www.netlify.com/pricing/) |
| Render | A free service sleeps after 15 minutes without traffic and loses its files; a free PostgreSQL expires after 30 days | [free plan](https://render.com/docs/free) |
| Fly.io | Billed by use, no free plan to count on. Smallest machine always on: 2.19 USD per 30 days; a small app with managed PostgreSQL: about 9 USD a month | [pricing](https://docs.fly.io/about/pricing) |
| Railway | Free: 5 USD of use a month, no card, may sleep when idle. Hobby from 5 USD a month | [plans](https://docs.railway.com/pricing/plans) |

A host missing here is not a host ruled out.

## Before the first deploy

Go through this in `deploy` mode. Report each line as 好了 / 還沒 / 不適用 with what was
looked at, then split what is missing into **擋住上線** and **可以之後補**.

**It can be built and put back**
- Builds from a fresh clone with the lockfile, by CI, not only on his machine.
- Tests pass on the commit that ships.
- Going back to the previous version has been done once, for practice.
- Database: a backup exists and has been restored once.

**Nothing leaks**
- No secrets or personal data in the repository, **its history**, the built files or
  the source maps.
- Secrets sit in the host's settings, separate for trying out and for real.
- No other people's names, photos, fonts or text without a licence.

**The door is shut properly**
- HTTPS only, HTTP sends people there. HSTS once that is certain: browsers remember it.
- `Content-Security-Policy`, `X-Content-Type-Options`, `Referrer-Policy`,
  `frame-ancestors`.
- `risk.md`: everything for this exposure level and those below it.
- Dependencies checked for known holes, and again every week by a job.

**People can use it**
- Opened on a real phone; every language; light and dark; keyboard only.
- 404 and error pages say what to do next.
- Title, description, preview image, sitemap; staging kept out of search engines.
- The numbers set under 效能目標, measured on the deployed address.

**Someone notices**
- A check from outside tells him when it is down.
- Logs are there, without passwords or personal data, and are deleted after a while.
- Spending cap and a warning below it. Domain renews by itself, with a second way
  into that account.

For a look at the code itself, suggest `/audit`; this list does not replace it.
