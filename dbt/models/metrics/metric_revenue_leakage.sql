-- Q7 "Where are we leaking revenue?" (definition in _metrics.yml)
-- One row per leakage case: money we should have collected but didn't.
-- Customer workspaces only.
with customers as (
    select workspace_id, workspace_name
    from {{ ref('dim_workspaces') }}
    where not is_internal
),

-- 1. Invoices that failed and were never paid. The customer kept access.
failed_payments as (
    select
        'failed_payment_not_recovered'                       as leakage_type,
        invoices.workspace_id,
        date_trunc('month', invoices.period_start at time zone 'UTC')::date as month,
        invoices.amount                                      as amount_usd,
        'Invoice ' || invoices.invoice_id || ' failed and was never paid' as detail
    from {{ ref('stg_invoices') }} as invoices
    where invoices.status = 'failed'
      and not exists (
          select 1 from {{ ref('stg_invoices') }} as retry
          where retry.subscription_id = invoices.subscription_id
            and retry.period_start = invoices.period_start
            and retry.status = 'paid'
      )
),

-- 2. Customers who cancelled but stayed on a paid plan in the product and kept
--    enriching. Valued at the monthly price of the subscription they cancelled.
last_subscription as (
    select distinct on (workspace_id) workspace_id, ended_at, mrr_usd, plan
    from {{ ref('stg_subscriptions') }}
    order by workspace_id, started_at desc
),

paid_access_after_cancellation as (
    select
        'paid_access_after_cancellation'                     as leakage_type,
        last_subscription.workspace_id,
        date_trunc('month', last_subscription.ended_at at time zone 'UTC')::date as month,
        last_subscription.mrr_usd                            as amount_usd,
        count(runs.run_id) || ' enrichment runs on the ' || last_subscription.plan
            || ' plan after cancelling'                      as detail
    from last_subscription
    join {{ ref('stg_workspaces') }} as workspaces
        on workspaces.workspace_id = last_subscription.workspace_id
       and workspaces.current_plan <> 'free'
    join {{ ref('fct_enrich_runs') }} as runs
        on runs.workspace_id = last_subscription.workspace_id
       and runs.created_at > last_subscription.ended_at
       and runs.outcome <> 'free_repeat'
    where last_subscription.ended_at is not null
    group by last_subscription.workspace_id, last_subscription.ended_at,
             last_subscription.mrr_usd, last_subscription.plan
),

-- 3. Runs that got stuck after finding data: providers were paid, credits never charged.
uncharged_stuck_runs as (
    select
        'credits_never_charged_stuck_runs'                   as leakage_type,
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

-- 4. Credits refunded to customers after a charge.
credit_refunds as (
    select
        'credits_refunded'                                   as leakage_type,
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

-- 5. Subscription invoices refunded.
invoice_refunds as (
    select
        'invoice_refunded'                                   as leakage_type,
        workspace_id,
        date_trunc('month', period_start at time zone 'UTC')::date as month,
        amount                                               as amount_usd,
        'Invoice ' || invoice_id || ' refunded'              as detail
    from {{ ref('stg_invoices') }}
    where status = 'refunded'
),

all_cases as (
    select * from failed_payments
    union all select * from paid_access_after_cancellation
    union all select * from uncharged_stuck_runs
    union all select * from credit_refunds
    union all select * from invoice_refunds
)

select
    all_cases.leakage_type,
    all_cases.workspace_id,
    customers.workspace_name,
    all_cases.month,
    round(all_cases.amount_usd, 2) as amount_usd,
    all_cases.detail
from all_cases
join customers on customers.workspace_id = all_cases.workspace_id
