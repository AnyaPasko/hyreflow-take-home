-- Rule 4: join two groups (from rules 1-3) that are clearly the same person even
-- though they share no email or LinkedIn profile, e.g. a CRM contact saved with a
-- personal gmail address and a vendor record with the work email.
--
-- Two groups are joined only when ALL of these hold:
--   * they share the same name, company and city,
--   * exactly two groups have that name + company + city (three or more = ambiguous),
--   * nothing contradicts it: not two different LinkedIn profiles, and not two
--     different work emails at the same company domain (ali.nasser@ vs ali.nasser2@).
with records as (
    select clusters.cluster_key, records.*
    from {{ ref('int_people_records') }} as records
    join {{ ref('int_people_clusters_strong') }} as clusters using (record_key)
),

cluster_keys as (
    select distinct
        cluster_key,
        name_key || ' @ ' || lower(unaccent(company)) || ' @ ' || city as person_key
    from records
    where name_key is not null and company is not null and city is not null
),

unambiguous_keys as (
    select person_key, min(cluster_key) as cluster_a, max(cluster_key) as cluster_b
    from cluster_keys
    group by person_key
    having count(distinct cluster_key) = 2
),

cluster_slugs as (
    select cluster_key, linkedin_slug
    from records
    where linkedin_slug is not null
),

cluster_work_emails as (
    select clusters.cluster_key, identifiers.id_value as email,
           split_part(identifiers.id_value, '@', 2) as domain
    from {{ ref('int_people_identifiers') }} as identifiers
    join {{ ref('int_people_clusters_strong') }} as clusters using (record_key)
    where identifiers.id_type = 'email'
      and not {{ is_personal_email('identifiers.id_value') }}
),

candidates as (
    select distinct cluster_a, cluster_b, person_key
    from unambiguous_keys
),

conflicts as (
    select candidates.cluster_a, candidates.cluster_b
    from candidates
    where (
        -- both have LinkedIn profiles, and none in common
        exists (select 1 from cluster_slugs where cluster_key = candidates.cluster_a)
        and exists (select 1 from cluster_slugs where cluster_key = candidates.cluster_b)
        and not exists (
            select 1 from cluster_slugs as a
            join cluster_slugs as b on b.linkedin_slug = a.linkedin_slug
            where a.cluster_key = candidates.cluster_a and b.cluster_key = candidates.cluster_b)
    ) or exists (
        -- different work emails at the same company domain
        select 1 from cluster_work_emails as a
        join cluster_work_emails as b on b.domain = a.domain and b.email <> a.email
        where a.cluster_key = candidates.cluster_a and b.cluster_key = candidates.cluster_b
          and not exists (
              select 1 from cluster_work_emails as same
              where same.cluster_key = candidates.cluster_b and same.email = a.email)
    )
)

select distinct
    candidates.cluster_a         as record_key_a,
    candidates.cluster_b         as record_key_b,
    'name_company_city'          as match_rule,
    candidates.person_key        as matched_on
from candidates
left join conflicts
    on conflicts.cluster_a = candidates.cluster_a
   and conflicts.cluster_b = candidates.cluster_b
where conflicts.cluster_a is null
