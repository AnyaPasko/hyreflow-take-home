-- Channel totals in the Q6 metric add up to all ad spend, and to all customer signups.
with metric as (
    select sum(spend_usd) as spend, sum(signups) as signups
    from {{ ref('metric_channel_performance') }} where campaign = 'all'
),
spend as (select round(sum(spend_usd)) as spend from {{ ref('stg_ad_spend') }}),
signups as (select count(*) as signups from {{ ref('fct_customer_value') }} where not is_internal)
select metric.spend, spend.spend, metric.signups, signups.signups
from metric cross join spend cross join signups
where abs(metric.spend - spend.spend) > 2 or metric.signups <> signups.signups
