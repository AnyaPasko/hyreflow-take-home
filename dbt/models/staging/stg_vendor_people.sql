-- One row per vendor record. Emails are in stg_vendor_people_emails.
-- Fixes: LinkedIn URLs in many formats -> slug; city spellings; title abbreviations.
with source as (
    select
        payload ->> 'id'                       as vendor_id,
        trim(payload ->> 'full_name')          as full_name,
        payload -> 'job' ->> 'title'           as title_raw,
        payload -> 'job' ->> 'company'         as company_raw,
        payload ->> 'location'                 as location_raw,
        payload ->> 'linkedin_url'             as linkedin_url,
        payload ->> 'updated_at'               as updated_at
    from {{ source('raw', 'vendor_people') }}
)

select
    source.vendor_id,
    source.full_name,
    {{ name_key('source.full_name') }}                 as name_key,
    coalesce(titles.title, {{ null_if_placeholder('source.title_raw') }}) as title,
    {{ null_if_placeholder('source.company_raw') }}    as company,
    coalesce(cities.city, {{ null_if_placeholder('source.location_raw') }}) as city,
    source.linkedin_url,
    {{ linkedin_slug('source.linkedin_url') }}         as linkedin_slug,
    {{ to_utc('source.updated_at') }}                  as updated_at
from source
left join {{ ref('title_aliases') }} as titles
    on titles.alias = lower(trim(source.title_raw))
left join {{ ref('city_aliases') }} as cities
    on cities.alias = {{ city_key('source.location_raw') }}
