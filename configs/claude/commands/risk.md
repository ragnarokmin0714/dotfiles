---
description: Run financer's market-stress check (scripts/risk.py) now, relay its lights verbatim, add live context for the time of day (pre-market, intraday or after the close), and save the briefing under ~/financer/data/risk/
---
Run the Taiwan market-stress check for Roger and brief him on it. No subagent: you run the scripts and fetch the live quotes yourself. Reply in Traditional Chinese (Taiwan usage).

## Which briefing

$ARGUMENTS picks the session; with none, go by Taipei time now:

| Argument | Default when | Label |
| --- | --- | --- |
| `盤前` / `premarket` | before 09:00 | 盤前 |
| `盤中` / `intraday` | 09:00–13:30 | 盤中 |
| `盤後` / `close` | after 13:30, and on non-trading days | 盤後 |

`--date YYYYMMDD` runs `python3 -I scripts/risk.py --date YYYYMMDD` for a past day instead: relay that report and add the 白話說明 of step 4, no live context, no saved briefing.

## Steps

1. **Refresh the report.** In `~/financer`, run `bash ops/job.sh risk` (it takes the same lock as the timers, so it never overlaps the 15:40 / 21:30 runs) and read the new line at the end of `data/logs/cron.log`.
   - `exit=0`: fine. `exit=3`: some sources were missing, and the report says which; carry on.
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
     - Add the overnight report's 美國恐慌 line (VIX against VIX3M: inverted or not, and the bold row of its table next to 任一天) and its 美國利率與信用 rows (10-year yield, high-yield and Baa spreads, the St. Louis Fed stress index) as background, not as a call on the open.
   - **盤中**:
     - TAIEX and holdings from `https://mis.twse.com.tw/stock/api/getStockInfo.jsp?ex_ch=tse_t00.tw|tse_0050.tw|…&json=1&delay=0`.
     - Turnover so far from `https://mis.twse.com.tw/stock/data/mis_ohlc_TSE.txt`, where `staticObj.tz` is in 元.
     - The TX day session uses the TAIFEX call above with `MarketType "0"`.
     - Add the US futures and TWD as above.
   - **盤後**: today's close and change. Then say which parts of today's report are already in and which wait for the 15:40 / 21:30 runs. After 15:00, add the TX night session.
3. **Sanity checks.**
   - If the VIX close moved more than 40% from the previous day, open TAIFEX's intraday file (`https://www.taifex.com.tw/cht/7/getVixData?filesname=YYYYMMDD`, cp950) and say when the jump happened before trusting it.
   - Any figure that cannot be fetched is 「資料未提供」. Never fill it from memory.
4. **Write the briefing.**
   - Lead with the lights table and 組合判讀, copied verbatim from the report.
   - Then the report's 參考指標 in one short table: 位置 (how far below the 250-day high, above or below 年線), 乖離 (the close against 月線 and 季線), 連漲連跌 (today's run, and its row of the next-day table next to 任一天), 市場寬度 (stocks up / down), 估值 (latest monthly P/E, its percentile and the rough estimate for today) and KD (K, D, state). For each, put the bold row for today's state next to the 任一天 row. They have no lights: present them as what followed that state in the past, never as a signal to buy or sell.
   - Then what changed since the previous trading day: lights that switched, foreign flows, 投信, 自營商, margin. Add the month-to-date row of the report's 誰在買 table (外資, 投信, 自營商, 其他) and, in the first briefing of a month, last month's row too. For the maintenance ratio, lower is worse; say which way it moved in those words.
   - Then the live context table, with each figure's source and time.
   - Then what to watch next, including when forced selling from recent margin calls would land: a call leaves two business days to top up, and selling starts around the third trading day. Present that timing as approximate.
     - The call line is the account's 整戶擔保維持率 below 120% since 2026-11-24, a temporary 金管會 measure with no end date (130% before it). Before quoting it, check the news for whether 130% has been restored, and name the line in force.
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
     - Then the 參考指標. For each, say whether today's bold row differs from 任一天, or that it 「沒多說什麼」. Keep 再跌 ≥ 5% 的機率 (how bumpy the next month may be) apart from 20 日後平均 (direction). Say that an average is not a forecast.
     - If a scenario was tracked, give one plain line on it: which signals point its way and which point against it.
     - Close with one sentence that names the situation (for example 「外資撤資型」, or 「散戶融資還沒退，恐慌已經有了」) and the one thing to watch. When that is the 150% line, use the basket-and-index wording above.
     - Explain a term in a few words only where it first appears in the section. Keep the section short, about 10–15 lines.
5. **Save it** to `~/financer/data/risk/<YYYY-MM-DD>-<label>.md`, using today's Taipei date.
   - Put a line with the generation time under the title.
   - A rerun of the same label on the same day overwrites the file.
   - Never write `<YYYY-MM-DD>.md`: that file is risk.py's own report.
6. **Reply** with the briefing and the saved path.

## Rules

- This is data and frameworks, never buy/sell instructions, target prices or entry/exit levels. End with 「以上是資料整理，不是買賣建議。」
- Cite the source and time of every live figure (證交所 / 期交所 / Yahoo, HH:MM).
- Do not commit anything in `~/financer`.
