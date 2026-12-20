-- Plan periods per workspace, for "which plan was this workspace on at time X".
select
    workspace_id,
    plan,
    effective_from,
    coalesce(effective_to, 'infinity'::timestamptz) as effective_to
from {{ ref('stg_workspace_plan_history') }}
