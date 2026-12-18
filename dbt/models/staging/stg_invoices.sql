select
    invoice_id,
    workspace_id,
    subscription_id,
    {{ to_utc('issued_at') }}           as issued_at,
    {{ to_utc('period_start') }}        as period_start,
    {{ to_utc('period_end') }}          as period_end,
    amount::numeric                     as amount,
    upper(trim(currency))               as currency,
    lower(trim(status))                 as status
from {{ source('raw', 'invoices') }}
