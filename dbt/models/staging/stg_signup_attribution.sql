-- One row per workspace signup.
-- Fixes: UTM values in many spellings (Google / google / adwords, fb / meta / instagram,
-- CPC / cpc / paid, Paid-Social / paid_social, campaign case and hyphens).
with source as (
    select * from {{ source('raw', 'signup_attribution') }}
)

select
    source.workspace_id,
    {{ to_utc('source.signup_at') }}                                     as signup_at,
    first_src.source                                                     as first_utm_source,
    {{ normalise_medium('source.first_utm_medium') }}                    as first_utm_medium,
    {{ normalise_campaign('source.first_utm_campaign') }}                as first_utm_campaign,
    lower(nullif(trim(source.first_referrer), ''))                       as first_referrer,
    last_src.source                                                      as last_utm_source,
    {{ normalise_medium('source.last_utm_medium') }}                     as last_utm_medium,
    {{ normalise_campaign('source.last_utm_campaign') }}                 as last_utm_campaign,
    source.landing_page,
    lower(trim(source.first_utm_source))                                 as first_utm_source_raw,
    lower(trim(source.last_utm_source))                                  as last_utm_source_raw
from source
left join {{ ref('utm_source_aliases') }} as first_src
    on first_src.raw_source = lower(trim(source.first_utm_source))
left join {{ ref('utm_source_aliases') }} as last_src
    on last_src.raw_source = lower(trim(source.last_utm_source))
