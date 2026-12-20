-- Q7 "What's our MRR and how is it moving?" (definition in _metrics.yml)
-- One row per month: starting MRR + new + expansion - contraction - churn = ending MRR.
with changes as (
    select
        month,
        previous_mrr_usd,
        mrr_usd,
        mrr_usd - previous_mrr_usd as change_usd
    from {{ ref('fct_mrr_monthly') }}
    where not is_internal
)

select
    month,
    round(sum(previous_mrr_usd), 2)                                                        as starting_mrr_usd,
    round(coalesce(sum(change_usd) filter (where previous_mrr_usd = 0 and mrr_usd > 0), 0), 2) as new_mrr_usd,
    round(coalesce(sum(change_usd) filter (where previous_mrr_usd > 0 and mrr_usd > previous_mrr_usd), 0), 2)
                                                                                           as expansion_mrr_usd,
    round(coalesce(sum(change_usd) filter (where previous_mrr_usd > 0 and mrr_usd > 0 and mrr_usd < previous_mrr_usd), 0), 2)
                                                                                           as contraction_mrr_usd,
    round(coalesce(sum(change_usd) filter (where previous_mrr_usd > 0 and mrr_usd = 0), 0), 2) as churned_mrr_usd,
    round(sum(mrr_usd), 2)                                                                 as ending_mrr_usd,
    count(*) filter (where previous_mrr_usd = 0 and mrr_usd > 0)                           as new_customers,
    count(*) filter (where previous_mrr_usd > 0 and mrr_usd = 0)                           as churned_customers
from changes
group by month
