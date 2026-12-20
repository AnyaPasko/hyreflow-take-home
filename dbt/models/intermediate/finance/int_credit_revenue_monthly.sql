-- Credit revenue per workspace and month: credits charged minus credits refunded,
-- priced at the plan the workspace was on when the ledger entry was made.
-- Free-plan credits are worth $0 (given away). BYOK runs use no credits.
with entries as (
    select
        ledger.workspace_id,
        date_trunc('month', ledger.entry_at at time zone 'UTC')::date as month,
        case ledger.kind when 'charge' then ledger.credits else -ledger.credits end as net_credits,
        plan_at.plan
    from {{ ref('stg_credit_ledger') }} as ledger
    left join {{ ref('int_workspace_plan_at') }} as plan_at
        on plan_at.workspace_id = ledger.workspace_id
       and ledger.entry_at >= plan_at.effective_from
       and ledger.entry_at < plan_at.effective_to
    where ledger.kind in ('charge', 'refund')
)

select
    entries.workspace_id,
    entries.month,
    sum(entries.net_credits)                                as net_credits,
    sum(entries.net_credits * coalesce(plans.usd_per_credit, 0)) as credit_revenue_usd
from entries
left join {{ ref('stg_plans') }} as plans
    on plans.plan = entries.plan
group by entries.workspace_id, entries.month
