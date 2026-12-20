-- Q4 "Are we growing?" (definition in _metrics.yml)
-- One row per month (Jun-Nov 2026). Customer workspaces only.
with months as (
    select generate_series('2026-06-01'::date, '2026-11-01'::date, interval '1 month')::date as month
),

signups as (
    select date_trunc('month', coalesce(signup_at, created_at) at time zone 'UTC')::date as month,
           count(*) as signups
    from {{ ref('dim_workspaces') }}
    where not is_internal
    group by 1
),

mrr as (
    select month,
           sum(mrr_usd)                          as mrr_usd,
           count(*) filter (where mrr_usd > 0)   as paying_customers
    from {{ ref('fct_mrr_monthly') }}
    where not is_internal
    group by month
),

product_activity as (
    select date_trunc('month', event_at at time zone 'UTC')::date as month,
           count(distinct workspace_id)            as active_workspaces,
           count(distinct user_id)                 as active_users
    from {{ ref('stg_product_events') }}
    where workspace_id not in (select workspace_id from {{ ref('internal_workspaces') }})
    group by 1
),

enrichment as (
    select created_month                          as month,
           count(*)                               as enrichment_runs,
           sum(persons)                           as persons_enriched
    from {{ ref('fct_enrich_runs') }}
    where not is_internal and outcome <> 'free_repeat'
    group by created_month
),

cancellations as (
    select date_trunc('month', ended_at at time zone 'UTC')::date as month,
           count(*)                                as subscriptions_cancelled
    from {{ ref('stg_subscriptions') }}
    where end_reason = 'cancelled'
      and workspace_id not in (select workspace_id from {{ ref('internal_workspaces') }})
    group by 1
)

select
    months.month,
    coalesce(signups.signups, 0)                          as signups,
    coalesce(mrr.paying_customers, 0)                     as paying_customers,
    round(coalesce(mrr.mrr_usd, 0), 0)                    as mrr_usd,
    round(100.0 * (mrr.mrr_usd / nullif(lag(mrr.mrr_usd) over (order by months.month), 0) - 1), 1)
                                                          as mrr_growth_pct,
    coalesce(cancellations.subscriptions_cancelled, 0)    as subscriptions_cancelled,
    product_activity.active_workspaces,
    product_activity.active_users,
    enrichment.enrichment_runs,
    enrichment.persons_enriched
from months
left join signups on signups.month = months.month
left join mrr on mrr.month = months.month
left join product_activity on product_activity.month = months.month
left join enrichment on enrichment.month = months.month
left join cancellations on cancellations.month = months.month
