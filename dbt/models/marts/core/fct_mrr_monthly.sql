-- One row per workspace and month (Jun-Nov 2026): MRR at the end of the month.
-- MRR = monthly price of subscriptions active on the last day of the month
-- (annual plans divided by 12). Also used for Q7 MRR movements.
with months as (
    select generate_series('2026-06-01'::date, '2026-11-01'::date, interval '1 month')::date as month
),

month_ends as (
    select month, (month + interval '1 month')::timestamptz as month_end from months
),

active as (
    select
        subscriptions.workspace_id,
        month_ends.month,
        sum(subscriptions.mrr_usd)          as mrr_usd,
        max(subscriptions.plan)             as plan
    from {{ ref('stg_subscriptions') }} as subscriptions
    join month_ends
        on subscriptions.started_at < month_ends.month_end
       and (subscriptions.ended_at is null or subscriptions.ended_at >= month_ends.month_end)
    group by subscriptions.workspace_id, month_ends.month
)

select
    workspaces.workspace_id,
    workspaces.workspace_name,
    workspaces.is_internal,
    months.month,
    active.plan,
    coalesce(active.mrr_usd, 0)                                           as mrr_usd,
    lag(coalesce(active.mrr_usd, 0), 1, 0::numeric) over (
        partition by workspaces.workspace_id order by months.month)       as previous_mrr_usd
from {{ ref('dim_workspaces') }} as workspaces
cross join months
left join active
    on active.workspace_id = workspaces.workspace_id
   and active.month = months.month
