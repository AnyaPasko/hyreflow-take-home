-- Every record from the 3 people sources appears in person_source_map exactly once.
with expected as (
    select 'vendor' as source, vendor_id as record_id from {{ ref('stg_vendor_people') }}
    union all select 'crm', crm_id from {{ ref('stg_crm_contacts') }}
    union all select 'scraped', scraped_id from {{ ref('stg_scraped_profiles') }}
)

select expected.source, expected.record_id, count(map.person_id) as times_mapped
from expected
left join {{ ref('person_source_map') }} as map
    on map.source = expected.source and map.record_id = expected.record_id
group by expected.source, expected.record_id
having count(map.person_id) <> 1
