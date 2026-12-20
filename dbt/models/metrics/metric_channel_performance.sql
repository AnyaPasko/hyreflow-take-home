-- Q6 "Which channels bring us customers who actually pay, and what does each cost?"
-- One row per marketing channel and campaign (campaign is 'all' for the channel total).
-- Customer workspaces only; first-touch attribution; spend and revenue June-November 2026.
with customers as (
    select *, subscription_paid_usd + credit_revenue_usd as revenue_collected_usd
    from {{ ref('fct_customer_value') }}
    where not is_internal
),

spend as (
    select
        case spend.source
            when 'google' then 'Google Ads'
            when 'linkedin' then 'LinkedIn Ads'
            when 'meta' then 'Meta Ads'
        end                                       as channel,
        spend.campaign,
        sum(spend.spend_usd)                      as spend_usd,
        sum(spend.clicks)                         as clicks
    from {{ ref('stg_ad_spend') }} as spend
    group by 1, 2
),

customers_by_level as (
    select channel, coalesce(campaign, 'none') as campaign, is_paid_channel, ever_paid,
           mrr_end_of_november_usd, revenue_collected_usd
    from customers
    union all
    select channel, 'all', is_paid_channel, ever_paid,
           mrr_end_of_november_usd, revenue_collected_usd
    from customers
),

spend_by_level as (
    select channel, campaign, spend_usd, clicks from spend
    union all
    select channel, 'all', sum(spend_usd), sum(clicks) from spend group by channel
),

customer_totals as (
    select
        channel,
        campaign,
        count(*)                                                as signups,
        count(*) filter (where ever_paid)                       as paying_customers,
        count(*) filter (where mrr_end_of_november_usd > 0)     as still_paying_customers,
        sum(mrr_end_of_november_usd)                            as mrr_end_of_november_usd,
        sum(revenue_collected_usd)                              as revenue_collected_usd,
        bool_or(is_paid_channel)                                as is_paid_channel
    from customers_by_level
    group by channel, campaign
)

select
    coalesce(customer_totals.channel, spend_by_level.channel)                    as channel,
    coalesce(customer_totals.campaign, spend_by_level.campaign)                  as campaign,
    coalesce(customer_totals.is_paid_channel, true)                              as is_paid_channel,
    coalesce(customer_totals.signups, 0)                                         as signups,
    coalesce(customer_totals.paying_customers, 0)                                as paying_customers,
    round(100.0 * customer_totals.paying_customers / nullif(customer_totals.signups, 0), 1)
                                                                                 as signup_to_paying_pct,
    coalesce(customer_totals.still_paying_customers, 0)                          as still_paying_customers,
    round(coalesce(customer_totals.mrr_end_of_november_usd, 0), 0)               as mrr_end_of_november_usd,
    round(coalesce(customer_totals.revenue_collected_usd, 0), 0)                 as revenue_collected_usd,
    round(coalesce(spend_by_level.spend_usd, 0), 0)                              as spend_usd,
    spend_by_level.clicks,
    round(spend_by_level.spend_usd / nullif(customer_totals.paying_customers, 0), 0)
                                                                                 as cost_per_paying_customer_usd,
    round(customer_totals.revenue_collected_usd / nullif(spend_by_level.spend_usd, 0), 2)
                                                                                 as revenue_per_dollar_spent
from customer_totals
full outer join spend_by_level
    on spend_by_level.channel = customer_totals.channel
   and spend_by_level.campaign = customer_totals.campaign
