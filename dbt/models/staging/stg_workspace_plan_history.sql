-- One row per plan period of a workspace.
-- Fixes: effective_from in two formats (ISO with Z, and 'YYYY-MM-DD HH:MM:SS' with no zone = UTC).
with source as (
    select
        workspace_id,
        lower(trim(plan))                 as plan,
        {{ to_utc('effective_from') }}    as effective_from
    from {{ source('raw', 'workspace_plan_history') }}
)

select
    workspace_id,
    plan,
    effective_from,
    lead(effective_from) over (
        partition by workspace_id order by effective_from
    )                                     as effective_to
from source
