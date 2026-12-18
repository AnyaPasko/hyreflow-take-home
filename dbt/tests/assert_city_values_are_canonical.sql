-- After cleaning, every city in the people sources is a canonical city (or null).
select city
from (
    select city from {{ ref('stg_vendor_people') }}
    union all select city from {{ ref('stg_crm_contacts') }}
    union all select city from {{ ref('stg_scraped_profiles') }}
) as all_cities
where city is not null
  and city not in (select city from {{ ref('city_aliases') }})
