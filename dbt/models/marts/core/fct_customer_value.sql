-- One row per customer workspace: how it was acquired and what it has paid us so far.
select
    workspaces.workspace_id,
    workspaces.workspace_name,
    workspaces.is_internal,
    channels.signup_at,
    coalesce(channels.channel, 'Direct')                                 as channel,
    coalesce(channels.is_paid_channel, false)                            as is_paid_channel,
    channels.campaign,
    exists (
        select 1 from {{ ref('stg_invoices') }} as invoices
        where invoices.workspace_id = workspaces.workspace_id and invoices.status = 'paid'
    )                                                                    as ever_paid,
    coalesce(november.mrr_usd, 0)                                        as mrr_end_of_november_usd,
    coalesce((select sum(amount) from {{ ref('stg_invoices') }} as invoices
              where invoices.workspace_id = workspaces.workspace_id and invoices.status = 'paid'), 0)
                                                                         as subscription_paid_usd,
    coalesce((select sum(credit_revenue_usd) from {{ ref('int_credit_revenue_monthly') }} as credits
              where credits.workspace_id = workspaces.workspace_id), 0)  as credit_revenue_usd
from {{ ref('dim_workspaces') }} as workspaces
left join {{ ref('int_workspace_channel') }} as channels
    on channels.workspace_id = workspaces.workspace_id
left join {{ ref('fct_mrr_monthly') }} as november
    on november.workspace_id = workspaces.workspace_id
   and november.month = '2026-11-01'
