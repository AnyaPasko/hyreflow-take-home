-- One row per subscription. MRR normalises annual plans to a monthly amount.
select
    subscription_id,
    workspace_id,
    lower(trim(plan))                              as plan,
    lower(trim(billing_period))                    as billing_period,
    price_usd::numeric                             as price_usd,
    case lower(trim(billing_period))
        when 'annual'  then price_usd::numeric / 12
        when 'monthly' then price_usd::numeric
    end                                            as mrr_usd,
    {{ to_utc('started_at') }}                     as started_at,
    {{ to_utc('ended_at') }}                       as ended_at,
    lower(nullif(trim(end_reason), ''))            as end_reason
from {{ source('raw', 'subscriptions') }}
