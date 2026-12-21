-- Money that went out or was not charged, but is NOT revenue leakage (definition in _metrics.yml).
-- Kept separate from metric_revenue_leakage so the refunds and the stuck-run bug stay visible.
-- Customer workspaces only.
with customers as (
    select workspace_id, workspace_name
    from {{ ref('dim_workspaces') }}
    where not is_internal
),

-- 1. Runs that crashed after finding data: providers were paid, credits never charged.
--    The customer never got a result, so not charging was right; the loss is provider cost.
uncharged_stuck_runs as (
    select
        'stuck_runs_never_charged'                           as money_out_type,
        runs.workspace_id,
        runs.created_month                                   as month,
        sum(runs.credits_from_calls * coalesce(plans.usd_per_credit, 0)) as amount_usd,
        count(*) || ' runs, ' || sum(runs.credits_from_calls) || ' credits never charged' as detail
    from {{ ref('fct_enrich_runs') }} as runs
    left join {{ ref('int_workspace_plan_at') }} as plan_at
        on plan_at.workspace_id = runs.workspace_id
       and runs.created_at >= plan_at.effective_from
       and runs.created_at < plan_at.effective_to
    left join {{ ref('stg_plans') }} as plans on plans.plan = plan_at.plan
    where runs.outcome = 'never_finished' and runs.credits_from_calls > 0
    group by runs.workspace_id, runs.created_month
),

-- 2. Credits refunded to customers after a charge (a choice, usually when a run went wrong).
credit_refunds as (
    select
        'credits_refunded'                                   as money_out_type,
        ledger.workspace_id,
        date_trunc('month', ledger.entry_at at time zone 'UTC')::date as month,
        sum(ledger.credits * coalesce(plans.usd_per_credit, 0)) as amount_usd,
        count(*) || ' refunds, ' || sum(ledger.credits) || ' credits'   as detail
    from {{ ref('stg_credit_ledger') }} as ledger
    left join {{ ref('int_workspace_plan_at') }} as plan_at
        on plan_at.workspace_id = ledger.workspace_id
       and ledger.entry_at >= plan_at.effective_from
       and ledger.entry_at < plan_at.effective_to
    left join {{ ref('stg_plans') }} as plans on plans.plan = plan_at.plan
    where ledger.kind = 'refund'
    group by ledger.workspace_id, 3
),

-- 3. Subscription invoices refunded (a choice).
invoice_refunds as (
    select
        'invoice_refunded'                                   as money_out_type,
        workspace_id,
        date_trunc('month', period_start at time zone 'UTC')::date as month,
        amount                                               as amount_usd,
        'Invoice ' || invoice_id || ' refunded'              as detail
    from {{ ref('stg_invoices') }}
    where status = 'refunded'
),

all_cases as (
    select * from uncharged_stuck_runs
    union all select * from credit_refunds
    union all select * from invoice_refunds
)

select
    all_cases.money_out_type,
    all_cases.workspace_id,
    customers.workspace_name,
    all_cases.month,
    round(all_cases.amount_usd, 2) as amount_usd,
    all_cases.detail
from all_cases
join customers on customers.workspace_id = all_cases.workspace_id
