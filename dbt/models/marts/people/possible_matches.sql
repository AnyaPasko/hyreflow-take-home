-- Pairs of people who MIGHT be the same person but were deliberately not merged:
-- same name and same city, no shared email or LinkedIn, and a company that is
-- either the same or unknown on one side. Pairs at clearly different companies
-- are left out: they are almost always namesakes. Listed for a human to review,
-- never merged automatically.
with people as (
    select
        person_id,
        full_name,
        {{ name_key('full_name') }} as name_key,
        city,
        company,
        title,
        in_vendor,
        in_crm,
        in_scraped
    from {{ ref('people') }}
    where city is not null
)

select
    a.person_id   as person_id_a,
    b.person_id   as person_id_b,
    a.full_name,
    a.city,
    a.company     as company_a,
    b.company     as company_b,
    a.title       as title_a,
    b.title       as title_b,
    case
        when a.company is null or b.company is null then 'same name and city; company unknown on one side'
        else 'same name, city and company; no shared email or LinkedIn'
    end           as reason
from people as a
join people as b
    on b.name_key = a.name_key
   and b.city = a.city
   and b.person_id > a.person_id
where a.company is null
   or b.company is null
   or lower(a.company) = lower(b.company)
