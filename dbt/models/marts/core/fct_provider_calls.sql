-- One row per provider call, with workspace context for quota and cost analysis.
select
    calls.call_id,
    calls.run_id,
    calls.workspace_id,
    calls.provider,
    calls.field,
    calls.called_at,
    date_trunc('month', calls.called_at at time zone 'UTC')::date   as called_month,
    calls.latency_ms,
    calls.http_status,
    calls.result,
    calls.key_type,
    calls.counts_against_quota,
    calls.credits,
    case when calls.key_type = 'managed' then calls.cost_usd else 0 end as cost_to_us_usd,
    workspaces.workspace_name,
    workspaces.current_plan,
    workspaces.is_internal
from {{ ref('stg_provider_calls') }} as calls
left join {{ ref('dim_workspaces') }} as workspaces
    on workspaces.workspace_id = calls.workspace_id
