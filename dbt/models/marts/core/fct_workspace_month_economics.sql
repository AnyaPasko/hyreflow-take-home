-- One row per workspace and month (Sep-Nov 2026, the months with enrichment data):
-- revenue collected vs what we paid providers for that workspace's enrichments.
with months as (
    select generate_series('2026-09-01'::date, '2026-11-01'::date, interval '1 month')::date as month
),

grid as (
    -- Only months the workspace existed in.
    select workspaces.*, months.month
    from {{ ref('dim_workspaces') }} as workspaces
    cross join months
    where workspaces.created_at < months.month + interval '1 month'
),

costs as (
    select
        workspace_id,
        called_month                                             as month,
        sum(cost_to_us_usd)                                      as provider_cost_usd,
        sum(cost_to_us_usd) filter (where field = 'phone')       as phone_cost_usd
    from {{ ref('fct_provider_calls') }}
    group by workspace_id, called_month
)

select
    grid.workspace_id,
    grid.workspace_name,
    grid.month,
    plan_at.plan                                                         as plan_in_month,
    grid.is_byok,
    grid.is_internal,
    coalesce(subs.subscription_revenue_usd, 0)                           as subscription_revenue_usd,
    coalesce(credits.credit_revenue_usd, 0)                              as credit_revenue_usd,
    coalesce(subs.subscription_revenue_usd, 0)
        + coalesce(credits.credit_revenue_usd, 0)                        as revenue_usd,
    coalesce(costs.provider_cost_usd, 0)                                 as provider_cost_usd,
    coalesce(costs.phone_cost_usd, 0)                                    as phone_cost_usd,
    coalesce(subs.subscription_revenue_usd, 0)
        + coalesce(credits.credit_revenue_usd, 0)
        - coalesce(costs.provider_cost_usd, 0)                           as gross_margin_usd
from grid
left join {{ ref('int_subscription_revenue_monthly') }} as subs
    on subs.workspace_id = grid.workspace_id and subs.month = grid.month
left join {{ ref('int_credit_revenue_monthly') }} as credits
    on credits.workspace_id = grid.workspace_id and credits.month = grid.month
left join costs
    on costs.workspace_id = grid.workspace_id and costs.month = grid.month
left join {{ ref('int_workspace_plan_at') }} as plan_at
    on plan_at.workspace_id = grid.workspace_id
   and (grid.month + interval '1 month' - interval '1 second') >= plan_at.effective_from
   and (grid.month + interval '1 month' - interval '1 second') < plan_at.effective_to
