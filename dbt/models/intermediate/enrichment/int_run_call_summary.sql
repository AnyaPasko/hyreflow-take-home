-- Provider-call totals per run: how many calls, how long they took, what they cost.
with calls as (
    select * from {{ ref('stg_provider_calls') }}
),

-- Calls carry no person id. Inside a run, calls are made one person at a time,
-- field by field, so a new person starts whenever the run's first requested field
-- restarts at the first provider of its waterfall. Matches row_count for 99.7% of runs.
calls_with_person as (
    select
        calls.*,
        sum(
            case
                when calls.field = runs.fields_requested[1]
                 and calls.provider = case calls.field
                        when 'email' then 'provider_c'
                        when 'phone' then 'provider_e'
                        else 'provider_d'
                     end
                then 1 else 0
            end
        ) over (partition by calls.run_id order by calls.called_at, calls.call_id) as person_number
    from calls
    join {{ ref('stg_enrich_runs') }} as runs using (run_id)
)

select
    run_id,
    count(*)                                                        as provider_calls,
    count(*) filter (where counts_against_quota)                    as quota_calls,
    count(*) filter (where result = 'error')                        as error_calls,
    count(*) filter (where http_status = 429)                       as rate_limited_calls,
    count(distinct person_number)                                   as persons_enriched,
    sum(latency_ms) / 1000.0                                        as provider_seconds,
    sum(latency_ms) filter (where field = 'phone') / 1000.0         as phone_provider_seconds,
    sum(cost_usd) filter (where key_type = 'managed')               as provider_cost_usd,
    sum(credits)                                                    as credits_from_calls,
    count(*) filter (where result = 'hit')                          as hits,
    count(*) filter (where result = 'miss')                         as misses,
    min(called_at)                                                  as first_call_at,
    max(called_at + latency_ms * interval '1 millisecond')          as last_call_end_at
from calls_with_person
group by run_id
