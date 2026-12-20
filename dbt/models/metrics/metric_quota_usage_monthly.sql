-- Q2 "Are we going to run out?" (definition in _metrics.yml)
-- One row per provider x month: calls that count against quota vs the quota bought.
-- Actual months (Sep-Nov) plus a projected December at November's daily rate.
with actual as (
    select
        provider,
        called_month                                    as month,
        count(*) filter (where counts_against_quota)    as quota_calls,
        count(*) filter (where http_status = 429)       as rate_limited_calls
    from {{ ref('fct_provider_calls') }}
    group by provider, called_month
),

last_month as (
    select max(month) as month from actual
),

projection as (
    select
        actual.provider,
        (actual.month + interval '1 month')::date                       as month,
        -- November's daily rate x days in December
        round(actual.quota_calls::numeric
              / extract(day from (actual.month + interval '1 month' - interval '1 day'))
              * extract(day from (actual.month + interval '2 month' - interval '1 day')))::int
                                                                         as quota_calls,
        null::bigint                                                     as rate_limited_calls,
        actual.quota_calls::numeric
              / extract(day from (actual.month + interval '1 month' - interval '1 day'))
                                                                         as daily_rate
    from actual
    join last_month on last_month.month = actual.month
),

combined as (
    select provider, month, quota_calls, rate_limited_calls, false as is_projection, null::numeric as daily_rate
    from actual
    union all
    select provider, month, quota_calls, rate_limited_calls, true, daily_rate
    from projection
)

select
    combined.provider,
    combined.month,
    combined.is_projection,
    combined.quota_calls,
    quotas.monthly_quota_calls                                               as quota,
    round(100.0 * combined.quota_calls / quotas.monthly_quota_calls, 1)       as pct_of_quota_used,
    combined.quota_calls > quotas.monthly_quota_calls                         as over_quota,
    -- For the projected month: the day of the month the quota would run out at this rate.
    case when combined.is_projection and combined.quota_calls > quotas.monthly_quota_calls
        then (combined.month + (ceil(quotas.monthly_quota_calls / combined.daily_rate) - 1) * interval '1 day')::date
    end                                                                       as projected_run_out_date,
    combined.rate_limited_calls
from combined
left join {{ ref('stg_provider_quotas') }} as quotas
    on quotas.provider = combined.provider
   and quotas.month = combined.month
