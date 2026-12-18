-- One row per call to a data provider.
-- Fixes:
--   * schema change on 2026-10-20: every field was renamed; both versions are coalesced
--   * time: epoch milliseconds (old) vs ISO timestamp (new)
--   * cost: dollars (cost_usd, old) vs cents (vendor_cost_cents, new) -> always USD
--   * provider names in mixed case -> lowercase
--   * exact duplicate lines -> one row per call_id (first occurrence kept)
--   * non-200 calls logged as result 'error' (old) or NULL (new) -> result 'error'
with source as (
    select
        _file,
        _line,
        payload as p,
        payload ? 'call_id' as is_new_schema
    from {{ source('raw', 'provider_calls') }}
),

unified as (
    select
        coalesce(p ->> 'call_id', p ->> 'id')                         as call_id,
        coalesce(p ->> 'run_id', p ->> 'run')                         as run_id,
        coalesce(p ->> 'workspace_id', p ->> 'ws')                    as workspace_id,
        lower(trim(p ->> 'provider'))                                 as provider,
        lower(trim(p ->> 'field'))                                    as field,
        case
            when is_new_schema then (p ->> 'called_at')::timestamptz
            else to_timestamp((p ->> 'ts')::bigint / 1000.0)
        end                                                           as called_at,
        coalesce(p ->> 'latency_ms', p ->> 'latency')::int            as latency_ms,
        coalesce(p ->> 'http_status', p ->> 'status')::int            as http_status,
        lower(coalesce(p ->> 'outcome', p ->> 'result'))              as result_raw,
        lower(coalesce(p ->> 'key_type', p ->> 'key'))                as key_type,
        coalesce(p ->> 'credits_charged', p ->> 'credits')::int       as credits,
        case
            when is_new_schema then (p ->> 'vendor_cost_cents')::numeric / 100
            else (p ->> 'cost_usd')::numeric
        end                                                           as cost_usd,
        is_new_schema,
        _file,
        _line
    from source
),

deduped as (
    select
        *,
        row_number() over (partition by call_id order by _file, _line) as copy_number
    from unified
)

select
    call_id,
    run_id,
    workspace_id,
    provider,
    field,
    called_at,
    latency_ms,
    http_status,
    case
        when http_status <> 200 then 'error'
        else result_raw
    end                                                   as result,
    key_type,
    credits,
    cost_usd,
    -- DATA.md: every call with our keys that returns HTTP 200 counts against quota.
    (key_type = 'managed' and http_status = 200)          as counts_against_quota,
    is_new_schema,
    _file  as source_file,
    _line  as source_line
from deduped
where copy_number = 1
