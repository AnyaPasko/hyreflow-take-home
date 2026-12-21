# Working notes: data gotchas

A running log of things an expert needs to know about this data. Each entry is
added when it's found. These become the README's data-problems list and the
`skills/hyreflow-data/` skill.

## Provider calls
- Schema changes on 2026-10-20: fields are renamed (`id`→`call_id`, `run`→`run_id`, `ws`→`workspace_id`, `ts`→`called_at`, `latency`→`latency_ms`, `status`→`http_status`, `result`→`outcome`, `key`→`key_type`, `credits`→`credits_charged`).
- Cost unit changes on the same date: `cost_usd` (dollars) → `vendor_cost_cents` (cents).
- `ts` is epoch milliseconds in UTC. Convert with `to_timestamp(ts / 1000)`, not a naive cast.
- Provider names are in mixed case (`PROVIDER_C` / `provider_c`).
- 2,159 rows are exact duplicates.
- Non-200 calls (429, 503) don't count against quota. Their result is `error` before 20 Oct and NULL after.
- Calls don't carry a person id. "Per person" can only be inferred from waterfall order.

## Enrichment runs
- `status` has 11 spellings.
- 124 runs are stuck at `running` with a stale heartbeat.
- 117 runs have `started_at` a few seconds before `created_at` (clock skew).
- Provider calls often continue after `finished_at`. To verify before using `finished_at` for latency.
- `ws_017` ran an agent loop: 1,180 identical runs on 18–19 Nov.

## Workspaces
- Internal/test workspaces: `ws_015` Sales Demo Workspace, `ws_022` zz_test_do_not_use, `ws_030` Internal QA.
- `byok` appears in 8 formats, and NULL means managed keys.

## Marketing
- LinkedIn ad spend is in AED for Jun–Sep, then USD.
- UTM sources and campaigns need mapping (`adwords`/`google`, `lnkd`/`linkedin`, `fb`/`meta`/`facebook`/`instagram`).

## People
- Scraped profiles have no email, and the CRM has no LinkedIn. Scraped ↔ CRM can only match on name + company.
- CRM names are sometimes stored as `"LAST, First"` in `last_name`.
- Phone and city use placeholders: `n/a`, `N/A`, `null`, `-`.

## Found while building staging (18 Dec)
- `workspace_plan_history.effective_from`: 20 of 83 rows are `YYYY-MM-DD HH:MM:SS` with no zone, read as UTC (DATA.md: UTC unless an offset is given).
- Empty `byok` on 5 workspaces: all their provider calls use managed keys, so empty = not BYOK (tested).
- Provider calls: the 2,159 duplicate lines are byte-identical copies (tested), so keeping one is safe. They are spread across all 91 daily files (1–70 per file), each copy sits right after the original in the same file, and no call appears twice across days. This looks like a logging retry, not a real second call.
- CRM phones come in 4 formats (`+1 555 555 5555`, `1-555-555-5555`, `(555) 555-5555`, `+15555555555`) plus 5 placeholder spellings; normalised to E.164. 511 CRM contacts have no phone.
- 61 CRM names are reversed (`YOUSEF, Ali` in `last_name`).
- Vendor records carry 1 or 2 emails: 1,694 have one, 471 have two (a work email + a personal `gmail.example` one), 2,636 emails in total. The CRM also has 219 personal emails. Personal emails are flagged (`is_personal_email`); they still identify a person for matching.
- 143 vendor records have no LinkedIn URL. Every scraped profile has one.
- 382 scraped headlines have a title only (no company), e.g. `EM`, `Recruiter`.
- Titles use abbreviations in all sources and in run filters (`AE`, `EM`, `Data Eng.`, `Sr SWE`, `Mktg Manager`), mapped in `seeds/title_aliases.csv`.

## People merge (18 Dec)
- Name + company is unsafe unless checked against ALL sources: there are two Lukas Richters at Boldharbor (London recruiter vs Abu Dhabi AE, different LinkedIn). The first version of rule 3 merged them; the identity test caught it. Rule 3 now requires the name + company to be absent from the vendor data and the cities not to contradict.
- Namesakes at the same company exist on purpose: e.g. two Ali Nassers at Primecrest (`ali.nasser@` in Munich, `ali.nasser2@` in London). A numbered email is a strong hint of a second person.
- 69 people (linked by the same LinkedIn) have different companies in different sources: one source is out of date. Input for Q5 (which source to trust for company).
- Result: 4,966 records -> 3,031 people. 1,476 people have one record; the largest has 4.

## Open questions answered (18 Dec)
- Credits: 1 credit per hit on managed keys (email, linkedin, company), 10 per phone hit, 0 for misses, errors and BYOK. The ledger's charge matches the sum of call credits for 6,332 runs.
- Charge mismatches: on 2026-11-03 only, 32 of 94 charged runs were overcharged by ~17% (105 credits in total). Looks like a billing bug that day (same day as the CRM list views release).
- 96 stuck runs reserved credits and made calls worth 1,584 credits of hits, but were never charged or released: provider cost paid, revenue lost.
- Refunds: 109 runs, 1,579 credits; 44 of them for ws_014. 55 are full refunds of the run's charge.
- Free repeats: replaying the 15-minute rule (anchor = created_at of the last real run, repeats don't extend it) predicts exactly the 1,288 succeeded runs with no calls, and no free run made calls. The cache works as designed.
- Calls inside a run are sequential: the first call starts at started_at and each starts when the previous ends. Persons can be inferred (a new person starts when the first requested field restarts at its first provider); this matches row_count for 99.7% of runs.
- finished_at is often earlier than the last call (73% of succeeded runs, median 9s). Treat finished_at as "result shown to the user" and provider latencies as "where the time goes"; say so as a caveat.

## Q1 findings (20 Dec)
- Typical real run: 32s from submit to result (p50). p95 is ~15 min, and the tail is queue time, not processing.
- Weekdays 07:00–10:59 UTC: ~60% of runs wait over 2 minutes for a worker (avg ~4 min). Every other hour, and weekends: ~0%. Same every week from Sep to Nov. Load at 07–10 is only ~15–25% higher than at 11–12, so it's a hard step, not gradual congestion: suggests a scheduled job or worker schedule taking capacity in that window.
- Requeued runs (361, 4.8%) wait a median ~25 min: the worker died and the run was restarted.
- 124 runs (1.6%) never finished.
- Phone runs: p50 46s vs 28s; processing per person 2.4s vs 1.1s. Overall processing per person rose from 1.07s (Sep) to ~1.5s (Nov) because of the phone mix.

## Q2 findings (20 Dec)
- One customer, ws_014 Northpoint Recruiting (scale), makes 33% of all quota-counting calls. Next biggest ~5% each.
- Internal workspaces (Sales Demo, Internal QA, zz_test) use 8.9% of quota (15.6k calls), incl. 427 phone lookups on provider_e in Nov.
- provider_e (first phone provider) went over quota on 27 Nov (4,891 / 4,600 = 106%). At November's rate, December runs out around 29 Dec. Every other provider is at 37–51%.
- provider_c returned 7,097 HTTP 429s (rate limited) on weekdays from 10 Nov, mostly for ws_014 and ws_054. That's the per-minute speed limit, not the monthly quota (c is at 37%).
- The cache works and ws_017's agent loop was mostly served free, so the loop isn't a quota problem.

## Q3 findings (20 Dec)
- No paying customer loses money overall: Sep–Nov, paid plans brought in $37.2k against $2.8k of provider cost (~92% gross margin on provider cost alone). Only 2 paid workspace-months were slightly negative (ws_005 Truepoint, ws_047 Clearbridge, both Nov, both with no subscription revenue that month).
- Phone is sold below cost: one phone hit costs us ~$0.41 (35% / 25% hit rates on two expensive providers), but customers pay 10 credits = $0.25 on Scale (−$0.16 per hit) and $0.40 on Growth (about −$0.02). Only Starter ($0.50) covers it. Phone is ~half of all provider cost.
- Email on Scale is barely profitable: $0.025 price vs $0.021 cost per hit.
- Free plans cost $90 in provider calls over 3 months (28 workspaces), small.
- Some workspaces pay credits on a paid plan with no subscription revenue (e.g. Boldfield Staffing, Truepoint after cancelling): revenue leakage, for Q7.

## Q4 findings (20 Dec)
- Jun→Oct: MRR $2.0k → $13.9k (about 7×, ~40% a month); paying customers 7 → 39.
- November: 16 subscriptions cancelled in 12 days (6–17 Nov), right after the 3 Nov CRM list views redesign. MRR fell 32% to $9.5k; signups halved (14 → 7). 12 of the 16 stopped using the product entirely.
- The week of 3 Nov, CRM views fell 37% and logins 44% week on week; weekly active customers went from 63 to 40 by mid-November. The timing matches the redesign; the data shows correlation, not cause.
- 4 of the cancelled customers kept enriching on a paid plan after cancelling (ws_005, ws_006, ws_036, ws_069): leakage for Q7.

## Q7 findings (20 Dec)
- MRR bridge: Jun $2.0k → Oct $13.9k, driven by new customers and, in October, $3.2k of upgrades. November: only $0.4k new, $4.8k churned (16 customers), ending $9.5k. No downgrades at all.
- Leakage Sep–Nov ≈ $3.5k, about 9% of the $37k collected:
  - $2,140: 10 failed invoices never recovered (6 customers). No retry ever succeeded, and the customers kept using the product (311 runs after their first failure). ws_050 failed 3 times, ws_031 and ws_013 twice.
  - $1,096: 4 customers cancelled but stayed on a paid plan in the product and kept enriching (50 runs): the plan isn't downgraded on cancellation.
  - $199: 1 refunded invoice. ~$43: credits never charged on stuck runs. ~$40: credits refunded.
- About $845 of November's $9.5k MRR (~9%) belongs to subscriptions whose latest invoice failed: MRR on paper, not cash.
- Void invoices (3) are corrected duplicates, not leakage.

## Q5 findings (20 Dec)
- 4,966 records → 2,901 unique people after rule 4 (3,031 before). Each source adds people no other source has (vendor-only 729, scraped-only 419, CRM-only 383).
- Coverage: vendor has email, title, company for everyone and LinkedIn for 93%; CRM is the only source with phones (59%); scraped has LinkedIn, title and city for everyone but company for only 75%.
- Freshness: vendor data is the oldest (avg ~4 months, some from January); scraped is the freshest (October, ~1.5 months); CRM in between.
- Agreement: cities always agree; companies agree 93–100%; titles agree only ~80%, mostly synonyms (Software Developer vs Engineer, Recruiter vs Talent Acquisition, Sales Lead vs Head of Sales), not job changes. When scraped and vendor disagree on a company, the scraped record is the newer one in ~65% of cases.
- Trust rules used in `people`: email CRM > vendor work email; phone CRM; LinkedIn scraped/vendor; title, company, city most recent observation.

## People merge: rule 4 added (20 Dec)
- Reviewing possible_matches showed ~150 pairs with the same name, company and city (mostly the same title too) that the merge had kept apart, e.g. a CRM contact saved with a personal gmail and a vendor record with the work email.
- Rule 4 joins two groups when they share name + company + city, exactly two groups have that combination, and nothing contradicts it (no two different LinkedIn profiles, no two different work emails at the same company domain).
- Result: 130 groups joined; 3,031 → 2,901 people. Same-company possible matches fell from 170 to 40 (the rest are ambiguous, e.g. three Arjun Müllers at Boldharbor in Bengaluru, or show conflicting proof like emma.menon@ vs emma.menon2@). All identity tests still pass.

## Q6 findings (20 Dec)
- Channels by first touch (seeds/channel_rules.csv). 70 customer signups, $50.6k ad spend Jun–Nov.
- LinkedIn Ads (talent_leaders_abm): 17 signups, all 17 paid, 11 still paying ($5.4k MRR). $23.3k spend → $1,370 per paying customer; revenue collected $30.6k = $1.31 per $1 spent. The only paid channel that has already paid for itself.
- Partner referrals: 8 signups, 7 paid, 6 still paying, $20.7k collected, $0 spend. Best channel.
- Google Ads: 15 signups, 7 paid. Generic campaign: $13.0k spend, 4 paying, $0.15 back per $1. Brand search: $5.7k, 3 paying, $0.84 per $1, but brand search mostly captures people who already know Hyreflow.
- Meta Ads: 13 signups, only 2 paid and both have left. $8.7k spend, $4,330 per paying customer, $0.51 per $1.
- Attribution matters: 15 signups first came from another channel and searched Google right before signing up. Last-touch would wrongly credit Google.

## Leakage definition tightened (21 Dec)
- Leakage now means revenue earned, or that should have been earned, but not collected: failed payments never recovered ($2,140) and paid plan kept after cancelling ($1,096). Total $3,236, was $3,518.
- Moved out to metric_other_money_out: refunded invoice ($199) and credits refunded (~$40) are choices Hyreflow made; stuck runs never charged (~$43) gave the customer no result, so not charging was right and the real loss is provider cost.
