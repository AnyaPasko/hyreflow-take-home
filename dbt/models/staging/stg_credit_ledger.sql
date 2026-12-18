select
    entry_id,
    workspace_id,
    run_id,
    {{ to_utc('"at"') }}          as entry_at,
    lower(trim(kind))             as kind,
    credits::int                  as credits
from {{ source('raw', 'credit_ledger') }}
