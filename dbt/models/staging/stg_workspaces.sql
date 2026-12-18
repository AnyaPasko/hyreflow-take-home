-- One row per workspace (customer account).
-- Fixes: byok stored in 8 formats; internal/test workspaces flagged.
with source as (
    select * from {{ source('raw', 'workspaces') }}
)

select
    source.workspace_id,
    trim(source.name)                                   as workspace_name,
    lower(trim(source.plan))                            as current_plan,
    case
        when lower(trim(source.byok)) in ('1', 'true', 'yes', 'y', 't') then true
        when lower(trim(source.byok)) in ('0', 'false', 'no', 'n', 'f') then false
        -- Empty byok: these workspaces' provider calls all use our keys,
        -- so empty means "not BYOK" (checked by a test on stg_provider_calls).
        else false
    end                                                 as is_byok,
    nullif(trim(source.byok), '') is null               as byok_was_missing,
    {{ to_utc('source.created_at') }}                   as created_at,
    internal.workspace_id is not null                   as is_internal
from source
left join {{ ref('internal_workspaces') }} as internal
    on internal.workspace_id = source.workspace_id
