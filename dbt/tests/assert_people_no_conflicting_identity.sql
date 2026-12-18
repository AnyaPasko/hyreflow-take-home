-- Bad-merge guard: a person must never combine records with two different
-- LinkedIn profiles, or two different names. Either means two people were glued together.
select map.person_id
from {{ ref('person_source_map') }} as map
join {{ ref('int_people_records') }} as records
    on records.source = map.source and records.record_id = map.record_id
group by map.person_id
having count(distinct records.linkedin_slug) > 1
    or count(distinct records.name_key) > 1
