{{ config(severity = 'warn') }}
-- A person built from more than 6 records would suggest a shared/generic email
-- (e.g. info@company) chaining many people together. Warn so it gets a look.
select person_id, count(*) as records
from {{ ref('person_source_map') }}
group by person_id
having count(*) > 6
