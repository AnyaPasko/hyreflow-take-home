-- One row per CRM contact.
-- Fixes:
--   * some names stored as 'LAST, First' in last_name with first_name empty
--   * emails with spaces / mixed case
--   * placeholders ('', '-', 'n/a', 'N/A', 'null') in phone, company, title, city
--   * phone in 4 formats -> E.164; city and title spellings
with source as (
    select * from {{ source('raw', 'crm_contacts') }}
),

names as (
    select
        source.*,
        ({{ null_if_placeholder('source.first_name') }} is null
            and source.last_name like '%,%')                          as name_was_reversed
    from source
),

fixed_names as (
    select
        names.*,
        case
            when name_was_reversed then trim(split_part(last_name, ',', 2))
            else trim(first_name)
        end                                                           as first_name_clean,
        case
            when name_was_reversed then initcap(trim(split_part(last_name, ',', 1)))
            else trim(last_name)
        end                                                           as last_name_clean
    from names
)

select
    fixed_names.id                                                    as crm_id,
    fixed_names.first_name_clean                                      as first_name,
    fixed_names.last_name_clean                                       as last_name,
    concat_ws(' ', fixed_names.first_name_clean, fixed_names.last_name_clean) as full_name,
    {{ name_key("concat_ws(' ', fixed_names.first_name_clean, fixed_names.last_name_clean)") }} as name_key,
    fixed_names.name_was_reversed,
    {{ clean_email('fixed_names.email') }}                            as email,
    {{ is_personal_email(clean_email('fixed_names.email')) }}         as is_personal_email,
    {{ clean_phone('fixed_names.phone') }}                            as phone,
    {{ null_if_placeholder('fixed_names.company') }}                  as company,
    coalesce(titles.title, {{ null_if_placeholder('fixed_names.title') }}) as title,
    coalesce(cities.city, {{ null_if_placeholder('fixed_names.city') }})   as city,
    {{ to_utc('fixed_names.created_at') }}                            as created_at,
    {{ to_utc('fixed_names.updated_at') }}                            as updated_at
from fixed_names
left join {{ ref('title_aliases') }} as titles
    on titles.alias = lower(trim(fixed_names.title))
left join {{ ref('city_aliases') }} as cities
    on cities.alias = {{ city_key('fixed_names.city') }}
