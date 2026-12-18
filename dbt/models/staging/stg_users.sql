select
    user_id,
    workspace_id,
    {{ clean_email('email') }}       as email,
    {{ to_utc('created_at') }}       as created_at
from {{ source('raw', 'users') }}
