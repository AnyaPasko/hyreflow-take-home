-- Q2 "Who is eating our provider quota?" (definition in _metrics.yml)
-- One row per workspace x provider x month: calls that count against quota and their share.
select
    workspace_id,
    workspace_name,
    current_plan,
    is_internal,
    provider,
    called_month                                                       as month,
    count(*)                                                           as quota_calls,
    round(100.0 * count(*) / sum(count(*)) over (partition by provider, called_month), 2)
                                                                       as pct_of_provider_month
from {{ ref('fct_provider_calls') }}
where counts_against_quota
group by workspace_id, workspace_name, current_plan, is_internal, provider, called_month
