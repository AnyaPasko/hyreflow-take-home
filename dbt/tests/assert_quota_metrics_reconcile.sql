-- Both quota metrics count exactly the calls that count against quota.
with calls as (
    select count(*) as n from {{ ref('fct_provider_calls') }} where counts_against_quota
),
monthly as (
    select sum(quota_calls) as n from {{ ref('metric_quota_usage_monthly') }} where not is_projection
),
by_workspace as (
    select sum(quota_calls) as n from {{ ref('metric_quota_usage_by_workspace') }}
)
select calls.n as calls, monthly.n as monthly, by_workspace.n as by_workspace
from calls cross join monthly cross join by_workspace
where calls.n <> monthly.n or calls.n <> by_workspace.n
