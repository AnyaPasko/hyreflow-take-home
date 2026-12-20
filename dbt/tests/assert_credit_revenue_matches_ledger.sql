-- Net credits in the revenue model equal charges minus refunds in the ledger.
with model as (
    select sum(net_credits) as credits from {{ ref('int_credit_revenue_monthly') }}
),
ledger as (
    select sum(case kind when 'charge' then credits when 'refund' then -credits else 0 end) as credits
    from {{ ref('stg_credit_ledger') }}
)
select model.credits, ledger.credits
from model cross join ledger
where model.credits <> ledger.credits
