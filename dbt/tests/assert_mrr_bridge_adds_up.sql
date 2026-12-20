-- Each month: starting MRR + new + expansion + contraction + churn = ending MRR
-- (contraction and churn are stored as negative numbers).
select month
from {{ ref('metric_mrr_movements_monthly') }}
where abs(starting_mrr_usd + new_mrr_usd + expansion_mrr_usd + contraction_mrr_usd
          + churned_mrr_usd - ending_mrr_usd) > 0.01
