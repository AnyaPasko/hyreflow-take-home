-- Fixes: LinkedIn spend is in AED until September and in USD after -> always USD.
select
    spend.date::date                                   as spend_date,
    lower(trim(spend.platform))                        as platform,
    platform_map.source,
    {{ normalise_campaign('spend.campaign') }}         as campaign,
    upper(trim(spend.currency))                        as currency,
    spend.spend::numeric                               as spend_local,
    round(spend.spend::numeric * fx.usd_per_unit::numeric, 2)   as spend_usd,
    spend.clicks::int                                  as clicks
from {{ source('raw', 'ad_spend') }} as spend
left join {{ ref('fx_rates') }} as fx
    on fx.currency = upper(trim(spend.currency))
left join {{ ref('ad_platform_sources') }} as platform_map
    on platform_map.platform = lower(trim(spend.platform))
