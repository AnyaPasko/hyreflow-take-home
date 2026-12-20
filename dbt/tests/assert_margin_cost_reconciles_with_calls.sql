-- Provider cost in the monthly economics table equals the cost of all managed calls.
with economics as (
    select round(sum(provider_cost_usd), 2) as cost from {{ ref('fct_workspace_month_economics') }}
),
calls as (
    select round(sum(cost_to_us_usd), 2) as cost from {{ ref('fct_provider_calls') }}
)
select economics.cost as economics_cost, calls.cost as calls_cost
from economics cross join calls
where economics.cost <> calls.cost
