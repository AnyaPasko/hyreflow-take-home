-- Step 1: every people record from the 3 sources in one shape.
-- record_key = '<source>:<record_id>' is unique across sources.
select
    'vendor:' || vendor_id     as record_key,
    'vendor'                   as source,
    vendor_id                  as record_id,
    full_name,
    name_key,
    title,
    company,
    city,
    linkedin_slug,
    null::text                 as phone,
    updated_at                 as observed_at
from {{ ref('stg_vendor_people') }}

union all

select
    'crm:' || crm_id,
    'crm',
    crm_id,
    full_name,
    name_key,
    title,
    company,
    city,
    null,
    phone,
    updated_at
from {{ ref('stg_crm_contacts') }}

union all

select
    'scraped:' || scraped_id,
    'scraped',
    scraped_id,
    full_name,
    name_key,
    title,
    company,
    city,
    linkedin_slug,
    null,
    scraped_at
from {{ ref('stg_scraped_profiles') }}
