-- Step 3: pairs of records we believe are the same person, and the rule that says so.
--
-- Rule 1 email:        records sharing an email (across sources and within a source)
-- Rule 2 linkedin:     records sharing a LinkedIn slug (across sources and within a source)
-- Rule 3 name_company: a scraped profile with no LinkedIn match in the vendor data,
--                      and a CRM contact, with the same name and company, only when:
--                        * that name + company appears exactly once in scraped and once in CRM,
--                        * it does not appear in the vendor data at all (a vendor record
--                          with the same name + company but a different LinkedIn proves
--                          there are two such people, e.g. two Lukas Richters at Boldharbor),
--                        * the two records' cities don't contradict each other.
--                      Name alone is never used: 288 names repeat in the CRM.
--
-- For rules 1 and 2, each record is linked to the first record (alphabetically)
-- that shares the identifier. That is enough to connect everyone who shares it,
-- without creating every possible pair.
with records as (
    select * from {{ ref('int_people_records') }}
),

shared_identifiers as (
    select
        record_key,
        id_type,
        id_value,
        min(record_key) over (partition by id_type, id_value) as anchor_key
    from {{ ref('int_people_identifiers') }}
),

strong_edges as (
    select distinct
        record_key   as record_key_a,
        anchor_key   as record_key_b,
        id_type      as match_rule,
        id_value     as matched_on
    from shared_identifiers
    where record_key <> anchor_key
),

vendor_slugs as (
    select distinct linkedin_slug
    from records
    where source = 'vendor' and linkedin_slug is not null
),

name_company_keys as (
    select
        records.source,
        records.record_key,
        records.city,
        records.linkedin_slug,
        records.name_key || ' @ ' || lower(unaccent(records.company)) as name_company_key
    from records
    where records.name_key is not null
      and records.company is not null
),

key_counts as (
    select
        name_company_key,
        count(*) filter (where source = 'crm')     as crm_records,
        count(*) filter (where source = 'scraped') as scraped_records,
        count(*) filter (where source = 'vendor')  as vendor_records
    from name_company_keys
    group by name_company_key
),

name_company_edges as (
    select
        scraped.record_key        as record_key_a,
        crm.record_key            as record_key_b,
        'name_company'            as match_rule,
        scraped.name_company_key  as matched_on
    from name_company_keys as scraped
    join key_counts
        on key_counts.name_company_key = scraped.name_company_key
       and key_counts.crm_records = 1
       and key_counts.scraped_records = 1
       and key_counts.vendor_records = 0
    join name_company_keys as crm
        on crm.name_company_key = scraped.name_company_key
       and crm.source = 'crm'
    left join vendor_slugs
        on vendor_slugs.linkedin_slug = scraped.linkedin_slug
    where scraped.source = 'scraped'
      and vendor_slugs.linkedin_slug is null
      and (scraped.city is null or crm.city is null or scraped.city = crm.city)
)

select * from strong_edges
union all
select * from name_company_edges
