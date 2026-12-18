-- Step 2: the identifiers each record carries, one row per (record, identifier).
-- Only strong identifiers: emails and LinkedIn slugs. Name + company is handled
-- separately in int_people_match_edges because it needs extra conditions.
select 'vendor:' || vendor_id as record_key, 'email' as id_type, email as id_value
from {{ ref('stg_vendor_people_emails') }}

union all

select 'crm:' || crm_id, 'email', email
from {{ ref('stg_crm_contacts') }}
where email is not null

union all

select record_key, 'linkedin', linkedin_slug
from {{ ref('int_people_records') }}
where linkedin_slug is not null
