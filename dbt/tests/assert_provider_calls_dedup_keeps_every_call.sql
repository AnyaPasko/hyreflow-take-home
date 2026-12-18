-- Dedup must only remove exact copies: every distinct call_id in raw survives.
select 1
from (select count(distinct coalesce(payload ->> 'call_id', payload ->> 'id')) as n
      from {{ source('raw', 'provider_calls') }}) as raw_calls
cross join (select count(*) as n from {{ ref('stg_provider_calls') }}) as staged
where raw_calls.n <> staged.n
