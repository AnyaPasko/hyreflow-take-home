-- Q5 "Which source should we trust for what?" (definition in _metrics.yml)
-- One row per source and field: how often the source has the field, how old its
-- data is, and how often it agrees with another source about the same person.
with records as (
    select clusters.person_id, records.*
    from {{ ref('int_people_records') }} as records
    join {{ ref('int_people_clusters') }} as clusters using (record_key)
),

emails as (
    select 'vendor' as source, vendor_id as record_id, email from {{ ref('stg_vendor_people_emails') }}
    union all
    select 'crm', crm_id, email from {{ ref('stg_crm_contacts') }}
),

long as (
    {% for field in ['title', 'company', 'city', 'linkedin_slug', 'phone'] %}
    select person_id, source, record_id, observed_at, '{{ field }}' as field, lower({{ field }}::text) as value
    from records
    {% if not loop.last %}union all{% endif %}
    {% endfor %}
    union all
    select records.person_id, records.source, records.record_id, records.observed_at, 'email',
           (select min(emails.email) from emails
            where emails.source = records.source and emails.record_id = records.record_id)
    from records
),

with_other as (
    select
        long.*,
        exists (
            select 1 from long as other
            where other.person_id = long.person_id
              and other.field = long.field
              and other.source <> long.source
              and other.value is not null
        ) as other_source_has_value,
        exists (
            select 1 from long as other
            where other.person_id = long.person_id
              and other.field = long.field
              and other.source <> long.source
              and other.value = long.value
        ) as agrees_with_other_source
    from long
)

select
    field,
    source,
    count(*)                                                                    as records,
    round(100.0 * count(value) / count(*), 1)                                   as coverage_pct,
    round(avg(extract(epoch from '2026-12-01'::timestamptz - observed_at) / 86400)
          filter (where value is not null)::numeric, 0)                         as avg_age_days,
    count(*) filter (where value is not null and other_source_has_value)        as compared_with_other_source,
    round(100.0 * count(*) filter (where value is not null and agrees_with_other_source)
          / nullif(count(*) filter (where value is not null and other_source_has_value), 0), 1)
                                                                                as agreement_pct
from with_other
group by field, source
