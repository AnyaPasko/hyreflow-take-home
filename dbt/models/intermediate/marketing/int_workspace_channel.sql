-- Marketing channel per workspace, from the FIRST touch before signup
-- (first-touch attribution: which channel brought them to us in the first place).
with signups as (
    select * from {{ ref('stg_signup_attribution') }}
)

select
    signups.workspace_id,
    signups.signup_at,
    coalesce(by_source.channel, by_referrer.channel, 'Direct')          as channel,
    coalesce(by_source.is_paid, by_referrer.is_paid, false)             as is_paid_channel,
    signups.first_utm_campaign                                          as campaign,
    signups.first_utm_source,
    signups.first_utm_medium,
    signups.first_referrer,
    signups.last_utm_source
from signups
left join {{ ref('channel_rules') }} as by_source
    on by_source.utm_source = signups.first_utm_source
left join {{ ref('channel_rules') }} as by_referrer
    on signups.first_utm_source is null
   and by_referrer.utm_source is null
   and by_referrer.referrer = signups.first_referrer
