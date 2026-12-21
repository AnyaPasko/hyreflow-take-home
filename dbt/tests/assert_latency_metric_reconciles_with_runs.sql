-- The Q1 metric counts exactly the customer runs that should be in it:
-- 'all' rows add up to every real (non-free, non-cancelled) customer run in a complete week, and the
-- 'yes' + 'no' rows add up to the 'all' rows.
with metric as (
    select
        sum(runs) filter (where has_phone = 'all')         as all_runs,
        sum(runs) filter (where has_phone in ('yes','no')) as split_runs
    from {{ ref('metric_enrichment_latency_weekly') }}
),

expected as (
    select count(*) as n
    from {{ ref('fct_enrich_runs') }}
    where not is_internal and outcome in ('succeeded', 'failed', 'never_finished')
      -- complete weeks only, same rule as the metric
      and created_week + 6 <= (select max(created_at at time zone 'UTC')::date from {{ ref('fct_enrich_runs') }})
)

select metric.all_runs, metric.split_runs, expected.n
from metric cross join expected
where metric.all_runs <> expected.n or metric.split_runs <> expected.n
