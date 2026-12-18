-- Every email in any source belongs to exactly one person.
select identifiers.id_value as email
from {{ ref('int_people_identifiers') }} as identifiers
join {{ ref('int_people_clusters') }} as clusters
    on clusters.record_key = identifiers.record_key
where identifiers.id_type = 'email'
group by identifiers.id_value
having count(distinct clusters.person_id) > 1
