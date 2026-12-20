-- November-end MRR equals the monthly value of subscriptions with no end date
-- (every subscription active on 30 Nov is still open in this data).
with model as (
    select round(sum(mrr_usd), 2) as mrr from {{ ref('fct_mrr_monthly') }} where month = '2026-11-01'
),
open_subscriptions as (
    select round(sum(mrr_usd), 2) as mrr from {{ ref('stg_subscriptions') }} where ended_at is null
)
select model.mrr, open_subscriptions.mrr
from model cross join open_subscriptions
where model.mrr <> open_subscriptions.mrr
