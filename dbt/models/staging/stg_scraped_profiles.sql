-- One row per scraped public profile.
-- Fixes:
--   * headline mixes title and company: 'Data Eng. @ Brightpath', 'Recruiter at X', 'PM | X'
--   * location with ', Country' and ' Area' suffixes, München / Bangalore spellings
--   * LinkedIn URLs in many formats -> slug
with source as (
    select * from {{ source('raw', 'scraped_profiles') }}
),

parsed as (
    select
        source.*,
        case
            when headline like '% | %' then split_part(headline, ' | ', 1)
            when headline like '% @ %' then split_part(headline, ' @ ', 1)
            when headline like '% at %' then substring(headline from '^(.*) at ')
            else headline
        end as title_raw,
        case
            when headline like '% | %' then split_part(headline, ' | ', 2)
            when headline like '% @ %' then split_part(headline, ' @ ', 2)
            when headline like '% at %' then substring(headline from ' at (.*)$')
        end as company_raw
    from source
)

select
    parsed.id                                                    as scraped_id,
    trim(parsed.name)                                            as full_name,
    {{ name_key('parsed.name') }}                                as name_key,
    parsed.headline,
    coalesce(titles.title, nullif(trim(parsed.title_raw), ''))   as title,
    nullif(trim(parsed.company_raw), '')                         as company,
    coalesce(cities.city, {{ null_if_placeholder('parsed.location') }}) as city,
    parsed.profile_url                                           as linkedin_url,
    {{ linkedin_slug('parsed.profile_url') }}                    as linkedin_slug,
    {{ to_utc('parsed.scraped_at') }}                            as scraped_at
from parsed
left join {{ ref('title_aliases') }} as titles
    on titles.alias = lower(trim(parsed.title_raw))
left join {{ ref('city_aliases') }} as cities
    on cities.alias = {{ city_key('parsed.location') }}
