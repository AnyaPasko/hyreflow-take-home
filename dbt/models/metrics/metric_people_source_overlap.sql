-- Q5 "How many unique people do we actually have?" (definition in _metrics.yml)
-- One row per combination of sources a person appears in.
select
    concat_ws(' + ',
        case when in_vendor then 'vendor' end,
        case when in_crm then 'crm' end,
        case when in_scraped then 'scraped' end)               as sources,
    (in_vendor::int + in_crm::int + in_scraped::int)           as number_of_sources,
    count(*)                                                   as people,
    round(100.0 * count(*) / sum(count(*)) over (), 1)         as pct_of_people,
    count(*) filter (where email is not null)                  as with_email,
    count(*) filter (where phone is not null)                  as with_phone,
    count(*) filter (where linkedin_slug is not null)          as with_linkedin
from {{ ref('people') }}
group by in_vendor, in_crm, in_scraped
