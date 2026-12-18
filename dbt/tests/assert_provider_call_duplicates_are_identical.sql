-- Rows sharing a call_id must be identical, otherwise "keep the first" would hide a conflict.
select coalesce(payload ->> 'call_id', payload ->> 'id') as call_id
from {{ source('raw', 'provider_calls') }}
group by 1
having count(distinct payload) > 1
