-- One row per unique person, with the best available value for each field.
--
-- Which value wins (survivorship rules):
--   name      CRM > vendor > scraped (CRM names are typed by recruiters and fixed in staging)
--   email     CRM email > vendor work email > vendor personal email
--   phone     CRM only (no other source has phones)
--   linkedin  the person's LinkedIn slug (tests guarantee at most one per person)
--   title, company, city: the most recently observed value across sources
--             (vendor updated_at, CRM updated_at, scraped_at), because people change jobs
with records as (
    select
        clusters.person_id,
        records.*,
        case records.source when 'crm' then 1 when 'vendor' then 2 else 3 end as name_priority
    from {{ ref('int_people_records') }} as records
    join {{ ref('int_people_clusters') }} as clusters
        on clusters.record_key = records.record_key
),

emails as (
    select
        clusters.person_id,
        crm.email,
        1 as email_priority
    from {{ ref('stg_crm_contacts') }} as crm
    join {{ ref('int_people_clusters') }} as clusters
        on clusters.record_key = 'crm:' || crm.crm_id
    where crm.email is not null

    union all

    select
        clusters.person_id,
        vendor_emails.email,
        case when vendor_emails.is_personal_email then 3 else 2 end
    from {{ ref('stg_vendor_people_emails') }} as vendor_emails
    join {{ ref('int_people_clusters') }} as clusters
        on clusters.record_key = 'vendor:' || vendor_emails.vendor_id
),

best_email as (
    select distinct on (person_id) person_id, email
    from emails
    order by person_id, email_priority, email
),

best_name as (
    select distinct on (person_id) person_id, full_name
    from records
    where full_name is not null
    order by person_id, name_priority, record_key
),

{% for field in ['title', 'company', 'city'] %}
latest_{{ field }} as (
    select distinct on (person_id) person_id, {{ field }}, source as {{ field }}_source
    from records
    where {{ field }} is not null
    order by person_id, observed_at desc nulls last, record_key
),
{% endfor %}

person_summary as (
    select
        person_id,
        max(linkedin_slug)                               as linkedin_slug,
        max(phone)                                       as phone,
        count(*)                                         as source_records,
        bool_or(source = 'vendor')                       as in_vendor,
        bool_or(source = 'crm')                          as in_crm,
        bool_or(source = 'scraped')                      as in_scraped,
        min(observed_at)                                 as first_observed_at,
        max(observed_at)                                 as last_observed_at
    from records
    group by person_id
)

select
    person_summary.person_id,
    best_name.full_name,
    best_email.email,
    person_summary.phone,
    person_summary.linkedin_slug,
    case when person_summary.linkedin_slug is not null
        then 'https://www.linkedin.com/in/' || person_summary.linkedin_slug end as linkedin_url,
    latest_title.title,
    latest_company.company,
    latest_city.city,
    latest_title.title_source,
    latest_company.company_source,
    latest_city.city_source,
    person_summary.source_records,
    person_summary.in_vendor,
    person_summary.in_crm,
    person_summary.in_scraped,
    person_summary.first_observed_at,
    person_summary.last_observed_at
from person_summary
left join best_name      on best_name.person_id = person_summary.person_id
left join best_email     on best_email.person_id = person_summary.person_id
left join latest_title   on latest_title.person_id = person_summary.person_id
left join latest_company on latest_company.person_id = person_summary.person_id
left join latest_city    on latest_city.person_id = person_summary.person_id
