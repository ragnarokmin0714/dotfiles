---
description: Run financer's market-stress check (scripts/risk.py) now, relay its lights verbatim, add live context for the time of day (pre-market, intraday or after the close), and save the briefing under ~/financer/data/risk/; with 週 or 月, write the plain-language part of the weekly or monthly summary
---
Run the Taiwan market-stress check for Roger and brief him on it. No subagent: you run the scripts and fetch the live quotes yourself. Reply in Traditional Chinese (Taiwan usage).

## Which briefing

$ARGUMENTS picks the session; with none, go by Taipei time now:

| Argument | Default when | Label |
| --- | --- | --- |
| `盤前` / `premarket` | before 09:00 | 盤前 |
| `盤中` / `intraday` | 09:00–13:30 | 盤中 |
| `盤後` / `close` | after 13:30, and on non-trading days | 盤後 |

`--date YYYYMMDD` runs `python3 -I scripts/risk.py --date YYYYMMDD` for a past day instead: relay that report and add the 為什麼漲跌 and 白話說明 of step 4, no live context, no saved briefing.

`週` / `week` and `月` / `month` write the weekly or monthly summary instead of a briefing: follow 「週總結、月總結」 below and skip the Steps.

## 週總結、月總結

Roger asked for them on 2026-12-11. `scripts/risk_summary.py` writes the tables and six charts; you write only the 白話總結.

1. **Get the file.** The period is the calendar week or month that holds yesterday (Taipei).
   - Read `~/financer/data/risk/summary/INDEX.md`. If it lists that period as 完整, use that file: the Saturday 08:30 and 1st-of-month 08:30 timers wrote it.
   - Otherwise run `bash ops/job.sh summary-week` (or `summary-month`) in `~/financer` and take the path from the new line of `data/logs/cron.log`. `exit=3`: a source was missing and the file says which; carry on. `skipped`: risk.py held the lock for 30 minutes; say so and stop. The first monthly run backfills a year of daily data and can take half an hour.
2. **Read it.** Read the file's tables, and look at its charts when a number needs context. Do not recompute or restate figures differently from the file.
3. **Write the 白話總結.** Replace everything below the marker line `<!-- 白話總結：… -->` (keep the marker itself; the script's reruns keep what is below it).
   - If the file is 未完整, begin with the line 「（本段依未完整資料撰寫，資料至 MM/DD）」. The script then flags it 要重寫 once the period is over; when a file says 要重寫, write it afresh.
   - Use only the file's figures. The one addition: when the 美股與利率 table shows a large US move, search once for why, and name the sources.
   - No buy/sell, target-price or entry/exit wording, and no forecasts. Reuse the 夜市 wording of `~/financer/docs/reading-guide.md` §六 4.
   - Go in this order, one or two plain lines each, about 15–20 lines in all:
     1. 這期發生什麼: the TAIEX change and range, and volume against the previous period.
     2. 誰在賣: the 法人 totals, and 外資's futures position.
     3. 槓桿與空單: 融資 and the maintenance ratio, with its lowest day. Lower is worse; name the call line in force, checked as step 4 says. Then 融券 and 借券賣出.
     4. 燈號: which lights stayed red or yellow on most days.
     5. 美股帶著走還是台股自己的問題: compare the TAIEX with SOX and the S&P 500 over the period. A TAIEX fall much larger than SOX's points to local selling, such as margin calls or foreign outflow; a similar move points to the US.
     6. 劇本: what the period's 紀錄 rows changed.
   - Close with one sentence that names the period's situation, then 「以上是資料整理，不是買賣建議。」
   - Then change the file's header line `- 白話總結：…` to `- 白話總結：已補（<YYYY-MM-DD>）`, and run `python3 -I scripts/risk_summary.py --index` to refresh INDEX.md.
4. **Redraw the pages**: run `python3 -I ~/financer/scripts/pages.py` (two seconds, no network), so the summary can be read in the browser. A failure here changes nothing about the summary: say so in one line and go on.
5. **Reply** with the 白話總結, the file's path, and whether the period is 完整 or 未完整.

## Steps

1. **Refresh the report.** In `~/financer`, run `bash ops/job.sh risk --if-needed` (it takes the same lock as the timers, so it never overlaps the 15:40 / 21:30 runs) and read the new line at the end of `data/logs/cron.log`.
   - `exit=0`: fine. `exit=3`: some sources were missing, and the report says which; carry on.
   - `exit=4`: the newest report already has every figure of its day and no trading day has closed since, so nothing was fetched. Use the report named on that line; do not run it again without the flag.
   - `skipped: previous run still going`: a timer run is in progress; wait for it to finish (watch the lock, do not sleep-poll blindly), then use its report.
   - `failed`: show the logged error and stop.
   - Read `data/risk/<資料日>.md`. Say which trading day the data is for: before ~15:00 the institutional figures are still yesterday's, and margin and the maintenance ratio only arrive after ~21:00 (the 21:30 run fills them in).
2. **Live context for the session.**
   - **盤前**:
     - Read `data/overnight/<today>.md`, the 07:40 run; if it is missing, run `bash ops/job.sh overnight` first.
     - Add the TX night session: POST `https://mis.taifex.com.tw/futures/api/getQuoteList` with `{"MarketType":"1","SymbolType":"F","KindID":"1","CID":"TXF","ExpireMonth":"","RowSize":"全部","PageNo":"","SortColumn":"","AscDesc":"A"}`, and take the nearest month's `CLastPrice` / `CRefPrice` / `CHighPrice` / `CLowPrice`.
     - Add US index futures and VIX (`ES=F`, `NQ=F`, `^VIX`) and `TWD=X` from the Yahoo chart API. Write a small one-off script in your scratchpad: `query1.finance.yahoo.com/v8/finance/chart/<sym>?range=1d&interval=5m`, `meta.regularMarketPrice` vs `chartPreviousClose`.
     - After 08:30, add the TWSE trial-match prices for the holdings when MIS shows them; if it does not, skip them rather than wait.
     - Mention US market holidays and half days that leave Taiwan without a fresh US close.
     - Add the overnight report's 美國恐慌 line (VIX against VIX3M: inverted or not, and the bold row of its table next to 任一天) as background, not as a call on the open. Its 美國利率與信用 rows belong to 美股評估 (step 4).
   - **盤中**:
     - TAIEX and holdings from `https://mis.twse.com.tw/stock/api/getStockInfo.jsp?ex_ch=tse_t00.tw|tse_0050.tw|…&json=1&delay=0`.
     - Turnover so far from `https://mis.twse.com.tw/stock/data/mis_ohlc_TSE.txt`, where `staticObj.tz` is in 元.
     - The TX day session uses the TAIFEX call above with `MarketType "0"`.
     - Add the US futures and TWD as above.
   - **盤後**: today's close and change. Then say which parts of today's report are already in and which wait for the 15:40 / 21:30 runs. After 15:00, add the TX night session.
   - **美股** (盤前 and 盤後): run `python3 -I scripts/us_market.py` in `~/financer` (seconds; it reads the last finished US session) and take the path from its last line. `exit=3`: say which sources were missing. `exit=1`: no US closes; write 「資料未提供」 for the section and go on. In 盤中 New York is closed and nothing is new: do not run it; when `data/us/<today>.md` is there, quote its 先講結論 lines and nothing more.
3. **Sanity checks.**
   - If the VIX close moved more than 40% from the previous day, open TAIFEX's intraday file (`https://www.taifex.com.tw/cht/7/getVixData?filesname=YYYYMMDD`, cp950) and say when the jump happened before trusting it.
   - Any figure that cannot be fetched is 「資料未提供」. Never fill it from memory.
4. **Write the briefing.**
   - Lead with the report's 「先看這裡」 box (🔔 / 🔕 reminders on short covering, and the names of the lights that are on), copied verbatim: Roger is not at ease with figures and reads this first (2026-12-23). A bell is not a danger light; never add it to the 🔴 / 🟡 count. Reports written before that date have no box: skip it.
   - Then the lights table, the 「白話看 ② 和 ⑧」 lines under it and 組合判讀, copied verbatim from the report. Reports written before 2026-12-29 have no such lines: skip them.
   - **為什麼漲跌** (盤後 and `--date` only; Roger asked for it on 2026-12-23: numbers first, the press as a lead to test). Run `python3 -I scripts/why.py --date <資料日 YYYYMMDD>` in `~/financer`.
     - It prints one line 「不到 2%，不查原因」 on a quiet day: copy that line, search no news, and skip the rest of this item. `exit=1`: that day's quotes are not out yet; say so. `exit=3`: say which sources were missing.
     - Copy its 結果 table and its 「算不算異常」 line verbatim, and link `data/why/<資料日>.md`.
     - Then a table 「媒體的說法，用數字對一次」: search once for why the TAIEX moved, and take at most three causes. One row each: the cause; its source links, and whether several outlets name it or only one; when it was published (Taipei time) against when check 2 says the move happened; the figure that bears on it; and 支持, 部分支持, 不支持 or 無法驗證.
       - News that came out after the move cannot be its cause: 不支持.
       - Match each cause to a check: chip or AI news → 3 and the sector lines of 1; US stocks or interest rates → 4; profit-taking or a rebound → 5; short covering → 6 (at most 部分支持, and 無法驗證 until the evening figures are out); one company or sector → 1, and the sectors that led the stretch in 2. A cause that explains the open but not the stretch in 2 is 部分支持.
       - When no check bears on a cause, it is 無法驗證, however many outlets repeat it. Do not make up a new test for it.
     - Then two to four plain lines: what the numbers support, where the fall or rise was concentrated, what stays unexplained, and whether the size is unusual lately. 「原因不明」 is a complete answer. Write 「數字支持」, never that something was proven to cause the move.
   - Then the report's 參考指標 in one short table: 位置 (how far below the 250-day high, above or below 年線), 乖離 (the close against 月線 and 季線), 連漲連跌 (today's run, and its row of the next-day table next to 任一天), 市場寬度 (stocks up / down), 估值 (latest monthly P/E, its percentile and the rough estimate for today) and KD (K, D, state). For each, put the bold row for today's state next to the 任一天 row. They have no lights: present them as what followed that state in the past, never as a signal to buy or sell.
   - Then what changed since the previous trading day: lights that switched, foreign flows, 投信, 自營商, margin. Add the month-to-date row of the report's 誰在買 table (外資, 投信, 自營商, 其他) and, in the first briefing of a month, last month's row too. For the maintenance ratio, lower is worse; say which way it moved in those words.
   - Then the live context table, with each figure's source and time.
   - **美股評估** (盤前 and 盤後; Roger asked for it in every briefing on 2026-12-25), from the file us_market.py wrote:
     - Open with its 先講結論 lines, verbatim. Then its 現在在哪裡 and 台股是跟著美股走嗎 tables, verbatim. There are no lights here: never add one, and never count anything here among the 🔴 / 🟡.
     - From 過去在同樣位置之後, only the bold rows next to 任一天, for the S&P 500 and SOX, in one short table. Then the 利率、信用、恐慌 rows and the three 廣度、融資、市值 rows with their 判定. Three of six checks give no overall verdict; do not make one up. Link the file.
     - 為什麼: search once per US session, in the first briefing after it, for why the S&P 500 and the chip stocks moved; a later briefing on the same session reuses that answer and says so. At most two causes, one line each: the cause, its source links, when it came out in Taipei time, and the stretch of 盤中什麼時候動 it is held against. Out after the stretch → 不支持; before or during it → 「時間對得上」, which is never proof; no time to be found → 無法驗證. When nothing was found, 「原因不明」.
     - Copy the 台股反應了沒 line. Before Taiwan opens, add the overnight report's 2330 reference price.
     - When this news changes something an earlier briefing or `ref/scenarios.md` says (a bill signed, a guidance cut), say what changed in one line at the top of the section.
     - A US stock among the undecided items of `ref/holdings.md` gets its last close and change (Yahoo) in one line, and nothing about whether to buy it.
   - Then what to watch next, including when forced selling from recent margin calls would land: a call leaves two business days to top up, and selling starts around the third trading day. Present that timing as approximate.
     - The call line is the account's 整戶擔保維持率 below 120% since 2026-11-24, a temporary 金管會 measure with no end date (130% before it). Before quoting it, run `python3 -I scripts/notes.py show topic`: while the 融資追繳線 note is not listed as 過期, quote it with its 擷取日 and do not search. When it is 過期 (7 days), search once for whether 130% has been restored, then file the answer: write `data/notes-inbox/risk.json` as `[{"code": "topic", "kind": "政策", "item": "融資追繳線", "text": …, "source": …, "url": …, "seen": "<today>"}]` and run `python3 -I scripts/notes.py add data/notes-inbox/risk.json`. If other news you read says the line changed, search at once, whatever the note's date. Name the line in force.
     - Give how far ④ is from its 🔴 line (150%; once below it, from 140%) in these words: 「融資買進的那籃股票再跌約 X%，大約等於加權指數跌 Y%（約 Z 點）」. X = 1 − line ÷ today's ratio, assuming the margin amount stays the same. The basket is every listed stock bought on margin, weighted by its margin market value, and is far less TSMC-heavy than the index (2026-12-08: 2330 is 8.4% of it, against about 57% of 0050). Y = X ÷ 1.1 to X ÷ 1.2, because the ratio has moved about 1.1–1.2× the TAIEX (0.5–1.7× on big days); Z is the matching TAIEX range from today's close. Mark all three as 自算 and rough.
     - Say once that the ratio is a market-wide average: some accounts are already below the call line and being called while the average is far above it.
   - If `ref/holdings.md` lists holdings, add one short mechanical note on how the session's moves reach them (for example, 00631L moves about 2× the 0050 move each day). If it records undecided items, remind him of them in one line.
   - **劇本追蹤.** For each scenario in `~/financer/ref/scenarios.md` whose 狀態 is 追蹤中, add a 「劇本追蹤」 section (Roger asked for it on 2026-12-11):
     - Mark each signal ✅ / ➖ / ❌ / ？ by the conditions written in that file. Use this briefing's figures, the risk report and today's `data/overnight/<today>.md` (read it in every session, not only 盤前).
     - Signals the file marks as web lookups are searched once per Taipei day, in the first briefing of the day. Later briefings that day reuse the marks from that day's 紀錄 row.
     - Show one table row per signal: the mark, the figure behind it, and its source and time. Then give the ✅ / ❌ count, the status word the file defines, how far the TAIEX is from the scenario's level (自算), and what changed since the previous 紀錄 row.
     - Append one row to the file's 紀錄 table. When new data arrives (a new monthly P/E, a new low), update the figures in its 前提 and add a line under 修訂紀錄.
     - Never change a signal, a threshold or the list of scenarios on your own. Propose the change in the briefing and wait for Roger.
     - It is a framework for watching, not a forecast: no probabilities, and no buy/sell wording.
   - End with a 「白話說明」 section (Roger asked for one in every briefing, 2026-12-08), so he can read the tables without the jargon:
     - Use only figures already in the briefing: no new lookups or numbers, and no buy/sell, target-price or entry/exit wording.
     - Go through the four questions of `~/financer/docs/reading-guide.md` §六 4 in order: 誰在賣 (①②), 錢走了沒 (⑥), 散戶退了沒 (③④⑧), 開頭還是尾聲 (⑤④). Give one plain line each with today's numbers. Reuse that guide's 夜市 wording (外資 is the biggest stall, 融資 is retail borrowing to set up a stall, VIX is the fear thermometer) so the explanations stay the same from day to day.
     - When the briefing has a 為什麼漲跌 section with a result, open with one plain line on it: what the numbers support and what stays unexplained.
     - For each 🔔 in 先看這裡, give one plain line on what happened, from the report's 空單回補 section. Say that covering has told nothing about later moves. With no bell, one short line is enough.
     - Then the 參考指標. For each, say whether today's bold row differs from 任一天, or that it 「沒多說什麼」. Keep 再跌 ≥ 5% 的機率 (how bumpy the next month may be) apart from 20 日後平均 (direction). Say that an average is not a forecast.
     - When the briefing has a 美股評估 section, two or three plain lines: how the broad market and the chip stocks stand, which of the two Taiwan has moved like, and whether the last month is Taiwan's own weakness. Say that moving alike does not prove the US caused it.
     - If a scenario was tracked, give one plain line on it: which signals point its way and which point against it.
     - Close with one sentence that names the situation (for example 「外資撤資型」, or 「散戶融資還沒退，恐慌已經有了」) and the one thing to watch. When that is the 150% line, use the basket-and-index wording above.
     - Explain a term in a few words only where it first appears in the section. Keep the section short, about 12–18 lines.
5. **Save it** to `~/financer/data/risk/<YYYY-MM-DD>-<label>.md`, using today's Taipei date.
   - Put a line with the generation time under the title.
   - A rerun of the same label on the same day overwrites the file.
   - Never write `<YYYY-MM-DD>.md`: that file is risk.py's own report.
6. **Redraw the pages**: run `python3 -I ~/financer/scripts/pages.py` (two seconds, no network), so the briefing stands with the rest of its day in the browser. A failure here changes nothing about the briefing: say so in one line and go on. Not needed for `--date`, which saves nothing.
7. **Reply** with the briefing and the saved path.

## Rules

- This is data and frameworks, never buy/sell instructions, target prices or entry/exit levels. End with 「以上是資料整理，不是買賣建議。」
- Cite the source and time of every live figure (證交所 / 期交所 / Yahoo, HH:MM).
- Do not commit anything in `~/financer`.
