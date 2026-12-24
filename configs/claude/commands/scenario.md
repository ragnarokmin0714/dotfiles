---
description: Run a what-if TAIEX path (for example 33000 → 49000 in 12 months) through financer's scenario model (scripts/scenario.py) for 0050, 00631L, Roger's holdings and chosen stocks; brief him on it and save under ~/financer/data/scenario/, or write a full report with --report
---
Turn Roger's scenario into a run of `scripts/scenario.py` and brief him on the result. The numbers come from the script, run by you in the main context: the financer subagent cannot run code, and numbers worked out in prose drift (the Gemini report of 2026-11-30 overstated its own 00631L ranges that way). Reply in Traditional Chinese (Taiwan usage).

## Reading the request

$ARGUMENTS may be loose ("先跌到 33000 再漲到 49000，一年", "33k 49k 6m,12m", "-10% +30% 兩年 分批 39300 36000 33000 個股 2308 台達電"). Map it to flags:

| Roger says | Flag |
| --- | --- |
| index levels in order: 33000, 33k, 3萬3 | `--path 33000,49000` (no thousands separators) |
| moves: 跌 10%、再漲 30% | `--path=-10%,+30%` (each move is relative to the previous point) |
| 半年 / 一年 / 兩年 / 6m | `--months 6` / `12` / `24`; several: `6,12,24` |
| per leg: 三個月跌到、九個月漲回 | `--months 3+9` |
| 波動 30、50 | `--vol now,30,50` (keep `now` first unless he drops it) |
| 現在買 / 等 33000 再買 / 分批 a、b、c | `--entry "now"` / `"33000"` / `"a,b,c"`; several plans joined by `;` |
| 個股 2308、台達電 | `--stocks 2308` (turn names into codes; ask only when a name is ambiguous) |
| 不算我的持股 | `--no-holdings` |
| 某一天的收盤當起點 | `--date YYYYMMDD` |
| 00631L 成本用 3% 算 | `--cost 3` (annual %; default is the fitted one) |
| `--report` | full report (below) |
| `--gemini` | Gemini second opinion; implies `--report` |

- No arguments: ask in one line for the points and the time span, then stop.
- Only an end point: one leg from the latest close.
- Take his order of points literally; if it looks reversed, run it as written and say so.
- No entry plan given: run `now`, plus buying at the lowest waypoint when the path dips first (`--entry "now;33000"`), so he sees both.
- Defaults otherwise: `--months 12`, `--vol now,25,40,60`, holdings from `ref/holdings.md`, 1,000 routes.

## Steps

1. **Run it.** In `~/financer`: `python3 -I scripts/scenario.py <flags>`.
   - The first run after a long gap fetches the TAIEX months since 2005 from TWSE, about one second each (a few minutes); finished months stay cached.
   - Exit 3: some sources were missing. The report's last section lists them; carry on and mention them.
   - Any other failure: show the error and stop.
2. **Read** the file printed on the last line.
3. **Brief him** in plain words:
   - One line restating the scenario as it was run: start close and date, waypoints, durations, volatilities, entry plans.
   - Headline numbers for each duration: 0050 against the 00631L median, and the share of routes where 00631L ends ahead, at the `now` volatility and at the lowest one; the break-even volatility (section 三) next to the current 20-day volatility; his portfolio's median and deepest loss.
   - The base rate (section 五) in one or two lines, with its caveat that it is a past frequency on overlapping windows.
   - The 00631L cost c and TAIEX share w from section 一, and that c moves with the TX futures basis (section 三 lists the break-even under each measured c). If section 六 shows 00631L lagging 2× 0050 by a lot over the past year, say so in one line: it changes what holding 00631L means.
   - The model check (section 六) when the gap is above 3 points, with the likely reason (premium or discount on the last day).
   - Missing data, if any.
   - End with a 「白話說明」 section (Roger asked for one in every briefing, 2026-12-08). Keep it to about 8–12 lines, use only figures already in the briefing, and reuse the wording of `~/financer/docs/reading-guide.md` §九 (the 開車到高雄 example) so it reads the same each time:
     - What the run assumes: the index follows this one path. It does not say the path is likely; the base rate covers that, and only as a past frequency.
     - Why 0050 has one number and 00631L a range: 0050 only depends on the start and end points; 00631L also depends on how bumpy the ride is (波動耗損) and on its cost c. Read today's median as the middle of the 1,000 routes, and P10–P90 as where the worse and better tenths fall.
     - The break-even volatility next to the current 20-day volatility, in one plain line.
     - The deepest loss as the worst point on the way, not the end result.
     - One closing sentence on what the run shows, without saying which to hold.
4. **Redraw the pages**: run `python3 -I ~/financer/scripts/pages.py` (two seconds, no network), so the run can be read in the browser. A failure here changes nothing about the run: say so in one line and go on. With `--report`, do it last, after the report and its `INDEX.md` row are saved.
5. **Reply** with the briefing and the saved path. End with 「以上是資料整理，不是買賣建議。」

## --report

A full report for keeping, in `~/financer/reports/<YYYY-MM-DD>-scenario-<slug>.md` (slug as in the script's file name).

1. If `--stocks` is set, first search for each stock's next-year EPS consensus and target prices. Keep only figures a named, dated source states; mark search snippets as such. Pass the targets to the script with `--target CODE=PRICE,...` and run it (step 1 above) with them.
2. Search for scheduled events inside the scenario window: FOMC, US CPI, 央行理監事會, TSMC monthly revenue and earnings dates, plus ongoing ones in `ref/events.md`. Each event gets a date and a source; unverified dates are marked as such.
3. Write the report:
   - **結論速覽** at the top, at most five bullets, each tied to a table below.
   - The script's sections, tables verbatim.
   - **期間事件**: the list from step 2.
   - **個股補充** when `--stocks` is set: consensus EPS and targets from step 1, or 「查無公開來源」.
   - **白話說明**: the section from step 3 of the briefing, ending with 「以上是資料整理，不是買賣建議。」.
4. Append a row to `reports/INDEX.md`: scope `情境`, 主體 the route (`39308→33000→49000`), 其他代號 the stocks.

## --gemini

After the report is written, ask Gemini for a second opinion through the `gemini` skill:
`python3 ~/.claude/skills/gemini/gem.py text -f <report> -`, with a prompt you write asking it to check the arithmetic, the assumptions and missing risks, not to rewrite.
Judge each point yourself and append a section 「第二意見（Gemini <model that answered>）」: one line per point with 採納／不採納 and why. Fix what you accept in the report, and say what changed. Never paste Gemini's text in as report body.

## Rules

- Data and frameworks only: never buy/sell instructions, target prices of your own, entry or exit levels, or allocation prescriptions. When he asks which is better, show the trade-offs the tables show and leave the choice to him.
- Never fill a missing figure from memory; write 「資料未提供」.
- Do not commit anything in `~/financer`.
