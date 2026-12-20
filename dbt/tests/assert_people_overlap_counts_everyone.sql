-- The overlap metric accounts for every person exactly once.
select o.total, p.total
from (select sum(people) as total from {{ ref('metric_people_source_overlap') }}) as o
cross join (select count(*) as total from {{ ref('people') }}) as p
where o.total <> p.total
