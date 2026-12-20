-- Q3 drill-down: what one successful lookup costs us vs what the customer pays for it,
-- per field and plan. Managed-key calls only (BYOK costs us nothing and earns no credits).
-- Cost per hit includes the misses and errors it took to get that hit.
with calls as (
    select
        calls.field,
        calls.cost_to_us_usd,
        calls.result,
        calls.credits,
        plan_at.plan
    from {{ ref('fct_provider_calls') }} as calls
    left join {{ ref('int_workspace_plan_at') }} as plan_at
        on plan_at.workspace_id = calls.workspace_id
       and calls.called_at >= plan_at.effective_from
       and calls.called_at < plan_at.effective_to
    where calls.key_type = 'managed'
      and not calls.is_internal
)

select
    calls.field,
    calls.plan,
    count(*) filter (where calls.result = 'hit')                                   as hits,
    round(sum(calls.cost_to_us_usd), 2)                                            as provider_cost_usd,
    round(sum(calls.cost_to_us_usd) / nullif(count(*) filter (where calls.result = 'hit'), 0), 4)
                                                                                   as cost_per_hit_usd,
    max(calls.credits)                                                             as credits_per_hit,
    round(max(calls.credits) * plans.usd_per_credit, 4)                            as price_per_hit_usd,
    round(max(calls.credits) * plans.usd_per_credit
          - sum(calls.cost_to_us_usd) / nullif(count(*) filter (where calls.result = 'hit'), 0), 4)
                                                                                   as margin_per_hit_usd
from calls
left join {{ ref('stg_plans') }} as plans
    on plans.plan = calls.plan
group by calls.field, calls.plan, plans.usd_per_credit
