-- One row per enrichment request.
-- Fixes:
--   * status in 11 spellings -> succeeded / failed / cancelled / running
--   * runs stuck in 'running' (worker died, never re-queued) are flagged
--   * started_at a few seconds before created_at (clock skew) -> queue time floored at 0
with source as (
    select * from {{ source('raw', 'enrich_runs') }}
),

typed as (
    select
        run_id,
        workspace_id,
        user_id,
        lower(trim(source))                                  as run_source,
        {{ to_utc('created_at') }}                           as created_at,
        {{ to_utc('started_at') }}                           as started_at,
        {{ to_utc('finished_at') }}                          as finished_at,
        {{ to_utc('heartbeat_at') }}                         as heartbeat_at,
        lower(trim(status))                                  as status_raw,
        case lower(trim(status))
            when 'succeeded' then 'succeeded'
            when 'success'   then 'succeeded'
            when 'failed'    then 'failed'
            when 'error'     then 'failed'
            when 'cancelled' then 'cancelled'
            when 'canceled'  then 'cancelled'
            when 'running'   then 'running'
        end                                                  as status,
        attempt::int                                         as attempt,
        requeue_count::int                                   as requeue_count,
        row_count::int                                       as row_count,
        request_json::jsonb                                  as request,
        fingerprint
    from source
),

data_end as (
    -- The export has no "as of" time, so use the latest timestamp in the file.
    select max(greatest(created_at, coalesce(finished_at, created_at), heartbeat_at)) as as_of
    from typed
)

select
    typed.run_id,
    typed.workspace_id,
    typed.user_id,
    typed.run_source,
    typed.created_at,
    typed.started_at,
    typed.finished_at,
    typed.heartbeat_at,
    typed.status_raw,
    typed.status,
    -- Still 'running' but no heartbeat for over an hour before the data ends:
    -- the worker died and the run was never re-queued.
    (typed.status = 'running'
        and typed.heartbeat_at < data_end.as_of - interval '1 hour')        as is_stuck,
    typed.started_at < typed.created_at                                     as has_clock_skew,
    greatest(extract(epoch from typed.started_at - typed.created_at), 0)    as queue_seconds,
    extract(epoch from typed.finished_at - typed.started_at)                as processing_seconds,
    typed.attempt,
    typed.requeue_count,
    typed.row_count,
    typed.request ->> 'tool'                                                as tool,
    array(select jsonb_array_elements_text(typed.request -> 'fields'))      as fields_requested,
    typed.request -> 'filters'                                              as filters,
    typed.fingerprint
from typed
cross join data_end
