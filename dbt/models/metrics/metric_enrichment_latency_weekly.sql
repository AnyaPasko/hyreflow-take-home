-- Q1 "Customers say enrichment is slow. Is it?" (definition in _metrics.yml)
-- One row per week x phone group ('yes', 'no', 'all'). Customer workspaces only.
-- Real runs only: free repeats (instant, from cache) and cancelled runs are excluded;
-- runs that never finished are kept and counted, not silently dropped.
-- Only complete weeks: the data ends on Monday 30 Nov, so that last one-day "week"
-- would show a median from a handful of runs. The first week (from Tue 1 Sep) has 6 days and is kept.
with data_end as (
    select max(created_at at time zone 'UTC')::date as last_day
    from {{ ref('fct_enrich_runs') }}
),

runs as (
    select runs.*
    from {{ ref('fct_enrich_runs') }} as runs
    cross join data_end
    where not runs.is_internal
      and runs.outcome in ('succeeded', 'failed', 'never_finished')
      and runs.created_week + 6 <= data_end.last_day
),

grouped as (
    select runs.*, case when has_phone then 'yes' else 'no' end as phone_group from runs
    union all
    select runs.*, 'all' from runs
)

select
    created_week,
    phone_group                                                            as has_phone,
    count(*)                                                               as runs,
    count(*) filter (where outcome in ('succeeded', 'failed'))             as finished_runs,
    count(*) filter (where outcome = 'never_finished')                     as never_finished_runs,
    round(100.0 * count(*) filter (where outcome = 'never_finished') / count(*), 2)
                                                                           as never_finished_pct,
    count(*) filter (where was_requeued)                                   as requeued_runs,
    round(percentile_cont(0.5)  within group (order by time_to_result_seconds)::numeric, 1)
                                                                           as p50_time_to_result_s,
    round(percentile_cont(0.95) within group (order by time_to_result_seconds)::numeric, 1)
                                                                           as p95_time_to_result_s,
    round(percentile_cont(0.5)  within group (order by queue_seconds)
          filter (where time_to_result_seconds is not null)::numeric, 1)   as p50_queue_s,
    round(percentile_cont(0.95) within group (order by queue_seconds)
          filter (where time_to_result_seconds is not null)::numeric, 1)   as p95_queue_s,
    round(percentile_cont(0.5)  within group (order by processing_seconds / persons)::numeric, 2)
                                                                           as p50_processing_s_per_person
from grouped
group by created_week, phone_group
