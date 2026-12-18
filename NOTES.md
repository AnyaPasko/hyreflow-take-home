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
