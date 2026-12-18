-- Fixes: timestamps carry local offsets (e.g. -05:00, +05:30) -> converted to UTC.
select
    event_id,
    workspace_id,
    user_id,
    lower(trim(event))           as event_name,
    {{ to_utc('"at"') }}         as event_at
from {{ source('raw', 'product_events') }}
