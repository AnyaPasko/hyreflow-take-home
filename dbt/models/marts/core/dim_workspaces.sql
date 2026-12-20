-- One row per workspace (customer account).
select
    workspaces.workspace_id,
    workspaces.workspace_name,
    workspaces.current_plan,
    workspaces.is_byok,
    workspaces.is_internal,
    workspaces.created_at,
    signups.signup_at
from {{ ref('stg_workspaces') }} as workspaces
left join {{ ref('stg_signup_attribution') }} as signups
    on signups.workspace_id = workspaces.workspace_id
