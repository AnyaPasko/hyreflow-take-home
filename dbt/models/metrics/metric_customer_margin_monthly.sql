-- Q3 "Are we losing money on any customers?" (definition in _metrics.yml)
-- One row per customer workspace and month (Sep-Nov 2026).
select
    workspace_id,
    workspace_name,
    month,
    plan_in_month,
    is_byok,
    round(subscription_revenue_usd, 2)                               as subscription_revenue_usd,
    round(credit_revenue_usd, 2)                                     as credit_revenue_usd,
    round(revenue_usd, 2)                                            as revenue_usd,
    round(provider_cost_usd, 2)                                      as provider_cost_usd,
    round(phone_cost_usd, 2)                                         as phone_cost_usd,
    round(gross_margin_usd, 2)                                       as gross_margin_usd,
    gross_margin_usd < 0                                             as is_loss_making,
    round(100 * gross_margin_usd / nullif(revenue_usd, 0), 1)        as gross_margin_pct
from {{ ref('fct_workspace_month_economics') }}
where not is_internal
