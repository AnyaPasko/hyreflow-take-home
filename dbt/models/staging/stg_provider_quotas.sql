select
    lower(trim(provider))                   as provider,
    to_date(month, 'YYYY-MM')               as month,
    monthly_quota_calls::int                as monthly_quota_calls
from {{ source('raw', 'provider_quotas') }}
