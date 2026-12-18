-- Costs, spend and invoice amounts are never negative.
select 'provider_calls' as source, call_id as id from {{ ref('stg_provider_calls') }} where cost_usd < 0
union all
select 'ad_spend', spend_date::text from {{ ref('stg_ad_spend') }} where spend_usd < 0
union all
select 'invoices', invoice_id from {{ ref('stg_invoices') }} where amount < 0
