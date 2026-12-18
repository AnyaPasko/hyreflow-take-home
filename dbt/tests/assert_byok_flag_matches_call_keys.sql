-- A workspace's byok flag must agree with the key type on its provider calls.
-- This is what justifies reading an empty byok value as "not BYOK".
select calls.call_id
from {{ ref('stg_provider_calls') }} as calls
join {{ ref('stg_workspaces') }} as workspaces
    on workspaces.workspace_id = calls.workspace_id
where (calls.key_type = 'byok') <> workspaces.is_byok
