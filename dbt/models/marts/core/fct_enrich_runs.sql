-- One row per enrichment run, with timings, outcome and provider-call totals.
--
-- outcome gives every run exactly one label, so no run can silently drop out of a metric:
--   free_repeat     served from the 15-minute cache, no provider calls
--   never_finished  stuck in 'running': worker died, never re-queued
--   cancelled       stopped by the user
--   failed          ended with an error
--   succeeded       returned a result
with runs as (
    select * from {{ ref('stg_enrich_runs') }}
)

select
    runs.run_id,
    runs.workspace_id,
    runs.user_id,
    runs.run_source,
    runs.tool,
    runs.created_at,
    date_trunc('week', runs.created_at)::date                         as created_week,
    date_trunc('month', runs.created_at)::date                        as created_month,
    runs.started_at,
    runs.finished_at,
    runs.status,
    case
        when free.is_free_repeat then 'free_repeat'
        when runs.is_stuck then 'never_finished'
        else runs.status
    end                                                               as outcome,
    free.is_free_repeat,
    runs.is_stuck,
    runs.has_clock_skew,
    runs.attempt,
    runs.requeue_count,
    runs.requeue_count > 0                                            as was_requeued,
    runs.fields_requested,
    'phone' = any(runs.fields_requested)                              as has_phone,
    runs.row_count,
    greatest(runs.row_count, 1)                                       as persons,
    -- Timings (seconds). Time to result only for runs that returned something.
    runs.queue_seconds,
    case when runs.finished_at is not null and not free.is_free_repeat
        then runs.processing_seconds end                              as processing_seconds,
    case when runs.finished_at is not null and not free.is_free_repeat
        then runs.queue_seconds + runs.processing_seconds end         as time_to_result_seconds,
    -- Provider calls
    coalesce(calls.provider_calls, 0)                                 as provider_calls,
    coalesce(calls.quota_calls, 0)                                    as quota_calls,
    coalesce(calls.error_calls, 0)                                    as error_calls,
    coalesce(calls.rate_limited_calls, 0)                             as rate_limited_calls,
    calls.persons_enriched,
    coalesce(calls.provider_seconds, 0)                               as provider_seconds,
    coalesce(calls.phone_provider_seconds, 0)                         as phone_provider_seconds,
    coalesce(calls.provider_cost_usd, 0)                              as provider_cost_usd,
    coalesce(calls.credits_from_calls, 0)                             as credits_from_calls,
    workspaces.is_byok,
    workspaces.is_internal
from runs
join {{ ref('int_runs_free_repeats') }} as free
    on free.run_id = runs.run_id
left join {{ ref('int_run_call_summary') }} as calls
    on calls.run_id = runs.run_id
left join {{ ref('dim_workspaces') }} as workspaces
    on workspaces.workspace_id = runs.workspace_id
