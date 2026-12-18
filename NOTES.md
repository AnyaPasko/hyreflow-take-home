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
