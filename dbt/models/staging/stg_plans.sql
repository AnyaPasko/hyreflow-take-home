select
    lower(trim(plan))                as plan,
    usd_per_credit::numeric          as usd_per_credit
from {{ source('raw', 'plans') }}
