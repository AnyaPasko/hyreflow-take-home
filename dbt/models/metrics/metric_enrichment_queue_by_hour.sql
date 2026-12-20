-- Q1 drill-down: how long runs wait for a worker, by hour of day (UTC), weekdays vs weekends.
-- Customer workspaces, real finished runs, excluding requeued runs (their wait includes a worker crash).
with runs as (
    select
        *,
        extract(hour from created_at at time zone 'UTC')::int as hour_utc,
        case when extract(isodow from created_at at time zone 'UTC') >= 6
            then 'weekend' else 'weekday' end                  as day_type
    from {{ ref('fct_enrich_runs') }}
    where not is_internal
      and outcome in ('succeeded', 'failed')
      and not was_requeued
)

select
    day_type,
    hour_utc,
    count(*)                                                                   as runs,
    count(*) filter (where queue_seconds > 120)                                as runs_waiting_over_2_min,
    round(100.0 * count(*) filter (where queue_seconds > 120) / count(*), 1)   as pct_waiting_over_2_min,
    round(avg(queue_seconds)::numeric, 1)                                      as avg_queue_s,
    round(percentile_cont(0.5) within group (order by queue_seconds)::numeric, 1) as p50_queue_s
from runs
group by day_type, hour_utc
