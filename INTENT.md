# Intent

## In one sentence

Build **one trusted, rebuildable data foundation for Hyreflow** where every business metric is **defined once, tested, and explained**, so that founders, teams and AI agents all get **the same correct answer** to the same question.

## The 30-second pitch

Hyreflow's data is spread across billing, product, provider logs, marketing and three people sources. Each has its own formats, duplicates and gaps. Today, answering "are we losing money on any customer?" means one-off SQL, and two people can get two different numbers.

This project turns `raw/` into a Postgres analytics database with **clean, tested tables**, **one row per real person**, and **named business metrics** (MRR, margin per customer, quota burn, latency, CAC), each defined once alongside the decision it informs. The 7 team questions are answered **from those metrics** in a guided report, which shows how the next 100 questions could be answered the same way, by people or by an agent.

## Value opportunity

- **Time:** a question that takes hours of ad-hoc SQL becomes a page or a metric lookup that takes minutes.
- **Cost:** agents query small, curated metric views instead of exploring raw tables, which means fewer tokens, fewer retries and fewer wrong answers.
- **Better decisions:** numbers are accurate (problems fixed and tested) and current (one command rebuilds everything), so decisions on pricing, quota, channels and churn rest on facts.

## Who it's for

| Who | Their question | What they get |
|---|---|---|
| Founder | Is enrichment slow? Are we growing? Losing money on anyone? | Clear answers they can trust for investors |
| Ops | Who eats provider quota? Will we run out? | Quota burn by provider and workspace, with a projection |
| Data | How many unique people? Which source wins for what? | Merged people, a source map, field-level trust rules |
| Marketing | Which channels bring paying customers, at what cost? | Clean channels and CAC per paying customer |
| RevOps | What's MRR, how is it moving, where are we leaking? | MRR movements and leakage cases |
| Future agent / MCP tools | Any metric question | Deterministic metric views and a catalogue, not free-form SQL |
| Reviewer (Vijay) | Does it run? Does the merge hold up? | `make rebuild`, tests, a README of every problem and decision |

## Why this approach

- **Trust before insight.** Every data problem is fixed first, counted and documented.
- **Define once, reuse everywhere.** The report and any agent read the same metric views.
- **Deterministic beats clever.** The same question always returns the same number.
- **Boring tools.** Postgres, dbt, Docker and Plotly. One command.

## Success criteria

1. `make rebuild` works from a fresh clone with only Docker installed.
2. Running it twice gives identical results.
3. The README lists every data problem: what it is, rows affected, the fix, and the file it lives in.
4. `people` + `person_source_map`: every source record is mapped exactly once, and tests guard against bad merges.
5. All 7 questions are answered: the answer, the decision it informs, a chart, and how it's calculated.
6. Every answer comes from a named metric in the catalogue.
7. Anya can explain every rule and number.
8. Each answer has at least one test that locks its key number (answer tests), usually a reconciliation between two independent sources.

## Scope

**In**
- Raw → staging → intermediate → marts, with dbt tests.
- Metric views + a metric catalogue (definition, grain, caveats, decision informed).
- **Guided Plotly report** (one HTML page), published to GitHub Pages so it opens from a link:
  - *Start here:* 7 cards, each a question with its one-line answer.
  - *Each answer page:* answer → what to do → chart with filters → how it's calculated.
  - *Data quality:* problems found and fixed.
- README: link to the report, rebuild command, architecture, data problems, merge rules, metric catalogue.

**Stretch (only after the merge tests pass)**
- *Explore page:* pick a question type, metric and dimension to get a chart and its SQL.
- Data skill + agent evals: the skill (`skills/hyreflow-data/`, built from `NOTES.md`) holds expert knowledge about the tables. It points to the catalogue and never redefines a metric. `evals/cases.yml` has ~10 questions (the 7 from the brief + 3 off-script), each with the expected metric and expected answer, taken from the answer tests. These are run once manually with Claude Code using the skill, and the pass/fail results go in the README.

**Out**
- A chatbot, LLM calls, or text-to-SQL.
- Automated LLM eval runs inside the rebuild (they need API keys and aren't deterministic).
- Streamlit, Cube, MetricFlow. One app and plain SQL views are enough.
- Orchestration, incremental loads, partitioning. The data is small; production needs are noted in the README.

## Plan

| When | Milestone | Done when |
|---|---|---|
| Thu 17 | Skeleton + raw load | `make rebuild` loads 16 raw tables on Anya's Mac |
| Fri 18 | Staging + fixes | One staging model per source; problem list with row counts |
| Sat 19 | People merge | `people` + `person_source_map` built and tested |
| Sun 20 | Marts, metrics, report | Plotly report renders from metric views |
| Mon 21 | README, fresh-clone test, send | Repo and report public; email sent |

## Key decisions

| Decision | Why |
|---|---|
| Load raw as text / jsonb, clean in dbt | No row is lost at load time; every fix is visible and tested |
| Full rebuild each time | The simplest guarantee of idempotency at this size |
| dbt over SQLMesh | The market default, familiar to reviewers |
| Precision over recall in the merge | Merging two different people is worse than leaving one split |
| Scraped ↔ CRM match on name + company, never name alone | 288 names repeat in the CRM |
| Metric views as the semantic layer | One definition for the report and agents, no new tool |
| Plotly HTML page (not Evidence: it now needs a live server) | Value from a link, with no setup for the reader |
| Exclude internal/test workspaces | Demo, QA and test accounts aren't customers |

## Risks

| Risk | Mitigation |
|---|---|
| Scope creep | No stretch work until the merge tests pass |
| Rebuild fails on the reviewer's machine | Docker only; test from a fresh clone |
| Wrong business assumption | Verify against data; state each assumption as a caveat |
| Arriving after a hire is made | Send by Monday at the latest |

## Open questions to verify in the data

- Are credits charged 1 per hit (and 10 for phone)? Does the ledger match the provider calls?
- Are the 1,288 runs with no provider calls the free 15-minute repeats?
- Why do provider calls continue after `finished_at`, and what is the true run duration?
- Do the 19 paid-plan workspaces without an active subscription still get paid-plan pricing?
