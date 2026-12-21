# Hyreflow analytics take-home

A Postgres analytics database built from `raw/`, a merged people table, and answers to the seven team questions.

**Start here:** https://anyapasko.github.io/hyreflow-take-home/case-study.html: what to do, the 7 findings and how the data is built.

**Full report:** https://anyapasko.github.io/hyreflow-take-home/ (every answer with charts, plus the data-quality table).

## Rebuild

Needs Docker (with Compose) and `make`.

```bash
make rebuild
```

This starts Postgres 16, loads every file in `raw/` unchanged, runs dbt (all models and tests) and writes the report (`docs/index.html`) and the case study (`docs/case-study.html`). It drops and rebuilds everything from scratch each time, so running it twice gives the same result.

| Command | What it does |
|---|---|
| `make rebuild` | Everything: database, load, dbt build + tests, report |
| `make transform` | dbt only (models and tests) |
| `make report` | Rebuild the report and the case study from the metric views |
| `make psql` | Open a SQL prompt on the database |
| `make down` | Stop and delete the database |

Postgres runs on `localhost:5433` (user `postgres`, password `postgres`, database `analytics`), so it won't clash with a local Postgres on 5432.

## How it's built

```
raw/ files
  → raw           loaded as-is (text and jsonb), loader/load_raw.py
  → staging       cleaned, typed, deduplicated: one model per source
  → intermediate  people matching, run timings, cache replay, revenue by month
  → marts         people, person_source_map, runs, provider calls, customers, MRR
  → metrics       one view per business metric (the semantic layer)
  → report        docs/index.html, reads only the metric views
```

- **dbt + Postgres.** Every fix is SQL in a model, so it's reviewable and reruns on every build.
- **Seeds for mappings** (`dbt/seeds/`): internal workspaces, UTM spellings, cities, title abbreviations, FX rates, channel rules. Changing a mapping is a CSV edit, not a code change.
- **Semantic layer.** Each metric is defined once in `dbt/models/metrics/` and catalogued in `_metrics.yml`: the question it answers, who asked, grain, what's included and excluded, caveats, and the decision it informs. The report and anyone querying the database use the same definitions.
- **Tests.** dbt schema tests plus 19 custom tests in `dbt/tests/` that check logic rather than fixed numbers, e.g. the deduplication keeps every call, the MRR bridge adds up, metric totals reconcile with the underlying tables, and no merged person has two LinkedIn profiles.

## Data problems found and fixed

Counts are rows affected in the raw data. The report recomputes the main ones on every build.

| Problem | Rows affected | Fix | Where |
|---|---|---|---|
| Provider calls change schema on 20 Oct: fields renamed (`id`→`call_id`, `ts`→`called_at`, …), epoch ms → ISO time, cost in dollars → cents | 153,008 lines in the new schema | Both versions mapped to one schema; `to_timestamp(ts/1000)` in UTC; cents ÷ 100 | `stg_provider_calls.sql` |
| Exact duplicate provider-call lines (each copy right after the original, in all 91 files) | 2,159 | One row per `call_id`; a test proves the copies are byte-identical | `stg_provider_calls.sql`, `tests/assert_provider_call_duplicates_are_identical.sql` |
| Provider names in UPPER case on some lines | 120,161 | Lowercased | `stg_provider_calls.sql` |
| Non-200 calls (429, 503): result `error` before 20 Oct, NULL after | 8,741 | `result = 'error'`; not counted against quota | `stg_provider_calls.sql` |
| Run `status` in 11 spellings | 1,378 | Mapped to succeeded / failed / cancelled / running | `stg_enrich_runs.sql` |
| Runs stuck at `running` with a stale heartbeat | 124 | Flagged `is_stuck`; reported as "never finished", not dropped | `stg_enrich_runs.sql` |
| `started_at` a few seconds before `created_at` (clock skew) | 117 | Queue time floored at 0; flagged | `stg_enrich_runs.sql` |
| `byok` in 8 formats; 5 workspaces empty | 23 | Boolean; empty = managed keys (tested against the key type on their calls) | `stg_workspaces.sql`, `tests/assert_byok_flag_matches_call_keys.sql` |
| Internal / test workspaces mixed with customers | 3 workspaces | Flagged and excluded from business metrics | `seeds/internal_workspaces.csv` |
| Plan-history timestamps with no time zone | 20 of 83 | Read as UTC (per DATA.md) | `stg_workspace_plan_history.sql` |
| LinkedIn ad spend in AED for Jun–Sep | 122 (AED 58,199 = $15,847) | Converted at the 3.6725 USD peg | `stg_ad_spend.sql`, `seeds/fx_rates.csv` |
| UTM sources in many spellings (`adwords`/`google`, `fb`/`meta`/`instagram`, `lnkd`/`linkedin`) | 29 signups | Mapped to one source; mediums and campaigns normalised | `seeds/utm_source_aliases.csv`, `macros/cleaning.sql` |
| Product event timestamps with local offsets | 32,226 | Converted to UTC | `stg_product_events.sql` |
| CRM names stored as `LAST, First` in `last_name` | 61 | Split and swapped | `stg_crm_contacts.sql` |
| CRM phones in 4 formats plus placeholders (`n/a`, `-`, `null`) | 978 | E.164; placeholders → NULL | `stg_crm_contacts.sql`, `macros/cleaning.sql` |
| Cities in several spellings (`München`/`Munich`, `Bangalore`, `… Area`, `, Country`) | 1,456 (CRM + scraped) | Canonical city name | `seeds/city_aliases.csv` |
| Scraped headline mixes title and company (`EM @ Acme`, `Recruiter at X`) | 1,160 split; 382 title only | Split on ` \| `, ` @ `, ` at ` | `stg_scraped_profiles.sql` |
| Title abbreviations (`AE`, `EM`, `Sr SWE`, `Data Eng.`) | all sources | Mapped to full titles | `seeds/title_aliases.csv` |
| LinkedIn URLs in 5+ formats | 3,564 | Reduced to the profile slug | `macros/cleaning.sql` |
| Personal emails on anonymised domains (`gmail.example`) | 471 vendor + 219 CRM | Flagged `is_personal_email`; still used for matching, but a work email wins in `people` | `macros/cleaning.sql` |
| Same person in several records and sources | 4,966 records → 2,901 people | People merge, below | `models/intermediate/people/` |

**Found, documented, not changed** (the raw data is what really happened; changing it would hide the problem):

| Finding | Rows | How it's handled |
|---|---|---|
| Overcharging on 3 Nov only: 32 of 94 charged runs billed ~17% too much | 105 credits | Kept as billed; listed as a billing bug |
| Stuck runs reserved credits and made calls, but were never charged | 96 runs | Not charging was right (no result shown); listed under "other money out", not leakage (Q7) |
| `finished_at` earlier than the last provider call | 73% of succeeded runs | Time to result = "result shown to the user"; caveat on Q1 |
| Agent loop: `ws_017` sent 1,180 identical runs on 18–19 Nov | 1,180 | Kept; the cache served most for free (Q2) |
| Free cache repeats | 1,288 runs | Replayed the 15-minute rule; it predicts exactly the runs with no calls (tested) |

## People merge

`marts.people` has one row per person; `marts.person_source_map (source, record_id, person_id, match_rule)` maps every vendor, CRM and scraped record to one person.

Records are joined into one person when any rule links them, and links chain (if A↔B and B↔C, all three are one person). **Precision over recall:** a wrong merge mixes two people's contact details, which is worse than a missed one, so uncertain pairs go to `possible_matches` for review instead.

| # | Rule | Why it's safe |
|---|---|---|
| 1 | Same email (any source, personal emails included) | An email belongs to one person |
| 2 | Same LinkedIn profile slug | A profile belongs to one person |
| 3 | Same name + company, scraped ↔ CRM only | These two sources share no email or LinkedIn, so this is their only link. Only when the name + company is unique in both, absent from the vendor data, and the cities don't contradict |
| 4 | Same name + company + city between two groups | Only when exactly two groups share it and nothing contradicts it: no two different LinkedIn profiles, no two different work emails at the same company |

**Which value wins** in `people`: name CRM > vendor > scraped; email CRM > vendor work > vendor personal; phone CRM (the only source with phones); LinkedIn scraped > vendor; title, company and city from the most recent record.

**Checks that fail the build:** every record is mapped exactly once; no person has two LinkedIn profiles or two different names; no email belongs to two people. A warning fires for any person with more than 6 records.

**Example of what the checks caught:** the first version of rule 3 merged two Lukas Richters at Boldharbor (a London recruiter and an Abu Dhabi AE with different LinkedIn profiles). The identity test failed, and rule 3 now requires the name to be absent from the vendor data and the cities to agree.

Result: **4,966 records → 2,901 people.** 156 same-name pairs remain in `possible_matches` (40 at the same company, 116 where one side has no company), e.g. three Arjun Müllers at Boldharbor in Bengaluru.

## Answers

Full answers with charts are in the [report](https://anyapasko.github.io/hyreflow-take-home/). In short:

| # | Question | Answer | Metric views |
|---|---|---|---|
| Q1 | Is enrichment slow? | Mostly no: a typical run takes 32 s. But on weekdays 07–11 UTC ~60% of runs wait over 2 minutes for a worker. | `metric_enrichment_latency_weekly`, `metric_enrichment_queue_by_hour` |
| Q2 | Who eats provider quota; will we run out? | Northpoint Recruiting makes 33% of calls. Phone provider_e hit 106% of quota in November and runs out again around 29 Dec. | `metric_quota_usage_monthly`, `metric_quota_usage_by_workspace` |
| Q3 | Are we losing money on any customers? | Not overall ($37.2k revenue vs $2.8k provider cost), but a phone number costs ~$0.41 and Scale pays $0.25. | `metric_customer_margin_monthly`, `metric_unit_economics_by_field` |
| Q4 | Are we growing? | MRR grew ~7× Jun→Oct ($2.0k → $13.9k), then fell 32% in November: 16 cancellations right after the 3 Nov CRM redesign. | `metric_growth_monthly` |
| Q5 | How many unique people; which source to trust? | 2,901. Vendor is widest but oldest, scraped freshest, CRM the only source of phones. | `metric_people_source_overlap`, `metric_people_source_quality` |
| Q6 | Which channels bring paying customers, at what cost? | LinkedIn ads ($1.31 back per $1) and partner referrals (free). Meta and generic Google don't pay back. | `metric_channel_performance` |
| Q7 | MRR, how it moves, where we leak revenue | $9.5k after November churn. ~$3.2k leaked Sep–Nov: failed payments never chased ($2.1k) and cancelled accounts kept on paid plans ($1.1k). Refunds and crashed runs are listed separately, not as leakage. | `metric_mrr_movements_monthly`, `metric_revenue_leakage`, `metric_other_money_out` |

## Key decisions

- **Postgres + dbt + Docker:** boring, standard, one command; runs on any laptop.
- **Fix in staging, never edit `raw`:** the raw schema stays a faithful copy, so every fix can be traced and re-run.
- **Test logic, not numbers:** tests check that things reconcile (calls ↔ runs, metrics ↔ marts, MRR bridge) so they keep working when the data changes.
- **Plotly HTML report on GitHub Pages:** opens from a link with no setup. I first planned Evidence, but it now needs a running server.
- **First-touch attribution for Q6:** 15 signups found Hyreflow elsewhere and searched Google just before signing up; last touch would credit Google wrongly.
- **Internal workspaces excluded** from business metrics but shown in Q2, because they do use real quota.

## What I'd do next

- **Agent-ready semantic layer:** a Claude data skill that teaches an agent the metric catalogue and the gotchas in `NOTES.md`, so it answers from metric views instead of writing raw SQL. Then evals: the seven questions as test cases with known answers.
- **Incremental models** for provider calls and runs as volumes grow, with daily partitions.
- **Orchestration and ingestion:** a scheduled run (Dagster or Airflow) and alerts when a test fails.
- **Review loop for `possible_matches`:** confirmed pairs feed back as a seed, so the merge improves without loosening the rules.
- **Fix the billing gaps at the source:** retry failed payments, downgrade cancelled accounts to free, release credits on stuck runs.

## Repo layout

```
loader/load_raw.py        load raw/ into the raw schema
dbt/models/staging/       one cleaned model per source
dbt/models/intermediate/  people matching, enrichment, finance, marketing
dbt/models/marts/         people, person_source_map, possible_matches, facts and dims
dbt/models/metrics/       metric views + _metrics.yml catalogue
dbt/seeds/                mappings (internal workspaces, aliases, FX, channel rules)
dbt/tests/                custom logic tests
report/build_report.py    builds docs/index.html from the metric views
case-study/build_story.py builds the case study (docs/case-study.html) from the same views
INTENT.md                 goals, scope and success criteria
NOTES.md                  running log of data findings
```
