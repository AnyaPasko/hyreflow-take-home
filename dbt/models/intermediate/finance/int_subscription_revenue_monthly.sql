-- Subscription revenue actually collected, per workspace and month.
-- Monthly plans: a paid invoice counts in the month its period starts.
-- Annual plans: a paid invoice is spread evenly over the 12 months it covers.
-- Failed, void and refunded invoices bring in no revenue (see Q7 for leakage).
with paid as (
    select
        invoices.workspace_id,
        subscriptions.billing_period,
        date_trunc('month', invoices.period_start at time zone 'UTC')::date as first_month,
        invoices.amount
    from {{ ref('stg_invoices') }} as invoices
    join {{ ref('stg_subscriptions') }} as subscriptions
        on subscriptions.subscription_id = invoices.subscription_id
    where invoices.status = 'paid'
),

spread as (
    select
        paid.workspace_id,
        (paid.first_month + (month_offset * interval '1 month'))::date as month,
        case when paid.billing_period = 'annual' then paid.amount / 12 else paid.amount end as revenue_usd
    from paid
    cross join lateral generate_series(
        0, case when paid.billing_period = 'annual' then 11 else 0 end
    ) as month_offset
)

select workspace_id, month, sum(revenue_usd) as subscription_revenue_usd
from spread
group by workspace_id, month
